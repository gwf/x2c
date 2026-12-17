(module
  (import "compiler" "query" (func $query (param i32)))
  (memory (export "memory") 1)
  (data (i32.const 0) "33\0a(query \22Type_is_text\22 ((\22Name\22)))")
  (data (i32.const 48) "33\0a(query \22Type_is_text\22 ((\22Size\22)))")
  ;; The digit in "10\n(answer N)" starts at offset 11.
  (func $text (param $p i32) (result i32)
    (call $query (local.get $p))
    (i32.sub (i32.load8_u (i32.const 107)) (i32.const 48)))
  (func (export "score") (param $n i32) (result i32)
    (local $sum i32)
    (loop $pair
      (local.set $sum (i32.add (local.get $sum) (call $text (i32.const 0))))
      (local.set $sum (i32.sub (local.get $sum) (call $text (i32.const 48))))
      (br_if $pair (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (local.get $sum)))
