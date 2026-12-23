#include "x2c.x"

/* A lambda that shares an array by reference reads the bounds the array was
   declared with, whatever later happens to the names in them. */

#define MACRO_COUNT 4
enum { FILE_COUNT = 3 };

static int calls = 0;

static int next_count(void) { return ++calls + 2; }

static int changed_bound(void) {
  int n = 4;
  int a[n];
  n = 7;
  Func f = %!(int i) using &a, &n => {
    a[i] = n++;
    return (int) (sizeof a / sizeof *a);
  };
  int count = f(3).int();
  return a[3] * 100 + n * 10 + count;
}

static int called_bound(void) {
  int a[next_count()];
  Func f = %!(int i) using &a => {
    a[i] = 6;
    return (int) (sizeof a / sizeof *a);
  };
  int count = f(0).int();
  return a[0] * 100 + count * 10 + calls;
}

static int nested(int n) {
  int a[2][n];
  Func outer = %!(int i) using &a => {
    Func inner = %!(int j) using &a => {
      a[i][j] = 8;
      return (int) (sizeof a[0] / sizeof(int));
    };
    return inner(n - 1);
  };
  int count = outer(1).int();
  return a[1][n - 1] * 10 + count;
}

static int pointer(int n) {
  int a[2][n];
  a[1][0] = 5;
  int (*p)[n] = a;
  Func f = %!() using &p => { p++; return p[0][0]; };
  return f().int();
}

static int in_loop(int n) {
  int sum = 0;
  for (int k = 1; k <= n; k++) {
    int a[k];
    Func f = %!(int v) using &a, &sum => {
      a[k - 1] = v;
      sum += a[k - 1] * (int) (sizeof a / sizeof *a);
    };
    f(k);
  }
  return sum;
}

inline int from_inline(int n) {
  int a[n];
  Func f = %!(int i) using &a => { a[i] = 3; };
  f(1);
  return a[1];
}

static Func escaping(int n) {
  int a[n];
  for (int i = 0; i < n; i++) a[i] = i;
  return %!(int i) using &a => a[i] += 10;
}

/* A constant bound stays one, so the lambda can size its own arrays. */
static int constant_bounds(void) {
  enum { LOCAL_COUNT = 5 };
  int a[MACRO_COUNT], b[FILE_COUNT], c[LOCAL_COUNT];
  Func f = %!() using &a, &b, &c => {
    int d[sizeof a / sizeof *a] = {0};
    int e[sizeof b / sizeof *b] = {0};
    int g[sizeof c / sizeof *c] = {0};
    c[4] = 2;
    return (int) ((sizeof d + sizeof e + sizeof g) / sizeof(int)) +
           d[0] + e[0] + g[0];
  };
  return f().int() * 10 + c[4];
}

/* An array parameter is a pointer, so the caller's array changes. */
static void fixed_parameter(int a[3]) {
  Func f = %!(int i) using &a => { a[i] = 1; };
  f(2);
}

static void variable_parameter(int n, int a[n][n]) {
  Func f = %!(int i, int j) using &a => { a[i][j] += 2; };
  f(1, 2);
}

int main(void) {
  printf("%d %d\n", changed_bound(), called_bound());
  printf("%d %d %d\n", nested(4), pointer(3), in_loop(3));
  printf("%d %d\n", from_inline(2), constant_bounds());
  Func kept = escaping(4);
  kept(2);
  printf("%d\n", kept(2).int());
  int row[3] = {0}, grid[3][3] = {{0}};
  fixed_parameter(row);
  variable_parameter(3, grid);
  printf("%d %d\n", row[2], grid[1][2]);
  return 0;
}
