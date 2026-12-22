---
title: Put packages to work
run: |
  x2c install greet
  examples="$(x2c env home)/examples"
  x2c run "$examples/power/greet-client.x"
---

Draw a chart, query a database, or train a model. Each of the ten examples includes the code, the result, and instructions for running the complete program.

Build a package once and import it by name. Each package has its own namespace, so two libraries can use the same names. You can call the native API directly or use the x2c types and methods that a package supplies. Packages can also define Lisp bindings and decorators.
