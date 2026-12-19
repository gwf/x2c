#pragma once
#ifdef __EMSCRIPTEN__
int ide_available(void);
void ide_run(const char *path, const char *source);
void ide_stop(void);
int ide_poll(char *text, int capacity);
#else
static inline int ide_available(void) { return 0; }
static inline void ide_run(const char *path, const char *source) {}
static inline void ide_stop(void) {}
static inline int ide_poll(char *text, int capacity) { return 0; }
#endif
