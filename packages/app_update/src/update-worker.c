/* One reference for the app and one for the worker. Closing the GUI releases
   its reference immediately, including while the OS is authorizing an install. */
#include "update-worker.h"
#include "install-platform.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <spawn.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

extern char **environ;

struct x2c_update_job {
    atomic_uint references;
    atomic_bool done;
    char *url, *hash, *id, *slug, *version, *build, *current_version, *current_build, *current_commit, *next_commit;
    char *result;
    char error[512];
};

const char *x2c_update_asset_suffix(void) {
#if defined(__APPLE__) && defined(__aarch64__)
    return "-macos-arm64.zip";
#elif defined(__APPLE__) && defined(__x86_64__)
    return "-macos-x86_64.zip";
#elif defined(__linux__) && defined(__x86_64__)
    return "-linux-amd64.deb";
#elif defined(__linux__) && defined(__aarch64__)
    return "-linux-arm64.deb";
#else
    return NULL;
#endif
}

static char *executable(void) {
#ifdef __APPLE__
    uint32_t size = 0;
    _NSGetExecutablePath(NULL, &size);
    char *path = malloc(size);
    if (!path) return NULL;
    char *absolute = _NSGetExecutablePath(path, &size) == 0 ? realpath(path, NULL) : NULL;
    free(path);
    return absolute;
#elif defined(__linux__)
    return realpath("/proc/self/exe", NULL);
#else
    return NULL;
#endif
}

/* Use the system executables directly with independent argv entries. */
static bool run(char *const argv[], const char *output) {
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions)) return false;
    pid_t child;
    int error = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, output,
            O_CREAT | O_WRONLY | O_TRUNC, 0600);
    if (!error) error = posix_spawn(&child, argv[0], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
    if (error) return false;
    int status;
    pid_t waited;
    do { waited = waitpid(child, &status, 0); } while (waited < 0 && errno == EINTR);
    return waited == child && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static char *read_text(const char *path, size_t limit) {
    FILE *file = fopen(path, "rb");
    if (!file) return NULL;
    char *text = NULL;
    struct stat info;
    if (!fstat(fileno(file), &info) && info.st_size > 0 && (uintmax_t)info.st_size <= limit) {
        size_t length = (size_t) info.st_size;
        text = malloc(length + 1);
        if (text && fread(text, 1, length, file) == length && !memchr(text, 0, length))
            text[length] = 0;
        else { free(text); text = NULL; }
    }
    fclose(file);
    return text;
}

static bool download(struct x2c_update_job *job, const char *file, const char *output) {
    /* -q must be first: a user curlrc cannot enable redirects or disable TLS. */
    char *argv[] = {"/usr/bin/curl", "-q", "--proto", "=https", "--silent", "--show-error",
        "--fail", "--globoff", "--connect-timeout", "10", "--max-time", job->hash ? "300" : "30",
        "--max-filesize", job->hash ? "1073741824" : "262144",
        "--write-out", "%{http_code}", "--output", (char *)file, "--", job->url, NULL};
    if (!run(argv, output)) return false;
    char *status = read_text(output, 3);
    bool ok = status && !strcmp(status, "200");
    free(status);
    return ok;
}

static bool verified(struct x2c_update_job *job, const char *file, const char *output) {
#ifdef __APPLE__
    char *argv[] = {"/usr/bin/shasum", "-a", "256", (char *)file, NULL};
#else
    char *argv[] = {"/usr/bin/sha256sum", (char *)file, NULL};
#endif
    if (!run(argv, output)) return false;
    char *sum = read_text(output, PATH_MAX + 128);
    bool matches = sum && strlen(sum) > 64 && sum[64] == ' ' && !strncmp(sum, job->hash, 64);
    free(sum);
    return matches;
}

static void process_job(struct x2c_update_job *job) {
    char directory[] = "/tmp/x2c-app-update-XXXXXX";
    if (!mkdtemp(directory)) {
        snprintf(job->error, sizeof job->error, "Could not create a private update directory.");
        return;
    }
    char file[128], output[128];
    snprintf(file, sizeof file, "%s/%s", directory, !job->hash ? "release.json" :
#ifdef __APPLE__
            "release.zip"
#else
            "release.deb"
#endif
    );
    snprintf(output, sizeof output, "%s/result", directory);
    if (!download(job, file, output))
        snprintf(job->error, sizeof job->error, "Could not download the %s from the release site.",
                job->hash ? "package" : "release record");
    else if (!job->hash) {
        job->result = read_text(file, 262144);
        if (!job->result) snprintf(job->error, sizeof job->error, "Could not read the release record.");
    } else if (!verified(job, file, output))
        snprintf(job->error, sizeof job->error, "The package did not match the published SHA-256 digest.");
    else {
        char *path = executable();
        if (!path) snprintf(job->error, sizeof job->error, "Could not locate the running application.");
        else if (app_update_install(file, path, job->id, job->slug, job->version, job->build,
                        job->current_version, job->current_build, job->current_commit, job->next_commit,
                        job->error, sizeof job->error) && !job->error[0])
            snprintf(job->error, sizeof job->error, "The operating system could not install the package.");
        free(path);
    }
    unlink(file);
    unlink(output);
    rmdir(directory);
}

void x2c_update_release(struct x2c_update_job *job) {
    if (!job || atomic_fetch_sub(&job->references, 1) != 1) return;
    free(job->url); free(job->hash); free(job->id); free(job->slug);
    free(job->version); free(job->build); free(job->current_version); free(job->current_build);
    free(job->current_commit); free(job->next_commit); free(job->result); free(job);
}

static void *worker(void *arg) {
    struct x2c_update_job *job = arg;
    process_job(job);
    atomic_store(&job->done, true);
    x2c_update_release(job);
    return NULL;
}

static struct x2c_update_job *start(struct x2c_update_job *job) {
    pthread_t thread;
    atomic_fetch_add(&job->references, 1);
    if (pthread_create(&thread, NULL, worker, job)) {
        x2c_update_release(job);
        x2c_update_release(job);
        return NULL;
    }
    pthread_detach(thread);
    return job;
}

static struct x2c_update_job *new_job(const char *url) {
    struct x2c_update_job *job = calloc(1, sizeof *job);
    if (!job) return NULL;
    atomic_init(&job->references, 1);
    atomic_init(&job->done, false);
    job->url = strdup(url);
    if (!job->url) { x2c_update_release(job); return NULL; }
    return job;
}

struct x2c_update_job *x2c_update_fetch(const char *url) {
    struct x2c_update_job *job = new_job(url);
    return job ? start(job) : NULL;
}

struct x2c_update_job *x2c_update_apply(const char *url, const char *hash, const char *id,
        const char *slug, const char *version, const char *build,
        const char *current_version, const char *current_build, const char *current_commit, const char *next_commit) {
    struct x2c_update_job *job = new_job(url);
    if (!job) return NULL;
    job->hash = strdup(hash); job->id = strdup(id); job->slug = strdup(slug);
    job->version = strdup(version); job->build = strdup(build);
    job->current_version = strdup(current_version); job->current_build = strdup(current_build);
    job->current_commit = strdup(current_commit); job->next_commit = strdup(next_commit);
    if (!job->hash || !job->id || !job->slug || !job->version || !job->build
            || !job->current_version || !job->current_build || !job->current_commit || !job->next_commit) {
        x2c_update_release(job);
        return NULL;
    }
    return start(job);
}

bool x2c_update_done(struct x2c_update_job *job) { return atomic_load(&job->done); }
const char *x2c_update_result(struct x2c_update_job *job) { return job->result; }
const char *x2c_update_error(struct x2c_update_job *job) { return job->error; }
