/* Equal case labels of one String switch are reported. */
int pick(String s, int n) {
  switch (s) {
    case "a": return 1;
    case "b":
      switch (s) { case "a": return 4; }
      return 2;
    case "a": return 3;
    case ("" "b"): return 5;
  }
  return n;
}
