/*  shop.x -- a module that Python imports

    Install the x2c wheel, then run `python3 main.py` in this directory.
    Python compiles this file on the first `import shop` and calls its
    public functions. Nothing here mentions Python.
*/

#include "substring-map.x"
#include "typed-array.x"
#include "typed-map.x"

/** One line of an order. */
typedef struct Line { String item; int count; double price; } Line;

/** An order under construction. */
typedef struct Cart { Array lines; double sum; } *Cart;

/** Returns what one order line costs. */
double cost(Line line) => line.count * line.price;

/** Returns `price` after `discount`, a fraction from 0 to 1.
    Raises: `<bad-arg>` when `discount` is outside that range.
*/
double discounted(double price, double discount) {
  if (discount < 0 || discount > 1)
    raise %(bad-arg (operation "discounted") (discount $discount));
  return price * (1 - discount);
}

/** Returns the sum of `prices` after each one, in the same order. */
ArrayDbl running(ArrayDbl prices) {
  ArrayDbl out = ArrayDbl.new();
  double sum = 0;
  foreach (double price in prices) out.push(sum += price);
  return out;
}

/** Returns how often each word of `text` occurs. */
MapSubInt word_counts(String text) {
  MapSubInt counts = MapSubInt.new();
  foreach (Substr word in text) counts.increment(word);
  return counts;
}

/** Returns the prices for which `keep` returns a true value. */
ArrayDbl chosen(ArrayDbl prices, Func keep) {
  ArrayDbl out = ArrayDbl.new();
  foreach (double price in prices)
    if (keep(price).truth()) out.push(price);
  return out;
}

/** Returns an empty cart. */
Cart Cart.new(void) {
  Cart cart = Scope.malloc(sizeof(struct Cart));
  cart.lines = [];
  cart.sum = 0;
  return cart;
}

/** Adds one line to the cart and returns the cart's new total. */
double Cart.add(Cart cart, Line line) {
  cart.lines.push(line.item);
  return cart.sum += cost(line);
}

/** Returns the item of each line, in the order added. */
Array Cart.items(Cart cart) => cart.lines;
