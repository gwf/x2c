# Compiler cache

The experimental `cache` command is available in a checkout after
`make commands`. `x2c cache status` prints the resolved cache root and the
entry count and allocated bytes by family. It uses the same root as
`x2c env cache_dir`.

```sh
x2c cache status
x2c cache prune --older-than 30d
```

`prune` previews whole project and support meta cache entries whose latest
file or directory modification is older than the given number of days.
Use `--kind project` or `--kind support` to select one family, and `--list`
to print each selected path relative to the cache root. Other cache families
and unrecognized entry names are outside the prune scope.

Use `--apply` to repeat the scan and remove the entries it selects. Before
applying, let all processes that use this cache root exit. Active compilers
can need a helper or support object after releasing their build lock.
If removal fails after moving an entry out of use, its remaining files stay
under a `.prune-*` directory in `meta/`.
Allocated bytes come from file metadata and may differ from the disk space
reclaimed when files share storage.
