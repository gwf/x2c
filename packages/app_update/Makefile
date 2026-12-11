PACKAGE := app_update
include ../package.mk

PACKAGE_C_FLAGS := --c-include-dir src
# Meta helpers link native inputs separately from the app archive.
SUPPORT_SOURCES := $(PACKAGE_NATIVE)
PACKAGE_NATIVE :=
PACKAGE_LINK := $(CURDIR)/builds/libapp_update_support.a
DEPENDENCY_MANIFEST := bundle.json
PACKAGE_TEST_COMMAND := python3 tests/releases.py

check: test

$(PACKAGE_ARCHIVE) $(PACKAGE_RESPONSE): builds/libapp_update_support.a

builds/libapp_update_support.a: $(SUPPORT_SOURCES) src/update-worker.h src/install-platform.h package-build-force | builds
	"$(X2C)" build --kind static-library --output $@ --build-dir builds/support \
	  $(PACKAGE_C_FLAGS) $(SUPPORT_SOURCES)
