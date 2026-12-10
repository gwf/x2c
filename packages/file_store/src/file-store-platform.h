#ifndef FILE_STORE_PLATFORM_H
#define FILE_STORE_PLATFORM_H

#include <stdbool.h>
#include <stddef.h>

/* Owned buffers stay with one operation until its completion is consumed. */
typedef struct file_store_result {
    char status[16];
    char message[256];
    void *bytes;
    size_t length;
    char *token;
    char **names;
    size_t count;
    bool synced;
    void *user;
    void (*complete)(void *);
    size_t name_capacity;
} file_store_result;

void file_store_result_set(file_store_result *result, const char *status, const char *message);
void file_store_result_close(file_store_result *result);
void *file_store_result_allocate(file_store_result *result, size_t length);
bool file_store_result_add_name(file_store_result *result, const char *name);
bool file_store_result_token(file_store_result *result, const char *token);
char *file_store_result_status_buffer(file_store_result *result);
char *file_store_result_message_buffer(file_store_result *result);
void file_store_result_complete(file_store_result *result);

struct file_store_directory;
struct file_store_transaction;
struct file_store_directory *file_store_directory_open(const char *path, bool create, file_store_result *result);
const char *file_store_directory_location(struct file_store_directory *directory);
const char *file_store_directory_identity(struct file_store_directory *directory);
void file_store_directory_close(struct file_store_directory *directory);
void file_store_directory_list(struct file_store_directory *directory, file_store_result *result);
void file_store_directory_read(struct file_store_directory *directory, const char *name,
                               size_t limit, file_store_result *result);
struct file_store_transaction *file_store_directory_begin(struct file_store_directory *directory,
    const char *name, bool replace, size_t expected_length, file_store_result *result);
void file_store_transaction_commit(struct file_store_transaction *transaction,
    const void *bytes, size_t length, file_store_result *result);
void file_store_transaction_close(struct file_store_transaction *transaction);

void file_store_browser_submit(file_store_result *result, const char *operation,
    const char *space, const char *name, const char *expected,
    const void *bytes, size_t length, size_t limit);

#endif
