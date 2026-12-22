# Invoke from packages/x2cui alongside its Makefile.
vpath examples/%.x ../..
CBN := $(filter-out chrome.x,$(notdir $(wildcard ../../examples/cbn/*.x)))
.PHONY: cbn-web
cbn-web: $(addprefix builds/web/cbn/,$(CBN:.x=.js))
