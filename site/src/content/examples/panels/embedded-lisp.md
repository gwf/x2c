---
title: You are X. Lisp is O.
image: examples/tic-tac-toe.svg
imageAlt: A tic-tac-toe position with X in squares 1 and 2, O in the center and square 3. O has blocked X's top row.
imageWidth: 330
imageHeight: 360
---

<!-- ignore: native bindings, interpreter setup, and move-call excerpts. -->
```x2c,ignore
$lisp.binding(game, "empty?")
static Var _open(int square) {
  if (_empty(square)) return <true>;
  return %();
}

$lisp.binding(game, "wins?")
static Var _wins(int square, String player) {
  if (!_empty(square)) return %();
  char saved = board[square - 1];
  board[square - 1] = player == "X" ? 'X' : 'O';
  int won = _won(board[square - 1]);
  board[square - 1] = saved;
  if (won) return <true>;
  return %();
}

auto Lisp lisp = Lisp.new();
$lisp.install(lisp, game);
auto File strategy = File.open(argv[1], "r");
Lisp.eval_file(lisp, strategy);

// On each O turn:
square = lisp.eval(%(choose-move));
```

The binding decorator makes `empty?` and `wins?` available in Lisp. To test a move, `wins?` plays it on the native board, checks for a win, and restores the square.

<section class="code-note" data-code-line="18">

### Load the opponent.

Install the bindings, load the strategy, then call `choose-move` on each
O turn. It returns a square number; the host checks and plays it.

</section>
