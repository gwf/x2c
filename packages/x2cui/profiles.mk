# The common package rules read the manifest while parsing the Makefile.
# Only an optional native build needs a derived manifest and CMake.
ifeq ($(shell uname -s),Darwin)
CUI_SYSTEM_LIBS := -Wl,-framework,Cocoa -Wl,-framework,QuartzCore -Wl,-framework,OpenGL
else
CUI_SYSTEM_LIBS := -lX11 -ldl -lm -lpthread
endif

ifneq ($(strip $(CUI_PLATFORM) $(CUI_VULKAN) $(CUI_METAL) $(CUI_TEXT_SHAPING)),)
CUI_PROFILE := $(shell python3 tools/native-profile.py "$(CUI_PLATFORM)" \
  "$(CUI_VULKAN)" "$(CUI_METAL)" "$(CUI_TEXT_SHAPING)")
ifeq ($(CUI_PROFILE),)
$(error Cannot select the requested CUI profile)
endif
DEPENDENCY_MANIFEST := $(firstword $(CUI_PROFILE))
CUI_SYSTEM_LIBS := $(wordlist 2,$(words $(CUI_PROFILE)),$(CUI_PROFILE))
endif
