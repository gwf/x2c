/*  main.x -- external build, run, and script command

    Copyright (c) 2026 Gary William Flake.
*/
#pragma x2c strict-regions
#include "system-macros.x"
#include "workflow.x"
#include "script.x"

String x2c_embedded_identity(void);

int main(int argc, char **argv) {
  x2c_initialize_command_environment(argv[0], x2c_embedded_identity());
  if (argc == 2 && (!strcmp(argv[1], "--help") || !strcmp(argv[1], "-h"))) {
    puts(
      $dedent(%"
        usage: x2c-build <build|run|script> [OPTIONS] [INPUTS...]
        Use x2c-build <operation> --help for operation options."));
    return 0;
  }
  auto Array arguments = CliRequest.command_arguments(argc, argv);
  if (!arguments) arguments = CliRequest.read_arguments(argc, argv);
  String operation = arguments.len() ? arguments[0] : NULL;
  int prerequisites = operation == "test-prerequisites";
  int packages = operation == "translated-packages";
  if (prerequisites || packages) arguments[0] = "build";
  else if (operation != "build" && operation != "run" && operation != "script")
    Diagnostics.driver_error("expected build, run, or script");
  CliRequest request = CliRequest.parse_arguments(arguments);
  if (packages) {
    report_translated_packages(request);
    return 0;
  }
  if (!Compiler.driver_executable())
    Diagnostics.driver_error("matching x2c compiler is unavailable");
  Build.initialize();
  String diagnostics = request.diagnostics_file;
  if (diagnostics && !diagnostics_write_json(diagnostics))
    Diagnostics.driver_error(%"cannot open diagnostics file '$diagnostics'");
  int cached = request.command == <script> ||
    (request.command == <run> && request.inputs && !request.output &&
     !request.build_dir && !request.save_temps && !request.compile_commands &&
     !request.manifest && !request.target && !request.profile);
  if (!cached && (request.clean || request.rebuild))
    Diagnostics.driver_error(
      "--clean and --rebuild require a cached run with explicit inputs");
  if (cached && request.prepare_script()) return 0;
  int running = request.command == <run>;
  report_configure(
    request.quiet || (running && !request.verbose),
    request.plain, request.color_mode,
    (request.verbose && !running) || request.debugging,
    request.dry_run, request.inspects());
  Compiler.configure_logging(request.debugging);
  Frontend.load_support(request);
  Context command = Context.open_isolated_named("compiler command");
  int status = prerequisites ? build_prerequisites(request) :
    build_request(request, cached);
  command.close();
  if (cached && !status) status = request.run_script();
  return status;
}
