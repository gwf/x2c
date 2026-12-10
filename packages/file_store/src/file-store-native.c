#include "file-store-platform.h"

#if !defined(__EMSCRIPTEN__) && (defined(__APPLE__) || defined(__linux__))

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/random.h>
#include <unistd.h>
#ifdef __APPLE__
#include <copyfile.h>
#else
#include <sys/xattr.h>
#endif

struct file_store_directory {
    int fd;
    char *location;
    char identity[64];
};

struct file_store_transaction {
    int directory, source, temporary;
    bool replace;
    char *name;
    char staging[64];
    struct stat original;
};

static void native_error(file_store_result *result, int error);
static int locked_directory(struct file_store_directory *directory, int operation,
                            file_store_result *result);
static int source_file(int directory, const char *name, struct stat *info,
                       file_store_result *result);
static bool read_file(int fd, const struct stat *info, size_t limit, file_store_result *result);
static bool stage_file(struct file_store_transaction *transaction, file_store_result *result);
static bool copy_metadata(struct file_store_transaction *transaction, file_store_result *result);
static bool write_contents(int fd, const void *bytes, size_t length, file_store_result *result);

/* Create missing components privately. Existing components may be symlinks,
   just as they may in an explicitly supplied directory path. */
static bool make_directories(const char *path, file_store_result *result) {
    char *part = strdup(path);
    if (!part) { native_error(result, ENOMEM); return false; }
    for (char *end = part + 1; ; ++end) {
        if (*end && *end != '/') continue;
        char separator = *end;
        *end = 0;
        if (mkdir(part, 0700) && errno != EEXIST) {
            int error = errno;
            struct stat info;
            if (stat(part, &info) || !S_ISDIR(info.st_mode)) {
                native_error(result, error);
                free(part);
                return false;
            }
        }
        if (!separator) break;
        *end = separator;
    }
    free(part);
    return true;
}

struct file_store_directory *file_store_directory_open(const char *path, bool create, file_store_result *result) {
    if (!path || path[0] != '/') {
        file_store_result_set(result, "invalid", "A native store needs an absolute directory path.");
        return NULL;
    }
    if (create && !make_directories(path, result)) return NULL;
    char *location = realpath(path, NULL);
    if (!location) { native_error(result, errno); return NULL; }
    int fd = open(location, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) { native_error(result, errno); free(location); return NULL; }
    struct stat info;
    if (fstat(fd, &info)) { native_error(result, errno); close(fd); free(location); return NULL; }
    struct file_store_directory *directory = calloc(1, sizeof(*directory));
    if (!directory) { native_error(result, ENOMEM); close(fd); free(location); return NULL; }
    directory->fd = fd;
    directory->location = location;
    snprintf(directory->identity, sizeof directory->identity, "%ju:%ju",
             (uintmax_t)info.st_dev, (uintmax_t)info.st_ino);
    file_store_result_set(result, "ok", NULL);
    return directory;
}

const char *file_store_directory_location(struct file_store_directory *directory) {
    return directory->location;
}

const char *file_store_directory_identity(struct file_store_directory *directory) {
    return directory->identity;
}

void file_store_directory_close(struct file_store_directory *directory) {
    if (!directory) return;
    close(directory->fd);
    free(directory->location);
    free(directory);
}

void file_store_directory_list(struct file_store_directory *directory, file_store_result *result) {
    int fd = locked_directory(directory, LOCK_SH, result);
    if (fd < 0) return;
    DIR *entries = fdopendir(fd);
    if (!entries) { native_error(result, errno); close(fd); return; }
    file_store_result_set(result, "ok", NULL);
    for (;;) {
        errno = 0;
        struct dirent *entry = readdir(entries);
        if (!entry) { if (errno) native_error(result, errno); break; }
        struct stat info;
        if (fstatat(fd, entry->d_name, &info, AT_SYMLINK_NOFOLLOW)) {
            if (errno == ENOENT) continue;
            native_error(result, errno);
            break;
        }
        if (S_ISREG(info.st_mode) && info.st_nlink == 1 &&
            !file_store_result_add_name(result, entry->d_name)) break;
    }
    closedir(entries);
}

void file_store_directory_read(struct file_store_directory *directory, const char *name,
                               size_t limit, file_store_result *result) {
    int parent = locked_directory(directory, LOCK_SH, result);
    if (parent < 0) return;
    struct stat info;
    int fd = source_file(parent, name, &info, result);
    if (fd >= 0) { read_file(fd, &info, limit, result); close(fd); }
    close(parent);
}

struct file_store_transaction *file_store_directory_begin(struct file_store_directory *directory,
    const char *name, bool replace, size_t expected_length, file_store_result *result) {
    int parent = locked_directory(directory, LOCK_EX, result);
    if (parent < 0) return NULL;
    struct file_store_transaction *transaction = calloc(1, sizeof(*transaction));
    if (!transaction) { native_error(result, ENOMEM); close(parent); return NULL; }
    transaction->directory = parent;
    transaction->source = transaction->temporary = -1;
    transaction->replace = replace;
    transaction->name = strdup(name);
    if (!transaction->name) { native_error(result, ENOMEM); goto failed; }
    if (replace) {
        transaction->source = source_file(parent, name, &transaction->original, result);
        if (transaction->source < 0) {
            if (!strcmp(result->status, "not-found")) file_store_result_set(result, "conflict", "The file was removed.");
            goto failed;
        }
#ifdef __APPLE__
        if (transaction->original.st_flags & (UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND)) {
            file_store_result_set(result, "denied", "The file flags prevent atomic replacement.");
            goto failed;
        }
#endif
        if ((uintmax_t)transaction->original.st_size != expected_length) {
            file_store_result_set(result, "conflict", "The file size changed.");
            goto failed;
        }
        if (!read_file(transaction->source, &transaction->original, expected_length, result)) goto failed;
    } else {
        struct stat info;
        if (!fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW)) {
            file_store_result_set(result, "conflict", "The destination already exists.");
            goto failed;
        }
        if (errno != ENOENT) { native_error(result, errno); goto failed; }
    }
    file_store_result_set(result, "ok", NULL);
    return transaction;
failed:
    file_store_transaction_close(transaction);
    return NULL;
}

void file_store_transaction_commit(struct file_store_transaction *transaction,
    const void *bytes, size_t length, file_store_result *result) {
    result->synced = false;
    if (!stage_file(transaction, result) || !copy_metadata(transaction, result) ||
        !write_contents(transaction->temporary, bytes, length, result)) return;
    if (transaction->replace && fchmod(transaction->temporary, transaction->original.st_mode & 07777)) {
        native_error(result, errno);
        return;
    }
    if (fsync(transaction->temporary)) { native_error(result, errno); return; }
    int fd = transaction->temporary;
    transaction->temporary = -1;
    if (close(fd)) { native_error(result, errno); return; }
    int commit = transaction->replace
        ? renameat(transaction->directory, transaction->staging, transaction->directory, transaction->name)
        : linkat(transaction->directory, transaction->staging, transaction->directory, transaction->name, 0);
    if (commit) {
        if (errno == EIO) file_store_result_set(result, "uncertain", "The filesystem could not confirm the commit.");
        else native_error(result, errno);
        return;
    }
    if (!transaction->replace && unlinkat(transaction->directory, transaction->staging, 0)) {
        file_store_result_set(result, "ok", "The file was saved, but staging cleanup failed.");
        return;
    }
    transaction->staging[0] = 0;
    if (fsync(transaction->directory)) {
        file_store_result_set(result, "ok", "The file was saved, but directory synchronization failed.");
        return;
    }
    result->synced = true;
    file_store_result_set(result, "ok", NULL);
}

void file_store_transaction_close(struct file_store_transaction *transaction) {
    if (!transaction) return;
    if (transaction->temporary >= 0) close(transaction->temporary);
    if (transaction->staging[0]) unlinkat(transaction->directory, transaction->staging, 0);
    if (transaction->source >= 0) close(transaction->source);
    close(transaction->directory);
    free(transaction->name);
    free(transaction);
}

static void native_error(file_store_result *result, int error) {
    const char *status = "io-fail";
    if (error == ENOENT) status = "not-found";
    else if (error == EEXIST) status = "conflict";
    else if (error == EACCES || error == EPERM || error == EROFS) status = "denied";
    else if (error == ENOSPC || error == EDQUOT) status = "quota";
    else if (error == ENOMEM) status = "alloc-fail";
    else if (error == ELOOP || error == ENOTDIR || error == EISDIR || error == ENOTSUP || error == ENXIO || error == ENODEV) status = "unavail";
    file_store_result_set(result, status, strerror(error));
}

static int locked_directory(struct file_store_directory *directory, int operation,
                            file_store_result *result) {
    int fd = openat(directory->fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) { native_error(result, errno); return -1; }
    int status;
    do status = flock(fd, operation); while (status && errno == EINTR);
    if (status) { native_error(result, errno); close(fd); return -1; }
    return fd;
}

static int source_file(int directory, const char *name, struct stat *info,
                       file_store_result *result) {
    int fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) { native_error(result, errno); return -1; }
    if (fstat(fd, info)) { native_error(result, errno); close(fd); return -1; }
    if (!S_ISREG(info->st_mode) || info->st_nlink != 1 || info->st_size < 0) {
        file_store_result_set(result, "unavail", "Only singly linked regular files are supported.");
        close(fd);
        return -1;
    }
    return fd;
}

static bool read_file(int fd, const struct stat *info, size_t limit, file_store_result *result) {
    if ((uintmax_t)info->st_size > limit) {
        file_store_result_set(result, "large", "The file exceeds the read limit.");
        return false;
    }
    size_t size = (size_t)info->st_size;
    char *bytes = file_store_result_allocate(result, size);
    if (!bytes) return false;
    size_t used = 0;
    while (used < size) {
        ssize_t count = read(fd, bytes + used, size - used);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { native_error(result, errno); return false; }
        if (!count) { file_store_result_set(result, "io-fail", "The file changed while reading."); return false; }
        used += (size_t)count;
    }
    char extra;
    ssize_t count;
    do count = read(fd, &extra, 1); while (count < 0 && errno == EINTR);
    if (count < 0) { native_error(result, errno); return false; }
    if (count) { file_store_result_set(result, "io-fail", "The file changed while reading."); return false; }
    file_store_result_set(result, "ok", NULL);
    return true;
}

static bool stage_file(struct file_store_transaction *transaction, file_store_result *result) {
    for (unsigned attempt = 0; attempt < 16; attempt++) {
        uint64_t nonce;
        if (getentropy(&nonce, sizeof nonce)) { native_error(result, errno); return false; }
        char name[64];
        snprintf(name, sizeof name, ".x2c-save-%016" PRIx64, nonce);
        int fd = openat(transaction->directory, name, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0666);
        if (fd >= 0) {
            transaction->temporary = fd;
            strcpy(transaction->staging, name);
            return true;
        }
        if (errno != EEXIST) { native_error(result, errno); return false; }
    }
    file_store_result_set(result, "io-fail", "Could not choose a unique staging file.");
    return false;
}

static bool copy_metadata(struct file_store_transaction *transaction, file_store_result *result) {
    if (!transaction->replace) return true;
#ifdef __APPLE__
    if (fcopyfile(transaction->source, transaction->temporary, NULL, COPYFILE_METADATA)) {
        native_error(result, errno);
        return false;
    }
#else
    ssize_t source_attributes = flistxattr(transaction->source, NULL, 0);
    if (source_attributes < 0 && errno != ENOTSUP) { native_error(result, errno); return false; }
    ssize_t destination_attributes = flistxattr(transaction->temporary, NULL, 0);
    if (destination_attributes < 0 && errno != ENOTSUP) { native_error(result, errno); return false; }
    if (source_attributes > 0 || destination_attributes > 0) {
        file_store_result_set(result, "unavail", "Replacement with extended attributes needs native metadata support.");
        return false;
    }
    if (fchown(transaction->temporary, transaction->original.st_uid, transaction->original.st_gid) ||
        fchmod(transaction->temporary, transaction->original.st_mode & 07777)) {
        native_error(result, errno);
        return false;
    }
#endif
    return true;
}

static bool write_contents(int fd, const void *bytes, size_t length, file_store_result *result) {
    const char *cursor = bytes;
    while (length) {
        ssize_t written = write(fd, cursor, length);
        if (written < 0 && errno == EINTR) continue;
        if (written < 0) { native_error(result, errno); return false; }
        if (!written) { file_store_result_set(result, "io-fail", "The staging write made no progress."); return false; }
        cursor += written;
        length -= (size_t)written;
    }
    return true;
}

#else

struct file_store_directory *file_store_directory_open(const char *path, bool create, file_store_result *result) {
    (void)path; (void)create;
    file_store_result_set(result, "unavail", "Native directory storage is unavailable on this platform.");
    return NULL;
}
const char *file_store_directory_location(struct file_store_directory *directory) { (void)directory; return NULL; }
const char *file_store_directory_identity(struct file_store_directory *directory) { (void)directory; return NULL; }
void file_store_directory_close(struct file_store_directory *directory) { (void)directory; }
void file_store_directory_list(struct file_store_directory *directory, file_store_result *result) {
    (void)directory; file_store_result_set(result, "unavail", "Native directory storage is unavailable.");
}
void file_store_directory_read(struct file_store_directory *directory, const char *name, size_t limit, file_store_result *result) {
    (void)directory; (void)name; (void)limit; file_store_result_set(result, "unavail", "Native directory storage is unavailable.");
}
struct file_store_transaction *file_store_directory_begin(struct file_store_directory *directory,
    const char *name, bool replace, size_t expected_length, file_store_result *result) {
    (void)directory; (void)name; (void)replace; (void)expected_length;
    file_store_result_set(result, "unavail", "Native directory storage is unavailable."); return NULL;
}
void file_store_transaction_commit(struct file_store_transaction *transaction,
    const void *bytes, size_t length, file_store_result *result) {
    (void)transaction; (void)bytes; (void)length;
    file_store_result_set(result, "unavail", "Native directory storage is unavailable.");
}
void file_store_transaction_close(struct file_store_transaction *transaction) { (void)transaction; }

#endif
