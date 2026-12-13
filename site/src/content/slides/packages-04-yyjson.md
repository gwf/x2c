---
slug: yyjson
section: packages
run: |
  (cd packages/yyjson &&
    make builds/service-health && ./builds/service-health)
tab: yyjson
title: JSON and the Autobots.
links:
  - label: Full source
    href: https://github.com/gwf/x2c/blob/main/packages/yyjson/examples/service-health.x
  - label: Package guide
    href: https://github.com/gwf/x2c/blob/main/packages/yyjson/README.md
---

<!-- ignore: source excerpt; the complete example requires its optional package and setup. -->
```x2c,ignore
import "yyjson" as json;

auto {
  Map config = json.Json.read_file("examples/services.json");
  Array services = config["services"];
  Array unhealthy = [];

  foreach (Map service, services) {
    String mark = service["healthy"].truth() ? "ok" : "DOWN";
    printf("%s", %"  $(service["name"]):$(service["port"]) $mark\n");
    if (!service["healthy"].truth())
      unhealthy.push(service["name"]);
  }

  Var report = unhealthy;
  json.Json.write_file(report, "/tmp/unhealthy.json");
}
```

Read a JSON file into ordinary Maps and Arrays, then use the same
indexing and iteration as any other x2c collection. Each service supplies
a name, port, and health flag; the report marks it `ok` or `DOWN`.

Write the names of the services marked `DOWN` to a JSON array. In this run only `release-worker` failed the health check.

The program writes `/tmp/unhealthy.json`, replacing any previous file at that path.

```text
region us-west, 3 services
  artifact-api:8080 ok
  release-worker:9100 DOWN
  docs-site:443 ok
wrote ["release-worker"] to /tmp/unhealthy.json
```
