#ifndef X2C_APP_UPDATE_INSTALL_PLATFORM_H
#define X2C_APP_UPDATE_INSTALL_PLATFORM_H

#include <stddef.h>

/* Install an already authenticated archive from a private directory. executable
 * is the absolute path to the running application. This blocking operation
 * leaves the running process open. Zero indicates successful installation. */
int app_update_install(const char *archive, const char *executable, const char *app_id,
    const char *slug, const char *version, const char *build,
    const char *current_version, const char *current_build, char *error, size_t error_size);

#endif
