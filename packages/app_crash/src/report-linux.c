// Read the current user's completed Ubuntu Apport record for this executable.
#define _GNU_SOURCE
#include "crash-reader.h"
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

struct apport_report {
    int crash, path_matches, wrong_package, signal, test_run;
    unsigned pid;
    char version[128], architecture[32], date[32], stack[1024];
};

static FILE *open_report(const char *path) {
    char filename[PATH_MAX + 48];
    int n = snprintf(filename, sizeof filename, "/var/crash/%s.%u.crash",
                     path, (unsigned)getuid());
    if (n < 0 || (size_t)n >= sizeof filename) return NULL;
    for (char *p = filename + strlen("/var/crash/"); *p; ++p)
        if (*p == '/') *p = '_';
    // Apport uses access time to decide whether the system reporter saw a crash.
    int fd = open(filename, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | O_NOATIME);
    if (fd < 0) return NULL;
    struct stat info;
    FILE *stream = NULL;
    // Apport changes mode 0000 to 0640 only after it has written all fields.
    if (fstat(fd, &info) == 0 && S_ISREG(info.st_mode) && info.st_uid == getuid() &&
        (info.st_mode & S_IRUSR)) stream = fdopen(fd, "r");
    if (!stream) close(fd);
    return stream;
}

static void read_date(const char *value, char *out, size_t size) {
    struct tm tm = {0};
    locale_t english = newlocale(LC_TIME_MASK, "C", (locale_t)0);
    if (!english) return;
    const char *end = strptime_l(value, "%a %b %e %T %Y", &tm, english);
    if (end && !*end) strftime(out, size, "%Y-%m-%dT%H:%M:%S", &tm);
    freelocale(english);
}

static void read_frame(struct apport_report *report, const char *value) {
    const char *alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_:.$";
    value += strspn(value, " \t");
    size_t len = strspn(value, alphabet);
    if (!len || len > 128 || value[len + strspn(value + len, " \t")] != '(') return;
    // Only the symbol name can leave the report. Arguments and paths are private.
    size_t used = strlen(report->stack);
    if (used + len + 2 < sizeof report->stack) {
        report->stack[used++] = '\n';
        memcpy(report->stack + used, value, len);
        report->stack[used + len] = '\0';
    }
}

static int read_fields(FILE *stream, const char *path, const char *slug, struct apport_report *r) {
    enum { NONE, STATUS, FRAMES } section = NONE;
    char line[8192];
    size_t total = 0;
    int continued = 0;
    while (fgets(line, sizeof line, stream)) {
        size_t length = strlen(line);
        total += length;
        if (total > 4 * 1024 * 1024) return 0;
        if (!length || line[length - 1] != '\n') {
            if (!continued && line[0] != ' ') section = NONE;
            continued = 1;
            continue;
        }
        if (continued) {
            continued = 0;
            continue;
        }
        line[length - 1] = '\0';
        if (line[0] == ' ') {
            if (section == FRAMES) read_frame(r, line + 1);
            if (section == STATUS) {
                sscanf(line + 1, "Pid: %u", &r->pid);
                if (!strncmp(line + 1, "Name:", 5) &&
                    !strcmp(line + 6 + strspn(line + 6, " \t"), X2C_TEST_THREAD))
                    r->test_run = 1;
            }
            continue;
        }
        section = NONE;
        if (!strncmp(line, "CoreDump:", 9)) break; // Binary attachments follow text fields.
        char *value = strchr(line, ':');
        if (!value) continue;
        *value++ = '\0';
        value += strspn(value, " ");
        if (!strcmp(line, "ProblemType")) r->crash = !strcmp(value, "Crash");
        else if (!strcmp(line, "ExecutablePath")) r->path_matches = !strcmp(value, path);
        else if (!strcmp(line, "Signal")) r->signal = atoi(value);
        else if (!strcmp(line, "Date")) read_date(value, r->date, sizeof r->date);
        else if (!strcmp(line, "Package")) {
            char pkg[256];
            r->wrong_package = sscanf(value, "%255s", pkg) != 1 || strcmp(pkg, slug);
            if (!r->wrong_package) sscanf(value, "%*s %127[0-9A-Za-z.+:~_-]", r->version);
        } else if (!strcmp(line, "Architecture") || !strcmp(line, "PackageArchitecture")) {
            sscanf(value, "%31[0-9a-z-]", r->architecture);
        } else if (!strcmp(line, "ProcStatus")) section = STATUS;
        else if (!strcmp(line, "StacktraceTop")) {
            section = FRAMES;
            read_frame(r, value);
        }
    }
    return !ferror(stream);
}

int app_crash_read(const char *id, const char *executable, const char *seen,
                   struct crash_report *result) {
    char path[PATH_MAX];
    ssize_t len = readlink("/proc/self/exe", path, sizeof path);
    if (len <= 0 || (size_t)len >= sizeof path) return 0;
    path[len] = '\0';
    const char *base = strrchr(path, '/');
    if (!base || strcmp(base + 1, executable)) return 0;
    FILE *stream = open_report(path);
    if (!stream) return 0;
    struct apport_report report = {0};
    int ok = read_fields(stream, path, executable, &report);
    fclose(stream);
    if (!ok || report.test_run || !report.crash || !report.path_matches || !*report.date ||
        report.wrong_package || report.signal <= 0 || report.signal >= NSIG) return 0;
    int n = snprintf(result->key, sizeof result->key, "%s/%010u", report.date, report.pid);
    if (n < 0 || (size_t)n >= sizeof result->key || strcmp(result->key, seen) <= 0) return 0;
    const char *signal_name = sigabbrev_np(report.signal);
    snprintf(result->date, sizeof result->date, "%.10s", report.date);
    strcpy(result->version, report.version);
    n = snprintf(result->text, sizeof result->text,
        "%s\nPackage version: %s\nApplication ID: %s\nBuild/revision: unavailable in Apport\n"
        "Platform: Ubuntu Linux (%s)\nSignal: %s%s (%d)\nStack:%s",
        executable, *report.version ? report.version : "unavailable in Apport", id, *report.architecture ? report.architecture : "unknown",
        signal_name ? "SIG" : "", signal_name ? signal_name : "unknown",
        report.signal, *report.stack ? report.stack : " unavailable in Apport");
    return n > 0 && (size_t)n < sizeof result->text;
}
