#include "crash-job.h"
#include "crash-reader.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

struct crash_job {
    pthread_t thread;
    atomic_int done;
    char *id, *executable, *seen;
    char key[256], text[16384];
};

static void *read_report(void *arg) {
    struct crash_job *job = arg;
    if (!app_crash_read(job->id, job->executable, job->seen, job->key,
                        sizeof job->key, job->text, sizeof job->text))
        job->key[0] = '\0';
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
const char *crash_job_key(struct crash_job *job) { return job->key; }
const char *crash_job_text(struct crash_job *job) { return job->text; }

void crash_job_close(struct crash_job *job) {
    if (!job) return;
    pthread_join(job->thread, NULL);
    release(job);
}
