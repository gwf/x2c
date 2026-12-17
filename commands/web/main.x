/*  main.x -- package and serve web applications */
#pragma x2c strict-regions
#include "system-macros.x"
#include "utils.x"
#include <errno.h>
#include <string.h>
#include <unistd.h>

String x2c_embedded_identity(void);

int main(int argc, char **argv) {
  x2c_initialize_command_environment(argv[0], x2c_embedded_identity());
  String op = argc > 1 ? String.new(argv[1]) : NULL;
  int help = op == "--help" || op == "-h";
  int serve = op == "host" || op == "preview";
  int paired = serve && argc > 2 && !strcmp(argv[2], "--pair");
  if (!(op == "pack" && argc == 4) && !(serve && argc >= 3 + paired && argc <= 5 + paired)) {
    puts($dedent(%"
      Usage:
        x2c web pack PUBLIC RELEASE
        x2c web host RELEASE [LOCAL_IPV4 [PORT]]
        x2c web preview PUBLIC [LOCAL_IPV4 [PORT]]
        x2c web host --pair GUIDE [LOCAL_IPV4 [PORT]]
        x2c web preview --pair GUIDE [LOCAL_IPV4 [PORT]]

      Pack a finished web app into a new directory, serve a release over
      HTTPS, or preview the public files without writing a release.
      With --pair, serve GUIDE/index.html and GUIDE/demo alongside
      GUIDE-offline (host) or a package built from GUIDE/demo (preview).
      Requires Node 26. Hosting uses an existing mkcert CA trusted by the
      phone. The default port is 8443. Use 127.0.0.1 for loopback only."));
    return help ? 0 : 2;
  }
  Path tools = Path.join(x2c_get_root(), "etc/web");
  if (!tools.is_dir())
    tools = Path.join(x2c_get_root(), "tools/app-package/home-screen");
  char **args = xcalloc(argc + 2, sizeof(char *));
  args[0] = "node";
  args[1] = tools.join(op == "pack" ? "package.mjs" : "host.mjs");
  int next = 2;
  if (op == "preview") args[next++] = "--preview";
  for (int i = 2; i < argc; i++) args[next++] = argv[i];
  execvp("node", args);
  Diagnostics.driver_error(%"cannot run Node 26: $(String.new(strerror(errno)))");
}
