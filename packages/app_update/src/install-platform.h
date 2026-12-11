#ifndef X2C_APP_UPDATE_INSTALL_PLATFORM_H
#define X2C_APP_UPDATE_INSTALL_PLATFORM_H

#include <stdbool.h>
#include <stddef.h>

/* Capture bounded command output, omitting a final newline. Never uses a shell. */
bool app_update_run_tool(const char *const argv[], char *output, size_t size);

/* Install an already authenticated archive from a private directory. executable
 * is the absolute path to the running application. This blocking operation
 * leaves the running process open. Zero indicates successful installation. */
int app_update_install(const char *archive, const char *executable, const char *app_id,
    const char *slug, const char *version, const char *build,
    const char *current_version, const char *current_build, const char *current_commit, const char *next_commit,
    char *error, size_t error_size);

#endif
