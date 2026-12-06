/* A file initializer can register a descriptor without declaring a class. */
static int registered =
  x2c_try_register_tagged_descriptor(<modcounts>, "ModuleCounts",
                                     (VarMethods){0});
long count_value(void) => registered;
