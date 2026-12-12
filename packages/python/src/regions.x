/*  regions.x -- the storage a call from Python owns and a handle keeps

    A call from Python is a region: its Scope and its pool end with the
    call. A handle the call returns claims that region as its home, and a
    later call that receives the handle runs in the home, so what the call
    stores in the object lives as long as the object.
*/

module PyObject *error_class, *symbol_class, *record_class;
module PyObject *callable_type, *handle_type, *storage_type;
// The signature of a Func that receives every argument as one List.
module List callback_signature;
// The Scope of what a loaded module's bindings keep for the process.
module Scope kept;
// Set when the interpreter has ended and no Python object may be touched.
module int closed;

/* A pool of canonical values, shared by the thread that fills it and the
   homes whose handles may reference it. */
module typedef struct Shelf { Pool pool; long refs; } *Shelf;

module typedef struct Hold { Shelf shelf; struct Hold *next; } *Hold;

/* The storage one or more handles keep alive. Homes that met in one call
   are joined: the child names its parent, and the root owns the storage. */
module typedef struct Home {
  struct Home *parent;
  // The region of the call that made the first handle, and the Scope that
  // later calls in the home allocate in. The second is not an arena, so a
  // block in it can be given up before the home ends.
  Scope scope, work;
  Hold holds;
  long refs;
  // The thread running a call in this home.
  struct Caller *user;
} *Home;

/* One call from Python. A call that received no handle owns `scope`. It
   holds a reference to `guest`, the home of a handle it met inside another
   value, because Python may drop that handle before the call ends. */
module typedef struct Frame {
  struct Frame *outer;
  Home home, guest;
  Scope scope, base;
  Pool previous, pool;
  int entered, claimed;
} Frame;

/* What one thread carries between its calls. */
module typedef struct Caller {
  struct Caller *next;
  Shelf shelf;
  // Boxes of wide numbers that calls in homes have finished with.
  Scope spent;
  Frame *frame;
  unsigned calls;
  size_t interned;
  // A Python exception carried through x2c frames.
  PyObject *pending;
  // While the arguments of a Python function convert, where the list of
  // the handles it is lent goes.
  PyObject **lent;
  int foreign;
} *Caller;

module pthread_key_t caller_key;
static pthread_mutex_t orphan_mutex =
  (pthread_mutex_t) PTHREAD_MUTEX_INITIALIZER;
static Caller orphans;

// threads

/* Called once, on the thread that initialized the runtime. */
module void _regions_initialize(void) {
  pthread_key_create(&caller_key, _caller_exit);
  _caller_new(0);
}

/* The calling thread's state. A thread that x2c did not start joins the
   runtime on its first call. */
module Caller _caller(void) {
  Caller t = pthread_getspecific(caller_key);
  return t ? t : _caller_new(1);
}

static Caller _caller_new(int foreign) {
  if (foreign) {
    Pool.thread_start();
    (void) Scope.top();
    Pool.thread_initialize();
    Error.initialize_raw();
  }
  Caller t = calloc(1, sizeof(struct Caller));
  t.foreign = foreign;
  t.shelf = _shelf_new();
  pthread_setspecific(caller_key, t);
  return t;
}

/* A thread exits without the interpreter lock, so its shelf waits for the
   next call to release it. */
static void _caller_exit(void *state) {
  Caller t = state;
  if (t.foreign) {
    Error.shutdown_raw();
    x2c_thread_state_release();
  }
  pthread_mutex_lock(&orphan_mutex);
  t.next = __atomic_load_n(&orphans, __ATOMIC_RELAXED);
  __atomic_store_n(&orphans, t, __ATOMIC_RELAXED);
  pthread_mutex_unlock(&orphan_mutex);
}

static void _orphans_release(void) {
  if (!__atomic_load_n(&orphans, __ATOMIC_RELAXED)) return;
  pthread_mutex_lock(&orphan_mutex);
  Caller t = __atomic_load_n(&orphans, __ATOMIC_RELAXED);
  __atomic_store_n(&orphans, NULL, __ATOMIC_RELAXED);
  pthread_mutex_unlock(&orphan_mutex);
  while (t) {
    Caller next = t.next;
    if (t.spent) Scope.destroy(t.spent);
    _shelf_release(t.shelf);
    free(t);
    t = next;
  }
}

// shelves

static Shelf _shelf_new(void) {
  Shelf shelf = calloc(1, sizeof(struct Shelf));
  shelf.pool = Pool.root().retain_named("python");
  shelf.refs = 1;
  return shelf;
}

static void _shelf_release(Shelf shelf) {
  if (--shelf.refs) return;
  shelf.pool.release();
  free(shelf);
}

/* A thread starts a new shelf when a home claimed this one, so the home
   stops collecting the thread's later values, or when it has grown. */
static void _shelf_turn(Caller t) {
  if (t.shelf.refs == 1) {
    PoolStats stats = Pool.stats(t.shelf.pool);
    if (stats.interned < 4096 && stats.backing_bytes < (1 << 20)) return;
  }
  _shelf_release(t.shelf);
  t.shelf = _shelf_new();
}

// homes

module Home _home_root(Home home) {
  while (home.parent) home = home.parent;
  return home;
}

/* Drops one reference. The last reference to a root ends its storage; the
   last reference to a joined home passes to its parent. */
module void _home_release(Home home) {
  while (home && !--home.refs) {
    Home parent = home.parent;
    if (home.work) Scope.destroy(home.work);
    if (home.scope) Scope.destroy(home.scope);
    while (home.holds) {
      Hold hold = home.holds;
      home.holds = hold.next;
      _shelf_release(hold.shelf);
      free(hold);
    }
    free(home);
    home = parent;
  }
}

/* Joins the homes of `a` and `b` so one lifetime covers both, and returns
   the root. A call may store a value of either object in the other. */
module Home _home_join(Home a, Home b) {
  a = _home_root(a);
  b = _home_root(b);
  if (a == b) return a;
  if (b.user)
    raise %(bad-state (operation "python-call")
                      (reason "a handle is in use by another call"));
  b.scope.transfer(a.scope);
  if (b.work) b.work.transfer(a.scope);
  b.scope = b.work = NULL;
  Hold last = b.holds;
  while (last.next) last = last.next;
  last.next = a.holds;
  a.holds = b.holds;
  b.holds = NULL;
  b.parent = a;
  a.refs++;
  return a;
}

// calls

/* Starts a call in `home`, or in a region of its own when `home` is NULL.
   A home this thread already runs in, reached again through a Python
   function, keeps the Scope and pool x2c has active. */
module void _enter(Caller t, Frame *f, Home home) {
  _orphans_release();
  *f = (Frame) { .outer = t.frame };
  if (home) {
    home = _home_root(home);
    if (home.user && home.user != t)
      raise %(bad-state (operation "python-call")
                        (reason "a handle is in use on another thread"));
    f->home = home;
  }
  t.frame = f;
  if (home && home.user) return;
  if (home) {
    home.user = t;
    f->pool = home.holds.shelf.pool;
    if (!home.work) home.work = Scope.new_named("python-home");
    Scope.push(&home.work);
  }
  else {
    f->pool = t.shelf.pool;
    f->scope = Scope.new_arena();
    Scope.push(&f->scope);
  }
  f->base = *Scope.top();
  f->previous = x2c_pool_exchange(f->pool);
  f->entered = 1;
}

/* Ends a call. Regions and pools that an Error left open inside the call
   are closed first, so the call's own storage is the active one. */
module void _leave(Caller t, Frame *f) {
  t.frame = f->outer;
  if (f->entered) {
    while (*Scope.top() != f->base) Scope.close();
    while (Pool.current() != f->pool) Pool.close();
    Scope.pop();
    x2c_pool_exchange(f->previous);
    if (f->home) f->home.user = NULL;
    if (f->claimed) _home_release(f->home);
    else if (!f->home) Scope.destroy(f->scope);
  }
  _home_release(f->guest);
  f->guest = NULL;
  if (t.frame) return;
  int due = !(++t.calls & 63);
  if (due && t.spent) {
    Scope.destroy(t.spent);
    t.spent = NULL;
  }
  if (t.shelf.refs > 1 || t.interned > (1 << 18) || due) {
    _shelf_turn(t);
    t.interned = 0;
  }
}

/* The home of a handle the running call creates: the home the call runs
   in, or a new one that takes the call's region. A handle that arrived
   inside another argument joins it, because the new object may refer to
   that handle's storage. */
module Home _frame_home(Caller t) {
  Frame *f = t.frame;
  if (!f->home) {
    Home home = calloc(1, sizeof(struct Home));
    Hold hold = calloc(1, sizeof(struct Hold));
    hold.shelf = t.shelf;
    t.shelf.refs++;
    home.holds = hold;
    home.scope = f->scope;
    home.refs = 1;
    home.user = t;
    f->home = home;
    f->claimed = 1;
  }
  if (f->guest) {
    f->home = _home_join(f->home, f->guest);
    Home guest = f->guest;
    f->guest = NULL;
    _home_release(guest);
  }
  return _home_root(f->home);
}

/* Notes that the running call received a handle of `home` inside another
   value: an argument, or the result of a Python function. */
module void _frame_meets(Caller t, Home home) {
  Frame *f = t.frame;
  if (!f || !home) return;
  if (f->home) f->home = _home_join(f->home, home);
  else if (f->guest) _home_join(f->guest, home);
  else {
    f->guest = _home_root(home);
    f->guest.refs++;
  }
}
