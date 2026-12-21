builds/web/device.js: builds/web/device-glue.o
builds/web/device.js: WEB_NATIVE := builds/web/device-glue.o
builds/web/device.rsp: examples/device-host.h
builds/web/device-glue.o: web/device.c | builds/web
	$(WASM_CC) -Os -c $< -o $@
