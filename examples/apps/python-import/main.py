"""Import shop.x and call it. Run with the x2c wheel installed:

    python3 main.py
"""
import array

import shop
import x2c

line = {"item": "tea", "count": 3, "price": 4.5}
print("cost:", shop.cost(line))
print("running:", list(shop.running(array.array("d", [1.0, 2.5, 4.0]))))
print("words:", shop.word_counts("to be or not to be"))
print("chosen:", list(shop.chosen(array.array("d", [1.0, 9.0, 3.0]),
                                  lambda price: price > 2)))

cart = shop.Cart.new()
shop.Cart.add(cart, line)
print("total:", shop.Cart.add(cart, {"item": "cup", "count": 1, "price": 6.0}))
print("items:", shop.Cart.items(cart))

try:
    shop.discounted(10.0, 1.5)
except x2c.Error as problem:
    print("error:", problem.cause, problem.fields)
