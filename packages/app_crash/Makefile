PACKAGE := app_crash
include ../package.mk

PACKAGE_C_FLAGS := --c-include-dir src
PACKAGE_NATIVE :=
SUPPORT := builds/libapp_crash_support.a
PACKAGE_LINK := $(CURDIR)/$(SUPPORT)
DEPENDENCY_MANIFEST := bundle.json
PACKAGE_TEST_COMMAND := python3 tests/run-client.py
ifeq ($(shell uname -s),Darwin)
READER := src/report-macos.m
PACKAGE_LINK += -framework Foundation
else
READER := src/report-linux.c
endif

$(PACKAGE_ARCHIVE) $(PACKAGE_RESPONSE): $(SUPPORT)

$(SUPPORT): builds/reader.o builds/job.o
	$(AR) rcs $@ $^

builds/reader.o: $(READER) src/crash-reader.h | builds
	$(CC) $(CPPFLAGS) $(CFLAGS) -fPIC $(if $(filter %.m,$<),-fobjc-arc) -c $< -o $@

builds/job.o: src/crash-job.c src/crash-job.h src/crash-reader.h | builds
	$(CC) $(CPPFLAGS) $(CFLAGS) -fPIC -pthread -c $< -o $@

# The package imports FileStore for the per-user acknowledgment. Build its
# interface before translation when building from a fresh checkout.
.PHONY: crash-store
crash-store:
	$(MAKE) -C ../file_store X2C="$(abspath $(PACKAGE_COMPILER))" build

$(PACKAGE_TRANSLATED): | crash-store

check: test
