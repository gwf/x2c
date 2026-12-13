/*  shared-threads.x -- isolated workers with shared coordinated state */

#include "system-macros.x"

typedef struct Work {
  String name;
  int iterations;
  int *counter;
  Mutex mutex;
} Work;

int main(void) {
  int counter = 0;
  Mutex mutex = auto Mutex.new();

  List *events = xcalloc(1, sizeof *events);
  Logger logger = Logger.new(<info>);
  defer {
    logger.free();
    xfree(events);
  }
  logger.add_memory_sink(events);
  Logger previous = log_set_global_logger(logger);
  defer log_set_global_logger(previous);

  Work alpha = { "alpha", 1000, &counter, mutex };
  Work beta = { "beta", 1000, &counter, mutex };
  Thread alpha_thread = Thread.start_raw_exported(count, &alpha, sizeof(alpha));
  Thread beta_thread = Thread.start_raw_exported(count, &beta, sizeof(beta));

  Map alpha_result = alpha_thread.join();
  Map beta_result = beta_thread.join();
  alpha_thread.free();
  beta_thread.free();

  printf("counter: %d\n", counter);
  printf("events: %d\n", (*events).len());
  printf("alpha: %s\n", alpha_result[<message>].string());
  printf("beta: %s\n", beta_result[<message>].string());
  printf("parent strings reused: %s\n",
         alpha_result[<name>].string() == alpha.name &&
         beta_result[<name>].string() == beta.name ? "yes" : "no");

  return 0;
}

static Var count(const void *input, size_t input_size) {
  const Work *work = input;
  if (input_size != sizeof(Work))
    raise %(bad-arg (operation "count worker"));

  for (int i = 0; i < work.iterations; i++) {
    String scratch = %"$(work.name)-$i";
    List garbage = %(iteration $i scratch $scratch);
    (void) garbage;

    $lock(work.mutex) { (*work.counter)++; }
  }

  String message = %"$(work.name) complete";
  log_info(<worker>, %(message $message));
  Map result = {
    name: work.name,
    message: message
  };
  return result;
}
