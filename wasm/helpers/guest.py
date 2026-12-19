def guest_loop(source):
    """Replace pipe I/O and process startup in a private x2c source copy."""
    source = source.replace("read(in, bytes, sizeof bytes)", "pull(bytes, sizeof bytes)")
    start = source.index("  fprintf(helper_out,")
    end = source.index("  return 1;", start)
    source = (source[:start] +
              "  reply_frame(helper_body.content.bytes, helper_body.len());\n" +
              source[end:])
    start = source.index("/* Ends the helper and every process")
    init = source.index("  helper_modules = {};", start)
    loop = source.index("  for (;;) _serve(_request", init)
    end = source.index("}", loop)
    return (source[:start] + """
extern size_t pull(void *dest, size_t capacity);
extern void reply_frame(const void *body, size_t length);

static void setup_helper(void) {
  x2c_initialize();
""" + source[init:loop] + """}

void run(void) {
  if (helper_input == NULL) setup_helper();
  _serve(_request(3, helper_input, helper_input_pos));
""" + source[end:])
