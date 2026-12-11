#pragma once

struct crash_job;
struct crash_job *crash_job_open(const char *id, const char *executable, const char *seen);
int crash_job_done(struct crash_job *job);
const char *crash_job_key(struct crash_job *job);
const char *crash_job_text(struct crash_job *job);
void crash_job_close(struct crash_job *job);
