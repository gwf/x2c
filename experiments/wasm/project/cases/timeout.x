meta static int slow(int spin) {
  volatile int running = spin;
  while (running) {}
  return 41;
}

int first(void) => $slow(1);
int second(void) => $slow(0);
