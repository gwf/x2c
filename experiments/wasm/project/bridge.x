/* Appended to the private copy of src/meta-helper-client.x only. */
extern int in_process(void);
extern int run_guest(void *call, MetaHelper helper, double deadline, List *failure);
extern void record_bytes(int reply, const void *bytes, size_t size);
extern void elapsed_call(double start);

// Return to Wasmtime before propagating compiler errors to the caller.
List answer_guest(void *opaque) {
  Call *call = opaque;
  List failure = NULL;
  try {
    Var request;
    if (_take_frame(request)) {
      match (request) case %(query ?(String operation) ?(List operands)): {
        _answer(*call, operation, operands);
        return NULL;
      }
    }
    raise %(bad-query);
  }
  catch %(?code *detail): failure = Error.snapshot(cons(code, detail));
  return failure;
}

static void _run_guest(Call &call) {
  List failure = NULL;
  int status = run_guest(&call, active, call.deadline, &failure);
  if (status > 0) return;
  active.reset = 1;
  match (failure) case %(?code *detail): Error.raise(code, detail);
  if (status < 0) _overdue(call);
  _stop(SIGKILL);
  _stopped(call, "the Wasm guest trapped");
}
