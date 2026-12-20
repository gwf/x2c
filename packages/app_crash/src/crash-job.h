#pragma once
#include "crash-reader.h"

int app_crash_mark_test(void);
struct crash_job;
struct crash_job *crash_job_open(const char *id, const char *executable, const char *seen);
int crash_job_done(struct crash_job *job);
const struct crash_report *crash_job_result(struct crash_job *job);
void crash_job_close(struct crash_job *job);
