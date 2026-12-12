/*  number.x -- numeric parsing from canonical byte strings

    The readers require a complete parse and leave caller output untouched on
    failure. Parsing allocates no storage.
*/

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>

/** Parses the entire string as an integer. On success the call writes the
    value through `out` and returns 1. On failure it leaves `out` unchanged and
    returns 0.

    Leading and trailing whitespace are allowed. Any other unconsumed character
    causes failure, so `42` succeeds and `42junk` fails. The parser accepts a
    `+` or `-` sign, the radix prefixes `0x`, `0o`, and `0b`, and C's
    leading-zero octal notation. The value must fit in a `long`.

    ```x2c
    ~long value = 0;
    printf("%d %ld\n", " -0b101 ".try_long(value), value);
    printf("%d\n", "42junk".try_long(value));
    ```
*/
meta native int String.try_long(String str, long &?out) {
  if (!out) return 0;
  if (!str) return 0;
  const char *digits = str;
  while (isspace((unsigned char) *digits)) digits++;
  int negative = 0;
  if (*digits == '+' || *digits == '-') {
    negative = *digits == '-';
    digits++;
  }
  if (digits[0] == '0' &&
      (digits[1] == 'b' || digits[1] == 'B' ||
       digits[1] == 'o' || digits[1] == 'O')) {
    int base = digits[1] == 'b' || digits[1] == 'B' ? 2 : 8;
    const char *number = digits + 2, char *stop = NULL;
    /* strtoul would skip whitespace and take its own sign, so the first byte
       after the prefix must already be a digit of the base. */
    if (number[0] < '0' || number[0] >= '0' + base) return 0;
    errno = 0;
    unsigned long magnitude = strtoul(number, &stop, base);
    if (errno == ERANGE || !_only_space(stop)) return 0;
    unsigned long limit =
      negative ? (unsigned long) LONG_MAX + 1ul : (unsigned long) LONG_MAX;
    if (magnitude > limit) return 0;
    if (!negative) out = (long) magnitude;
    else if (magnitude == limit) out = LONG_MIN;
    else out = -(long) magnitude;
    return 1;
  }
  char *stop = NULL;
  errno = 0;
  long value = strtol(str, &stop, 0);
  if (stop == (const char *) str || errno == ERANGE || !_only_space(stop))
    return 0;
  out = value;
  return 1;
}

/** Parses the entire string as a floating-point number. On success the call
    writes the value through `out` and returns 1. On failure it leaves `out`
    unchanged and returns 0.

    As with `String.try_long`, leading and trailing whitespace are allowed. Any
    other unconsumed character causes failure. For example, `1.5junk` fails.
    The integer prefixes `0o` and `0b` also leave unconsumed text, so `0b101`
    fails.

    The parser accepts the forms recognized by C's `strtod`, including
    hexadecimal floating-point literals such as `0x1p4` and the spellings `inf`
    and `nan`. Overflow or underflow of `double` causes failure.
*/
meta native int String.try_double(String str, double &?out) {
  if (!out) return 0;
  if (!str) return 0;
  char *stop = NULL;
  errno = 0;
  double value = strtod(str, &stop);
  if (stop == (const char *) str || errno == ERANGE || !_only_space(stop))
    return 0;
  out = value;
  return 1;
}

static int _only_space(const char *rest) {
  while (isspace((unsigned char) *rest)) rest++;
  return !*rest;
}
