/* The Computer Language Benchmarks Game: binary-trees.
   Every node is an ordinary heap class with two child fields. Leaves allocate
   the same Node as interior nodes. Workers at each depth build their trees
   in separate arenas. */

#include <stdio.h>
#include <stdlib.h>

class Node { Node left, right; } *;

int main(int argc, char **argv) {
  int maximum = argc > 1 ? atoi(argv[1]) : 10;
  if (maximum < 6) maximum = 6;
  {
    Scope.open_arena();
    defer Scope.close();
    Node stretch = _tree(maximum + 1);
    printf("stretch tree of depth %d\t check: %ld\n",
      maximum + 1, stretch.check());
  }
  Scope retained = auto Scope.new_arena();
  Node long_lived;
  auto (&retained) long_lived = _tree(maximum);
  for (int depth = 4; depth <= maximum; depth += 2) {
    long iterations = 1L << (maximum - depth + 4);
    printf("%ld\t trees of depth %d\t check: %ld\n",
      iterations, depth, _check_depth(depth, iterations));
  }
  printf("long lived tree of depth %d\t check: %ld\n",
    maximum, long_lived.check());
  return 0;
}

static long _check_depth(int depth, long iterations) {
  Array jobs = auto [];
  long checks[6] = {};
  for (int worker = 0; worker < 6; worker++) {
    long count = iterations * (worker + 1) / 6 - iterations * worker / 6;
    long *result = &checks[worker];
    jobs.push(%!() => { *result = _check_trees(depth, count); });
  }
  long total = 0;
  Thread.run(jobs);
  for (int i = 0; i < 6; i++) total += checks[i];
  return total;
}

static long _check_trees(int depth, long count) {
  long check = 0;
  for (long i = 0; i < count; i++) {
    Scope.open_arena();
    defer Scope.close();
    check += _tree(depth).check();
  }
  return check;
}

static void Node.init(Node tree, Node left, Node right) {
  tree.left = left;
  tree.right = right;
}

static Node _tree(int depth) {
  if (!depth) return Node.new(NULL, NULL);
  return Node.new(_tree(depth - 1), _tree(depth - 1));
}

static long Node.check(Node tree) =>
  tree.left ? 1 + tree.left.check() + tree.right.check() : 1;
