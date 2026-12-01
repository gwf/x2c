#include "file-store-platform.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __EMSCRIPTEN__
#include <emscripten.h>
#define FILE_STORE_EXPORT EMSCRIPTEN_KEEPALIVE
#else
#define FILE_STORE_EXPORT
#endif

void file_store_result_set(file_store_result *result, const char *status, const char *message) {
    snprintf(result->status, sizeof result->status, "%s", status);
    snprintf(result->message, sizeof result->message, "%s", message ? message : "");
}

void file_store_result_close(file_store_result *result) {
    free(result->bytes);
    free(result->token);
    for (size_t i = 0; i < result->count; i++) free(result->names[i]);
    free(result->names);
}

FILE_STORE_EXPORT void *file_store_result_allocate(file_store_result *result, size_t length) {
    if (length == SIZE_MAX) {
        file_store_result_set(result, "alloc-fail", "The file is too large to allocate.");
        return NULL;
    }
    void *bytes = malloc(length + 1);
    if (!bytes) {
        file_store_result_set(result, "alloc-fail", "Could not allocate file contents.");
        return NULL;
    }
    free(result->bytes);
    result->bytes = bytes;
    result->length = length;
    ((char *)bytes)[length] = 0;
    return bytes;
}

FILE_STORE_EXPORT bool file_store_result_add_name(file_store_result *result, const char *name) {
    if (result->count >= SIZE_MAX / sizeof(char *) - 1) {
        file_store_result_set(result, "alloc-fail", "The directory listing is too large.");
        return false;
    }
    char *copy = strdup(name);
    if (!copy) {
        file_store_result_set(result, "alloc-fail", "Could not allocate a directory entry.");
        return false;
    }
    if (result->count == result->name_capacity) {
        size_t maximum = SIZE_MAX / sizeof(char *);
        size_t capacity = result->name_capacity ? result->name_capacity : 16;
        capacity = capacity > maximum / 2 ? maximum : capacity * 2;
        char **names = realloc(result->names, capacity * sizeof(*names));
        if (!names) {
            free(copy);
            file_store_result_set(result, "alloc-fail", "Could not grow the directory listing.");
            return false;
        }
        result->names = names;
        result->name_capacity = capacity;
    }
    result->names[result->count++] = copy;
    return true;
}

FILE_STORE_EXPORT bool file_store_result_token(file_store_result *result, const char *token) {
    char *copy = strdup(token);
    if (!copy) {
        file_store_result_set(result, "alloc-fail", "Could not allocate a file version.");
        return false;
    }
    free(result->token);
    result->token = copy;
    return true;
}

FILE_STORE_EXPORT char *file_store_result_status_buffer(file_store_result *result) {
    return result->status;
}

FILE_STORE_EXPORT char *file_store_result_message_buffer(file_store_result *result) {
    return result->message;
}

FILE_STORE_EXPORT void file_store_result_complete(file_store_result *result) {
    result->complete(result->user);
}
