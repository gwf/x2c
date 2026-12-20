PACKAGE := app_native
include ../package.mk

PACKAGE_C_FLAGS := --c-include-dir ../x2cui/deps/include
PACKAGE_X_FLAGS += -I ../x2cui/deps/include

.PHONY: native-deps
native-deps:
	@for p in x2cui app_update app_crash; do \
	  $(MAKE) -C ../$$p X2C="$(abspath $(PACKAGE_COMPILER))" build || exit 1; \
	done

$(PACKAGE_TRANSLATED): | native-deps
# The hidden window still needs a desktop session.
check: build $(PACKAGE_TEST_PROGRAMS)
.PHONY: check-window
check-window: test
