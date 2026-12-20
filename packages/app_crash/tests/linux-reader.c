// Build on Linux: cc -Wall -Wextra -Werror tests/linux-reader.c -o /tmp/linux-reader
#include "../src/report-linux.c"
#include <assert.h>

int main(void) {
    FILE *record = tmpfile();
    assert(record);
    fputs("ProblemType: Crash\nProcCmdline: ", record);
    for (int i = 0; i < 16000; ++i) fputc('x', record);
    fputs("\nExecutablePath: /usr/bin/demo\nDate: Fri Dec 11 22:01:45 2026\n"
          "Package: demo 1.5.2\nPackageArchitecture: amd64\nSignal: 6\n"
          "ProcStatus:\n Name: demo\n Pid:\t742\n"
          "StacktraceTop:\n draw (document=\"secret\") at /home/someone/file.c:32\n"
          " /home/someone/private\n render() from /secret/library.so\n"
          "CoreDump: base64\n AAAAAA\n", record);
    rewind(record);
    struct apport_report report = {0};
    assert(read_fields(record, "/usr/bin/demo", "demo", &report));
    assert(!report.test_run && report.crash && report.path_matches && report.signal == 6 && report.pid == 742);
    assert(!strcmp(report.version, "1.5.2") && !strcmp(report.architecture, "amd64"));
    assert(!strcmp(report.date, "2026-12-11T22:01:45"));
    assert(!strcmp(report.stack, "\ndraw\nrender"));
    rewind(record);
    struct apport_report mismatch = {0};
    assert(read_fields(record, "/other/demo", "other", &mismatch));
    assert(!mismatch.path_matches && mismatch.wrong_package && !*mismatch.version);
    FILE *bare = fmemopen("ProblemType: Crash\n", 19, "r");
    assert(bare);
    struct apport_report missing = {0};
    assert(read_fields(bare, "/usr/bin/demo", "demo", &missing));
    assert(!missing.wrong_package && !*missing.version);
    fclose(bare);
    char marked[] = "ProcStatus:\n Name:\tx2c-test-run\n Pid:\t743\n";
    FILE *test = fmemopen(marked, sizeof marked - 1, "r");
    struct apport_report automated = {0};
    assert(test && read_fields(test, "/usr/bin/demo", "demo", &automated));
    assert(automated.test_run && automated.pid == 743);
    fclose(test);
    fclose(record);
    return 0;
}
