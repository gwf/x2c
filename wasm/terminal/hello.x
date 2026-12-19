// A line-oriented program uses the same terminal as a full-screen one.
int main(void) {
  puts("Type a name, or press Enter on an empty line to finish.");
  while (1) {
    Stdout.puts("Name? ");
    Stdout.flush();
    String line = Stdin.readline();
    if (!line) break;
    line = line.strip();
    if (!line.len()) break;
    Stdout.printf("Hello, %s!\n", line);
  }
  puts("Goodbye.");
  return 0;
}
