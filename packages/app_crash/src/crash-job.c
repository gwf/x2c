#ifdef __linux__
#define _GNU_SOURCE
#endif
#include "crash-job.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// Mark the main thread before the window system starts. A worker may fault.
int app_crash_mark_test(void) {
#ifdef __APPLE__
    return pthread_setname_np(X2C_TEST_THREAD);
#else
    return pthread_setname_np(pthread_self(), X2C_TEST_THREAD);
#endif
}

struct crash_job {
    pthread_t thread;
    atomic_int done;
    char *id, *executable, *seen;
    struct crash_report result;
};

static void *read_report(void *arg) {
    struct crash_job *job = arg;
    if (!app_crash_read(job->id, job->executable, job->seen, &job->result))
        job->result.key[0] = '\0';
    atomic_store(&job->done, 1);
    return NULL;
}

static void release(struct crash_job *job) {
    free(job->id);
    free(job->executable);
    free(job->seen);
    free(job);
}

struct crash_job *crash_job_open(const char *id, const char *executable, const char *seen) {
    struct crash_job *job = calloc(1, sizeof *job);
    if (!job) return NULL;
    atomic_init(&job->done, 0);
    job->id = strdup(id);
    job->executable = strdup(executable);
    job->seen = strdup(seen ? seen : "");
    if (!job->id || !job->executable || !job->seen ||
        pthread_create(&job->thread, NULL, read_report, job)) {
        release(job);
        return NULL;
    }
    return job;
}

int crash_job_done(struct crash_job *job) { return atomic_load(&job->done); }
const struct crash_report *crash_job_result(struct crash_job *job) { return &job->result; }

void crash_job_close(struct crash_job *job) {
    if (!job) return;
    pthread_join(job->thread, NULL);
    release(job);
}
