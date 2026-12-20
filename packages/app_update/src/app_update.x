/* User-initiated native updates from an application's HTTPS Pages release. */
#include "x2c.x"
#include "json.x"
#include "update-worker.h"
#include <unistd.h>

class AppUpdate struct {
  const char *id, *slug, *home, *version, *build, *commit;
  const char *next_version, *next_build, *next_commit, *asset, *hash, *detail;
  char *installed_path;
  Symbol state;
  struct x2c_update_job *job;
} *;

/** Creates an idle update client from the identity compiled into this app. */
AppUpdate AppUpdate.new(String id, String slug, String home, String version,
                        String build, String commit) {
  if (!id || !slug || strspn(slug, "abcdefghijklmnopqrstuvwxyz0123456789-") != strlen(slug)
      || !_origin(home) || !_numeric(version) || !_numeric(build) || !_revision(commit))
    raise %(bad-arg (operation "AppUpdate.new") (reason "invalid compiled release identity"));
  AppUpdate u = xcalloc(1, sizeof *u);
  u.id = strdup(id); u.slug = strdup(slug); u.home = strdup(home);
  u.version = strdup(version); u.build = strdup(build); u.commit = strdup(commit);
  u.state = <idle>;
  return u;
}

/** Checks the release record. A busy client finishes its current operation. */
void AppUpdate.check(AppUpdate u) {
  if (u.job || u.state == <installed>) return;
  _forget(u);
  if (!x2c_update_asset_suffix()) { _set(u, <failed>, "Updates are unavailable on this platform."); return; }
  String home = String.new(u.home);
  String feed = home + (home.endswith("/") ? "release.json" : "/release.json");
  u.job = x2c_update_fetch(feed);
  if (u.job) _set(u, <checking>, "Checking for updates...");
  else _set(u, <failed>, "Could not start the update check.");
}

/** Downloads and installs only the candidate from the last successful check. */
void AppUpdate.install(AppUpdate u) {
  if (u.state != <available>) return;
  u.job = x2c_update_apply(u.asset, u.hash, u.id, u.slug, u.next_version, u.next_build,
      u.version, u.build, u.commit, u.next_commit);
  if (u.job) _set(u, <installing>, "Downloading and installing the update...");
  else _set(u, <failed>, "Could not start the update.");
}

/** Polls without waiting. The two busy phases are checking and installing. */
Symbol AppUpdate.phase(AppUpdate u) {
  if (!u.job || !x2c_update_done(u.job)) return u.state;
  struct x2c_update_job *job = u.job;
  u.job = NULL;
  defer x2c_update_release(job);
  const char *error = x2c_update_error(job);
  if (*error) _set(u, <failed>, error);
  else if (u.state == <checking>) {
    Pool.open();
    defer Pool.close();
    try { _read(u, Json.parse(String.new(x2c_update_result(job)))); }
    catch %(*): { _set(u, <failed>, "The release site returned an invalid release record."); }
  } else {
    u.installed_path = strdup(x2c_update_result(job));
    _set(u, <installed>, "Update installed. Quit and reopen the app to use it.");
  }
  return u.state;
}

/** Returns the user-facing detail associated with the last observed phase. */
String AppUpdate.message(AppUpdate u) => String.new(u.detail);

/** Releases this client. A confirmed installation may finish while the app is open. */
AppUpdate AppUpdate.close(AppUpdate u) {
  if (!u) return NULL;
  x2c_update_release(u.job);
  _forget(u);
  free((void *)u.id); free((void *)u.slug); free((void *)u.home);
  free((void *)u.version); free((void *)u.build); free((void *)u.commit);
  free((void *)u.detail);
  free(u.installed_path);
  xfree(u);
  return NULL;
}
void AppUpdate.free(AppUpdate u) { u.close(); }

static void _set(AppUpdate u, Symbol state, const char *detail) {
  free((void *)u.detail);
  u.detail = strdup(detail);
  u.state = state;
}

static void _forget(AppUpdate u) {
  free((void *)u.asset); free((void *)u.hash); free((void *)u.next_version); free((void *)u.next_build); free((void *)u.next_commit);
  u.asset = NULL; u.hash = NULL; u.next_version = NULL; u.next_build = NULL; u.next_commit = NULL;
}

static bool _hex(const char *text, size_t length) =>
  text && strlen(text) == length && strspn(text, "0123456789abcdef") == length;

static bool _revision(const char *text) => _hex(text, 40) || _hex(text, 64);

static bool _numeric(const char *text) {
  if (!text) return false;
  while (true) {
    size_t length = strspn(text, "0123456789");
    if (!length) return false;
    text += length;
    if (!*text) return true;
    if (*text++ != '.') return false;
  }
}

// Compare arbitrary-length decimal components without integer overflow.
// Missing trailing components have value zero.
static int _compare(const char *left, const char *right) {
  while (*left || *right) {
    while (*left == '0') left++;
    while (*right == '0') right++;
    size_t a = strspn(left, "0123456789"), b = strspn(right, "0123456789");
    if (a != b) return a > b ? 1 : -1;
    int order = strncmp(left, right, a);
    if (order) return order;
    left += a; right += b;
    if (*left) left++;
    if (*right) right++;
  }
  return 0;
}

// A fixed Pages homepage supplies the authority for both requests. The server's
// downloads field can select the expected artifact only at the exact derived URL.
static String _origin(String home) {
  if (!home || !home.startswith("https://") || strpbrk(home, "@?#\\\r\n\t ")) return NULL;
  const char *host = home + 8, *end = strchr(host, '/');
  if (!end) end = host + strlen(host);
  if (end == host) return NULL;
  if (strspn(host, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-:[]") != (size_t)(end-host))
    return NULL;
  return String.printf("%.*s", (int)(end-home), home);
}

static void _read(AppUpdate u, Map release) {
  String id = release["id"].string(), home = release["homepage"].string();
  String version = release["version"].string(), build = release["build"].string(), commit = release["commit"].string();
  if (!id || strcmp(id, u.id) || !home || strcmp(home, u.home)) {
    _set(u, <failed>, "The release record belongs to a different application.");
    return;
  }
  if (!_numeric(version) || !_numeric(build) || !_revision(commit))
    raise %(bad-arg (operation "update release identity"));
  int version_order = _compare(version, u.version);
  int order = version_order ? version_order : _compare(build, u.build);
  if (order < 0 || (!order && !strcmp(commit, u.commit))) {
    _set(u, <current>, "You are up to date.");
    return;
  }
#ifdef __linux__
  // For equal dotted numbers, Debian sorts a missing trailing .0 before a present one.
  if (!version_order && version.count(".") < String.new(u.version).count(".")) {
    _set(u, <failed>, String.printf("Ubuntu would treat version %s as a downgrade from %s.", version, u.version));
    return;
  }
#endif
  String name = String.new(u.slug) + String.new(x2c_update_asset_suffix());
  String target = _origin(home) + "/downloads/" + String.new(u.slug) + "/" + name;
  Array files = release["downloads"];
  Map checksums = release["sha256"];
  String hash = checksums[name].string();
  if (!files.contains(target) || !_hex(hash, 64))
    raise %(bad-arg (operation "update platform package"));
  u.asset = strdup(target); u.hash = strdup(hash);
  u.next_version = strdup(version); u.next_build = strdup(build); u.next_commit = strdup(commit);
  _set(u, <available>, String.printf("Version %s (build %s, %.8s) is available.", version, build, commit));
}

// One handoff on the UI thread, surviving destruction of the window and client.
static char *restart_path, *restart_argument;

/** Arm only after the application accepts shutdown. Copy the optional resume argument. */
bool AppUpdate.restart(AppUpdate u, String argument) {
  if (u.state != <installed> || restart_path || !u.installed_path || access(u.installed_path, X_OK))
    return false;
  if (argument && !(restart_argument = strdup(argument))) return false;
  restart_path = u.installed_path;
  u.installed_path = NULL;
  return true;
}

/** Launch the installed executable after normal cleanup. No shell or replay of original arguments. */
int AppUpdate.relaunch(void) {
  if (!restart_path) return 0;
  int status = x2c_update_launch(restart_path, restart_argument);
  free(restart_path);
  free(restart_argument);
  restart_path = restart_argument = NULL;
  return status;
}
