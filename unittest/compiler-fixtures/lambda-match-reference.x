int main(void) {
  if (%(2 3) ~= %(?(int a) ?(int n)) && n > 0) {
    Func advance = %!() using &n => n++;
    n += a;
    int before = advance().int();
    printf("%d %d\n", before, n);
  }
  if (%(4) ~= %(?n)) {
    Func read = %!() using &n => n;
    n = 7;
    printf("%d\n", read().int());
  }
  return 0;
}
