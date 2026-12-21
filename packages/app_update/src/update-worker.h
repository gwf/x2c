#ifndef APP_UPDATE_WORKER_H
#define APP_UPDATE_WORKER_H
#include <stdbool.h>

struct x2c_update_job;
struct x2c_update_job *x2c_update_fetch(const char *url);
struct x2c_update_job *x2c_update_apply(const char *url, const char *hash, const char *id,
    const char *slug, const char *version, const char *build,
    const char *current_version, const char *current_build, const char *current_commit, const char *next_commit);
bool x2c_update_done(struct x2c_update_job *job);
const char *x2c_update_result(struct x2c_update_job *job);
const char *x2c_update_error(struct x2c_update_job *job);
void x2c_update_release(struct x2c_update_job *job);
const char *x2c_update_asset_suffix(void);
int x2c_update_launch(char *path, char *argument);
#endif
