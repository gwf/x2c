#pragma once
#ifdef __EMSCRIPTEN__
void ide_forget(void);
int ide_current(const char *source);
int ide_generated(int header, char *dest, int capacity);
int ide_available(void);
int ide_mac(void);
void ide_prepare(const char *path, int edited);
void ide_run(const char *path, const char *source, int graphics, int saved);
void ide_name(int open, const char *error);
void ide_offline(void);
int ide_save(const char *path, const char *source);
void ide_host(int draft_differs, int build_failed);
int ide_matches(const char *source, int attempt);
void ide_cancel(void);
void ide_stop(void);
void ide_send(const char *line);
void ide_place(float x, float y, float w, float h, int footer);
int ide_poll(char *text, int capacity);
#else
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
static inline int ide_save(const char *path, const char *source) { return 0; }
static inline void ide_host(int draft_differs, int build_failed) {}
static inline int ide_matches(const char *source, int attempt) { return 0; }
static inline void ide_cancel(void) {}
static inline void ide_stop(void) {}
static inline void ide_send(const char *line) {}
static inline int ide_poll(char *text, int capacity) { return 0; }
static inline void ide_place(float x, float y, float w, float h, int footer) {}
#endif
