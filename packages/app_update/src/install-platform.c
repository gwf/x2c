#include "install-platform.h"

#if defined(__APPLE__) || defined(__linux__)
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static int fail(char *error, size_t size, const char *reason) {
    if (size) snprintf(error, size, "%s", reason);
    return -1;
}

/* Invoke an OS tool directly. Capture a bounded value only for metadata queries. */
bool app_update_run_tool(const char *const argv[], char *output, size_t size) {
    int fd[2];
    if (size && pipe(fd)) return false;
    pid_t child = fork();
    if (!child) {
        if (size) {
            close(fd[0]);
            if (dup2(fd[1], STDOUT_FILENO) < 0) _exit(127);
            close(fd[1]);
        }
        execv(argv[0], (char *const *)argv);
        _exit(127);
    }
    bool complete = true;
    if (size) {
        close(fd[1]);
        size_t used = 0;
        char chunk[256];
        for (;;) {
            ssize_t n = read(fd[0], chunk, sizeof chunk);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) { if (n < 0) complete = false; break; }
            if ((size_t)n >= size - used) { complete = false; continue; }
            memcpy(output + used, chunk, (size_t)n);
            used += (size_t)n;
        }
        if (used && output[used - 1] == '\n') used--;
        output[used] = '\0';
        close(fd[0]);
    }
    if (child < 0) return false;
    int status;
    while (waitpid(child, &status, 0) < 0) if (errno != EINTR) return false;
    return complete && WIFEXITED(status) && !WEXITSTATUS(status);
}

#define RUN(...) app_update_run_tool((const char *[]){__VA_ARGS__, NULL}, NULL, 0)
#define READ(buf, ...) app_update_run_tool((const char *[]){__VA_ARGS__, NULL}, buf, sizeof(buf))

#ifdef __APPLE__
#include <dirent.h>
#include <fts.h>

static bool join(char *result, const char *dir, const char *name) {
    return snprintf(result, PATH_MAX, "%s/%s", dir, name) < PATH_MAX;
}

static bool suffix(const char *s, const char *tail) {
    size_t len = strlen(s), n = strlen(tail);
    return len >= n && !strcmp(s + len - n, tail);
}

static bool plist_value(const char *bundle, const char *query, const char *expected) {
    char plist[PATH_MAX], value[PATH_MAX];
    return join(plist, bundle, "Contents/Info.plist") &&
        READ(value, "/usr/libexec/PlistBuddy", "-c", query, plist) && !strcmp(value, expected);
}

/* x2c-app-package produces a single bundle of ordinary files and directories. */
static bool unpacked_bundle(const char *stage, char *candidate) {
    DIR *dir = opendir(stage);
    if (!dir) return false;
    struct dirent *entry;
    candidate[0] = 0;
    bool ok = true;
    while ((entry = readdir(dir))) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        if (candidate[0] || !suffix(entry->d_name, ".app") || !join(candidate, stage, entry->d_name)) {
            ok = false;
            break;
        }
    }
    closedir(dir);
    if (!ok || !candidate[0]) return false;
    char *paths[] = {candidate, NULL};
    FTS *tree = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!tree) return false;
    FTSENT *node;
    errno = 0;
    while ((node = fts_read(tree))) {
        if (node->fts_info == FTS_D || node->fts_info == FTS_DP) continue;
        if (node->fts_info != FTS_F || node->fts_statp->st_nlink != 1 ||
            node->fts_statp->st_mode & (S_ISUID | S_ISGID)) { ok = false; break; }
    }
    if (!node && errno) ok = false;
    fts_close(tree);
    return ok;
}

static bool current_bundle(const char *executable, const char *slug, char *bundle) {
    char tail[PATH_MAX];
    if (!realpath(executable, bundle) || !join(tail, "/Contents/MacOS", slug) || !suffix(bundle, tail))
        return false;
    bundle[strlen(bundle) - strlen(tail)] = 0;
    return suffix(bundle, ".app");
}

int app_update_install(const char *archive, const char *executable, const char *app_id,
        const char *slug, const char *version, const char *build,
        const char *current_version, const char *current_build, const char *current_commit, const char *next_commit,
        char *error, size_t error_size) {
    char bundle[PATH_MAX], parent[PATH_MAX], stage[PATH_MAX], candidate[PATH_MAX], binary[PATH_MAX];
    if (!current_bundle(executable, slug, bundle) ||
        !plist_value(bundle, "Print :CFBundleIdentifier", app_id) ||
        !plist_value(bundle, "Print :CFBundleExecutable", slug))
        return fail(error, error_size, "Open the installed application bundle to install an update.");
    strcpy(parent, bundle);
    *strrchr(parent, '/') = 0;
    struct stat initial;
    if (stat(bundle, &initial) || !join(stage, parent, ".x2c-update.XXXXXX") || !mkdtemp(stage))
        return fail(error, error_size, "Cannot stage an update beside this application. Check folder permissions.");
    const char *reason = NULL;
    /* System bsdtar's default secure extraction rejects parent traversal and
     * writes through symlinks. Do not enable -P or restore archive privileges. */
    if (!RUN("/usr/bin/tar", "-xkf", archive, "-C", stage, "--exclude=__MACOSX",
             "--no-mac-metadata", "--no-acls", "--no-fflags", "--no-xattrs",
             "--no-same-owner", "--no-same-permissions") || !unpacked_bundle(stage, candidate))
        reason = "The update archive does not contain a valid application bundle.";
    else if (!plist_value(candidate, "Print :CFBundleIdentifier", app_id) ||
             !plist_value(candidate, "Print :CFBundleExecutable", slug) ||
             !plist_value(candidate, "Print :CFBundleShortVersionString", version) ||
             !plist_value(candidate, "Print :CFBundleVersion", build) ||
             !plist_value(candidate, "Print :X2CReleaseCommit", next_commit))
        reason = "The downloaded application identity or version differs from the release.";
    else {
#if defined(__arm64__)
        const char *arch = "arm64";
#else
        const char *arch = "x86_64";
#endif
        char macos[PATH_MAX];
        if (!join(macos, candidate, "Contents/MacOS") || !join(binary, macos, slug) ||
            access(binary, X_OK) || !RUN("/usr/bin/lipo", binary, "-verify_arch", arch) ||
            !RUN("/usr/bin/codesign", "--verify", "--deep", "--strict", candidate))
            reason = "The downloaded application's architecture or code signature is invalid.";
        else {
            int lock = open(bundle, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
            struct stat current;
            if (lock < 0 || flock(lock, LOCK_EX))
                reason = "Cannot lock the application folder to install the update.";
            else if (!plist_value(bundle, "Print :CFBundleShortVersionString", current_version) ||
                     !plist_value(bundle, "Print :CFBundleVersion", current_build) ||
                     !plist_value(bundle, "Print :X2CReleaseCommit", current_commit))
                reason = "The installed application has changed. Reopen it before checking again.";
            else if (stat(bundle, &current) ||
                initial.st_dev != current.st_dev || initial.st_ino != current.st_ino ||
                renamex_np(candidate, bundle, RENAME_SWAP))
                reason = "Cannot replace the installed application. Check its location and try again.";
            if (lock >= 0) close(lock);
        }
    }
    RUN("/bin/rm", "-rf", stage);
    return reason ? fail(error, error_size, reason) : 0;
}
#else
int app_update_install(const char *archive, const char *executable, const char *app_id,
        const char *slug, const char *version, const char *build,
        const char *current_version, const char *current_build, const char *current_commit, const char *next_commit,
        char *error, size_t error_size) {
    (void)app_id; (void)build; (void)current_build; /* Debian packages use the package name and Debian version. */
    char path[PATH_MAX], owner[PATH_MAX], expected_owner[PATH_MAX], name[256], pkgversion[256];
    char architecture[128], system_arch[128], revision[128];
    if (snprintf(path, sizeof path, "/usr/bin/%s", slug) >= (int)sizeof path ||
        strcmp(executable, path) ||
        snprintf(expected_owner, sizeof expected_owner, "%s: %s", slug, path) >= (int)sizeof expected_owner ||
        !READ(owner, "/usr/bin/dpkg-query", "-S", path) || strcmp(owner, expected_owner))
        return fail(error, error_size, "Start the application installed from its Debian package to update it.");
    if (archive[0] != '/' || !READ(name, "/usr/bin/dpkg-deb", "-f", archive, "Package") ||
        strcmp(name, slug) || !READ(pkgversion, "/usr/bin/dpkg-deb", "-f", archive, "Version") ||
        strcmp(pkgversion, version) || !READ(revision, "/usr/bin/dpkg-deb", "-f", archive, "X-X2C-Release-Commit") ||
        strcmp(revision, next_commit) || !READ(architecture, "/usr/bin/dpkg-deb", "-f", archive, "Architecture") ||
        !READ(system_arch, "/usr/bin/dpkg", "--print-architecture") || strcmp(architecture, system_arch))
        return fail(error, error_size, "The downloaded Debian package name, version or architecture differs from the release.");
    /* dpkg preserves the package documentation directory across upgrades.
     * Hold its lock across comparison, authorization and installation. */
    if (snprintf(path, sizeof path, "/usr/share/doc/%s", slug) >= (int)sizeof path)
        return fail(error, error_size, "Cannot locate the installed package directory.");
    int lock = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (lock < 0 || flock(lock, LOCK_EX)) {
        if (lock >= 0) close(lock);
        return fail(error, error_size, "Cannot lock the installed package for updating.");
    }
    if (!READ(pkgversion, "/usr/bin/dpkg-query", "-W", "-f=${Version}", slug) ||
        strcmp(pkgversion, current_version) ||
        !READ(revision, "/usr/bin/dpkg-query", "-W", "-f=${X-X2C-Release-Commit}", slug) ||
        strcmp(revision, current_commit)) {
        close(lock);
        return fail(error, error_size, "The installed application has changed. Reopen it before checking again.");
    }
    const char *apt = "/usr/bin/apt-get";
    bool installed = geteuid() == 0 ? RUN(apt, "-y", "--no-remove", "--reinstall", "install", archive) :
        RUN("/usr/bin/pkexec", apt, "-y", "--no-remove", "--reinstall", "install", archive);
    close(lock);
    if (!installed) return fail(error, error_size, "Ubuntu did not install the update. Check authorization and package-manager availability.");
    return 0;
}
#endif
#endif
