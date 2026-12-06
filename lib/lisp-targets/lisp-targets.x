/*  lisp-targets.x -- the native operations a Lisp session can bind

    Copyright (c) 2026 Gary William Flake.

    `bind` resolves a name through the session callbacks `lisp.x` adapts and
    then through the table this unit builds: the library operations Lisp code
    names, every operation the modules included here advertise with `meta`,
    and adapters for the operations that need the active session or a check.
    This unit includes the optional modules the evaluator binds so that
    `lisp.x`, which the implicit prelude includes, does not: every unit
    replays an included file's includes, private ones too, so the prelude
    would carry their source APIs into every program.
*/

#pragma once
#include "x2c.x"

#include "args.x"
#include "encoding.x"
#include "path.x"
#include "random.x"
#include "time.x"
#include "url.x"
#include "diff.x"
#include "digest.x"
#include "json.x"
module {
  "algorithms.x",
}
#include "list-selectors.x"
#include "process.x"
#include "regex.x"
#include "typed-array.x"
#include "typed-list.x"
#include "typed-map.x"

/* The direct targets let the compiler generate their call adapters and
   read each signature from the declared prototype. The `x2c_` operations
   `meta.x` declares exist only inside a compiler, which supplies them. */
static macro Expression $lisp.native.target.map() =>
  $_x2c_target_map($_x2c_native_rows(<lisp>, %(
  (Var_is_void)
  (String_base64_encode)
  (String_base64_decode)
  (String_base64_decode_bytes)
  (String_hex_encode)
  (String_hex_decode)
  (String_hex_decode_bytes)
  (String_percent_encode)
  (String_percent_decode)
  (Path_is_file)
  (Path_is_executable)
  (Path_size)
  (Path_modified_time)
  (Path_glob)
  (Path_exists)
  (Path_glob_match)
  (Path_remove_file)
  (Path_move_to)
  (Path_remove_tree)
  (Path_copy_tree)
  (Path_absolute)
  (Path_list_dir)
  (Path_make_dirs)
  (Path_is_dir)
  (Path_copy_file)
  (Path_symlink_to)
  (Path_read_text)
  (Path_write_text)
  (Path_temp_dir)
  (Time_sleep)
  (Time_unix_seconds)
  (Time_compare)
  (Time_str)
  (Time_format)
  (Time_format_local)
  (DateTime_str)
  (Url_str)
  (Url_parse_query)
  (Url_format_query)
  (Args_parse)
  (Duration_total_seconds)
  (Uuid_v4 (as Random_uuid_v4))
  (Path_walk (as Path_walk_into))
  (Func_apply)
  (Func_signature)
  (String_try_next)
  (Split_try_next)
  (List_try_next)
  (Array_try_next)
  (Map_try_next)
  (Iter_try_next)
  (List_try_match)
  (List_try_match_replace)
  (List_try_search)
  (Map_try_get)
  (Map_try_del)
  (lisp_car (as Var_car))
  (lisp_cdr (as Var_cdr))
  (Var_cons)
  (lisp_atom)
  (lisp_pair)
  (lisp_list)
  (lisp_eq)
  (lisp_type)
  (lisp_number)
  (lisp_string)
  (lisp_symbol)
  (lisp_procedure)
  (List_reverse)
  (List_concat)
  (List_len)
  (List_match)
  (lisp_match_replace)
  (List_search)
  (List_search_replace)
  (lisp_len)
  (lisp_keys)
  (lisp_values)
  (lisp_reverse)
  (lisp_contains)
  (lisp_array)
  (lisp_map_p)
  (lisp_map_items)
  (lisp_filter_items)
  (lisp_fold_items)
  (lisp_add)
  (Var_binary)
  (lisp_compare)
  (lisp_plus rest)
  (lisp_minus rest)
  (lisp_times rest)
  (lisp_divide rest)
  (lisp_eq_chain rest)
  (lisp_lt_chain rest)
  (lisp_le_chain rest)
  (lisp_gt_chain rest)
  (lisp_ge_chain rest)
  (lisp_str)
  (lisp_repr)
  (String_len)
  (String_format)
  (lisp_string_append)
  (lisp_substring)
  (lisp_string_downcase)
  (lisp_read_file)
  (lisp_write_file)
  (List_sort)

  // The standard algorithms `etc/init.xlisp` binds.
  (lisp_last)
  (lisp_begin rest)
  (lisp_member)
  (lisp_assoc)
  (lisp_append rest)
  (lisp_not)
  (lisp_null)
  (lisp_sub)
  (lisp_mul)
  (lisp_div)
  (lisp_mod)
  (lisp_caar)
  (lisp_cadr)
  (lisp_cdar)
  (lisp_cddr)
  (lisp_caaar)
  (lisp_caadr)
  (lisp_cadar)
  (lisp_caddr)
  (lisp_cdaar)
  (lisp_cdadr)
  (lisp_cddar)
  (lisp_cdddr)
  (lisp_match)
  (lisp_bound)
  (lisp_search_replace)
  (lisp_binder)
  (lisp_binders)
  (lisp_binder_lets)
  (lisp_string_append_all rest)

  /* The core value types: their operations are the library's own, so a
     Lisp session and a compiled program build the same List, String, Map,
     and Array. `etc/init.xlisp` names them. */
  (String_truth)
  (Var_list)
  (Var_array)
  (Var_map)
  (Var_string)
  (Var_symbol)
  (Var_int)
  (Var_hash)
  (Var_is_integer)
  (Var_is_wide)
  (List_truth)
  (List_listchar)
  (List_listshort)
  (List_listint)
  (List_listfloat)
  (List_listdbl)
  (List_liststring)
  (List_listsymbol)
  (List_cdddr)
  (List_cddddr)
  (Var_listchar)
  (Var_listshort)
  (Var_listint)
  (Var_listfloat)
  (Var_listdbl)
  (Var_liststring)
  (Var_listsymbol)
  (Var_cdddr)
  (Var_cddddr)
  (Var_json)
  (Var_pretty_json)
  (String_sha256)
  (_string_new_len)
  (_symbol_new_len)
  (_symbol_parse)
  (List_getindex)
  (List_last)
  (List_contains)
  (List_get)
  (List_assoc)
  (List_array)
  (Array_new)
  (Array_push)
  (Array_take_last)
  (Array_shift)
  (Array_insert)
  (Array_remove)
  (Array_list)
  (Map_new)
  (Map_get)
  (Map_del)
  (lisp_string_lstrip)
  (lisp_string_rstrip)
  (String_getindex)
  (String_add)
  (lisp_string_strip)
  (Var_is)
  (Symbol_str)
), %(
  // Adapters that replace generated direct targets come last to win.
  (_time_now (as Time_now))
  (_time_from_unix (as Time_from_unix))
  (_time_plus (as Time_plus))
  (_time_parse (as Time_parse))
  (_time_since (as Time_since))
  (_time_utc (as Time_utc))
  (_time_local (as Time_local))
  (_time_monotonic (as Time_monotonic))
  (_duration_seconds (as Duration_seconds))
  (_url_parse (as Url_parse))
  (_list_job (as List_job))
  (_job_start (as Job_start))
  (_buffer_write_len (as Buffer_write_len))
)));

static Map native_targets = $lisp.native.target.map();

// Session callbacks take precedence over this table.
Map lisp_native_targets(void) => native_targets;

// adapters

/* Native const-char pointers use represented String storage here. */
static String _string_new_len(String text, int length) =>
  String.new_len(text, length);

static Symbol _symbol_parse(String text) => Symbol.parse(text);

static Symbol _symbol_new_len(String text, int length) =>
  Symbol.new_len(text, length);

/* A Job started in a Lisp session, with its finalizer and capture files,
   belongs to the session that started it. */
static Job _list_job(List command) {
  Job job;
  auto (Lisp.active().storage()) { job = command; }
  return job;
}

static Job _job_start(Job job) {
  auto (Lisp.active().storage()) { job.start(); }
  return job;
}

/* Meta text is a NUL-terminated String, so a count past its end would read
   beyond it. */
static Buffer _buffer_write_len(Buffer buf, const char *text, size_t length) {
  if (text && strnlen(text, length) < length)
    raise %(bad-arg (operation "Buffer.write_len"));
  return buf.write_len(text, length);
}

/* Box value records with their declared runtime tags at the Lisp boundary. */
static Var _time_now(void) => Time.now();
static Var _time_from_unix(double seconds) => Time.from_unix(seconds);
static Var _time_plus(Time t, Duration d) => Time.plus(t, d);
static Var _time_parse(String text) => Time.parse(text);
static Var _time_since(Time t, Time earlier) => Time.since(t, earlier);
static Var _time_utc(Time instant) => Time.utc(instant);
static Var _time_local(Time instant) => Time.local(instant);
static Var _time_monotonic(void) => Time.monotonic();
static Var _duration_seconds(double seconds) => Duration.seconds(seconds);
static Var _url_parse(String text) => Url.parse(text);
