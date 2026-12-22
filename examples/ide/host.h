#pragma once
typedef void (*ide_handler)(int tool);
#ifdef __EMSCRIPTEN__
void ide_bind_tools(ide_handler reader);
void ide_app(const char *path, const char *error);
void ide_workspace(const char *path, const char *status, int modified, int building, int running, int attempt_matches, int graphics, int unsaved, int waiting);
int ide_replace(char *dest, int capacity, const char *local);
void ide_row(int terminal, const char *text, int size);
void ide_result(int revision, int attempt, int launched, int previous);
void ide_source(const char *path, const char *text);
void ide_issue(const char *file, int line, int column, const char *severity, const char *message);
void ide_forget(void);
int ide_current(const char *source);
int ide_generated(int header, char *dest, int capacity);
int ide_available(void);
int ide_mac(void);
void ide_prepare(const char *path, int edited);
void ide_run(const char *path, const char *source, int graphics, int saved);
void ide_name(int open, const char *error);
void ide_offline(void);
int ide_save(const char *path, const char *source, int creating);
void ide_host(int draft_differs, int build_failed);
int ide_matches(const char *source, int attempt);
void ide_cancel(void);
void ide_stop(void);
void ide_send(const char *line);
void ide_place(float x, float y, float w, float h, int footer);
int ide_poll(char *text, int capacity);
#else
static inline void ide_bind_tools(ide_handler reader) {}
static inline void ide_app(const char *path, const char *error) {}
static inline void ide_workspace(const char *path, const char *status, int modified, int building, int running, int attempt_matches, int graphics, int unsaved, int waiting) {}
static inline int ide_replace(char *dest, int capacity, const char *local) { return 0; }
static inline void ide_row(int terminal, const char *text, int size) {}
static inline void ide_result(int revision, int attempt, int launched, int previous) {}
static inline void ide_source(const char *path, const char *text) {}
static inline void ide_issue(const char *file, int line, int column, const char *severity, const char *message) {}
static inline void ide_forget(void) {}
static inline int ide_current(const char *source) { return 0; }
static inline int ide_generated(int header, char *dest, int capacity) { return 0; }
static inline int ide_available(void) { return 0; }
#ifdef __APPLE__
static inline int ide_mac(void) { return 1; }
#else
static inline int ide_mac(void) { return 0; }
#endif
static inline void ide_prepare(const char *path, int edited) {}
static inline void ide_run(const char *path, const char *source, int graphics, int saved) {}
static inline void ide_name(int open, const char *error) {}
static inline void ide_offline(void) {}
static inline int ide_save(const char *path, const char *source, int creating) { return 0; }
static inline void ide_host(int draft_differs, int build_failed) {}
static inline int ide_matches(const char *source, int attempt) { return 0; }
static inline void ide_cancel(void) {}
static inline void ide_stop(void) {}
static inline void ide_send(const char *line) {}
static inline int ide_poll(char *text, int capacity) { return 0; }
static inline void ide_place(float x, float y, float w, float h, int footer) {}
#endif
