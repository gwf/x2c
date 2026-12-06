/*  test-channel.x -- ownership-neutral transport and stop commitment */

#include "test-support.x"
#include "test.x"
#include "test-macros.x"
#include "channel.x"
#include "typed-array.x"
#include "typed-map.x"
#include <sched.h>
#include <stdatomic.h>

class ChannelOwnedItem struct {
  String label;
  Array items;
} *;

static void ChannelOwnedItem.init(
  ChannelOwnedItem self, String label, Array items) {
  self.label = label;
  self.items = items;
}

static ChannelOwnedItem ChannelOwnedItem.export_context(
  ChannelOwnedItem self, Context source) {
  if (!self || !source.owns(self)) return self;
  self.label = source.export_nested(self.label);
  self.items = source.export_nested(self.items);
  source.move_allocation(self);
  return self;
}

static void channel_constructor_forms_and_boxing(void) {
  $test.scoped();
  Channel rendezvous = auto Channel.new();
  Channel bounded = auto Channel.new(2);
  Channel typed = auto Channel.new(<map>);
  Channel typed_buffer = auto Channel.new(<i32>, 2);
  Channel unbounded = auto Channel.new(<unbounded>);
  Var boxed = bounded;
  EXPECT_TRUE(boxed is <channel>);
  EXPECT_PTR_EQ(boxed.channel(), bounded);
  EXPECT_NOT_NULL(rendezvous.scope());
  EXPECT_NOT_NULL(typed.scope().parent());
  typed_buffer.send(17);
  EXPECT_INT_EQ(typed_buffer.receive().integer(), 17);
  unbounded.close();
  EXPECT_TRUE(unbounded.receive() is void);
}

static void channel_close_drains_and_preserves_null_data(void) {
  $test.scoped();
  Channel channel = auto Channel.new(3);
  channel.send(11);
  channel.send(NULL);
  channel.send(nil);
  channel.close();
  channel.close();
  EXPECT_INT_EQ(channel.receive().integer(), 11);
  EXPECT_TRUE(channel.receive().is_null());
  EXPECT_TRUE(channel.receive().is_nil());
  EXPECT_TRUE(channel.receive() is void);
  EXPECT_TRUE(channel.receive() is void);
  int rejected = 0;
  try channel.send(12);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
  EXPECT_TRUE(rejected);
}

static void channel_rejects_void_and_exact_tag_mismatch(void) {
  $test.scoped();
  Channel channel = auto Channel.new(<i32>, 1);
  int no_void = 0, no_wrong_type = 0;
  try channel.send(void);
  catch %(void-op *): no_void = 1;
  try channel.send((long) 3);
  catch %(bad-types *): no_wrong_type = 1;
  EXPECT_TRUE(no_void);
  EXPECT_TRUE(no_wrong_type);
  channel.send(3);
  EXPECT_INT_EQ(channel.receive().integer(), 3);
  Channel lists = auto Channel.new(<list>, 1);
  lists.send(nil);
  EXPECT_TRUE(lists.receive().is_nil());
  Channel handles = auto Channel.new(<channel>, 1);
  handles.send(Channel.var(NULL));
  EXPECT_NULL(handles.receive().channel());
}

static void channel_rejects_invalid_construction(void) {
  String raised = NULL;
  try Channel.new(-1);
  catch %(bad-arg (operation "Channel.new") (?key ?why)):
    raised = %"$raised$key $why; ";
  try Channel.new(<int>);
  catch %(bad-arg (operation "Channel.new") (?key ?why)):
    raised = %"$raised$key $why; ";
  try Channel.new(1.5);
  catch %(bad-arg (operation "Channel.new") (?key ?why)):
    raised = %"$raised$key $why; ";
  EXPECT_STR_EQ(
    raised,
    "reason negative or non-integer capacity; reason unknown element tag; "
    "reason negative or non-integer capacity; ");
}

static void channel_null_handle_contract(void) {
  Channel channel = NULL;
  String raised = NULL;
  $record_raise(raised, channel.scope());
  $record_raise(raised, channel.send(1));
  $record_raise(raised, channel.receive());
  $record_raise(raised, channel.close());
  $record_raise(raised, channel.free());
  EXPECT_STR_EQ(
    raised,
    "bad-arg Channel.scope; bad-arg Channel.send; bad-arg Channel.receive; ");
}

static void channel_unbounded_fifo(void) {
  $test.scoped();
  Channel channel = auto Channel.new(<i32>, <unbounded>);
  for (int i = 0; i < 128; ++i) channel.send(i);
  channel.close();
  for (int i = 0; i < 128; ++i)
    EXPECT_INT_EQ(channel.receive().integer(), i);
  EXPECT_TRUE(channel.receive() is void);
}

static void channel_rendezvous_iteration(void) {
  $test.scoped();
  Channel channel = auto Channel.new();
  int sum = 0, count = 0;
  Thread.run([
    %!(void) => {
      for (int i = 0; i < 32; ++i) channel.send(i);
      channel.close();
    },
    %!(void) using &sum, &count => {
      foreach (int value in channel) { sum += value; count++; }
    }
  ]);
  EXPECT_INT_EQ(sum, 496);
  EXPECT_INT_EQ(count, 32);
}

static void channel_many_senders_share_bounded_queue(void) {
  $test.scoped();
  Channel channel = auto Channel.new(2);
  Array jobs = [];
  int remaining = 4, total = 0;
  for (int worker = 0; worker < 4; ++worker)
    jobs.push(%!(void) => {
      for (int i = 0; i < 100; ++i) channel.send(1);
      return <sender>;
    });
  jobs.push(%!(void) using &total => {
    foreach (int value in channel) total += value;
    return <reader>;
  });
  Thread.run(jobs, %!(Var completed) using &remaining => {
    if (completed == <sender> && !--remaining) channel.close();
  });
  EXPECT_INT_EQ(total, 400);
}

static void _channel_many_producers_and_consumers(Var capacity) {
  Channel channel = auto Channel.new(capacity);
  Array jobs = auto [];
  atomic_int count = 0;
  int remaining = 4, total = 0;
  for (int worker = 0; worker < 4; ++worker) {
    jobs.push(%!(void) => {
      for (int i = 1; i <= 256; ++i) channel.send(i);
      return <sender>;
    });
    jobs.push(%!(void) using &count => {
      int sum = 0;
      foreach (int value in channel) {
        sum += value;
        atomic_fetch_add(&count, 1);
      }
      return sum;
    });
  }
  Thread.run(jobs, %!(Var completed) using &remaining, &total => {
    if (completed == <sender>) {
      if (!--remaining) channel.close();
    }
    else total += completed.integer();
  });
  EXPECT_INT_EQ(atomic_load(&count), 1024);
  EXPECT_INT_EQ(total, 4 * 256 * 257 / 2);
}

static void channel_buffer_transitions_wake_all_waiter_classes(void) {
  $test.scoped();
  _channel_many_producers_and_consumers(1);
  _channel_many_producers_and_consumers(8);
  _channel_many_producers_and_consumers(<unbounded>);
}

static atomic_int channel_probe_ready;

static Var _channel_sender(const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  atomic_store(&channel_probe_ready, 1);
  channel.send(71);
  return 1;
}

static Var _channel_receiver(const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  atomic_store(&channel_probe_ready, 1);
  return channel.receive();
}

static void _channel_expect_stopped(Thread thread) {
  int caught = 0;
  try thread.join();
  catch %(join-fail (errors ?errors)): {
    List error = errors.list().car();
    caught = error.assoc(<code>) == <bad-state> &&
             error.assoc(<detail>).list().assoc(<cancelled>) == 1;
  }
  thread.free();
  EXPECT_TRUE(caught);
}

static void channel_stopped_sender_does_not_enqueue(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  channel.send(12);
  atomic_store(&channel_probe_ready, 0);
  Thread sender = Thread.start_raw(_channel_sender, &channel, sizeof(channel));
  while (!atomic_load(&channel_probe_ready)) sched_yield();
  sender.stop();
  _channel_expect_stopped(sender);
  channel.close();
  EXPECT_INT_EQ(channel.receive().integer(), 12);
  EXPECT_TRUE(channel.receive() is void);
}

static void channel_stopped_receiver_does_not_consume(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  atomic_store(&channel_probe_ready, 0);
  Thread receiver = Thread.start_raw(
    _channel_receiver, &channel, sizeof(channel));
  while (!atomic_load(&channel_probe_ready)) sched_yield();
  receiver.stop();
  _channel_expect_stopped(receiver);
  channel.send(19);
  EXPECT_INT_EQ(channel.receive().integer(), 19);
}

static void channel_rendezvous_commit_survives_later_stop(void) {
  $test.scoped();
  Channel channel = auto Channel.new();
  for (int i = 0; i < 32; ++i) {
    Thread sender = Thread.start_raw(_channel_sender, &channel, sizeof(channel));
    EXPECT_INT_EQ(channel.receive().integer(), 71);
    sender.stop();
    EXPECT_INT_EQ(sender.join().integer(), 1);
    sender.free();
    Thread receiver = Thread.start_raw(
      _channel_receiver, &channel, sizeof(channel));
    channel.send(73);
    receiver.stop();
    EXPECT_INT_EQ(receiver.join().integer(), 73);
    receiver.free();
  }
}

static void channel_stopped_rendezvous_peer_is_not_matched(void) {
  $test.scoped();
  Channel channel = auto Channel.new();
  Thread stopped = Thread.start_raw(_channel_receiver, &channel, sizeof(channel));
  stopped.stop();
  Thread live = Thread.start_raw(_channel_receiver, &channel, sizeof(channel));
  channel.send(79);
  EXPECT_INT_EQ(live.join().integer(), 79);
  live.free();
  _channel_expect_stopped(stopped);
}

static void channel_close_rejects_unaccepted_rendezvous_send(void) {
  $test.scoped();
  Channel channel = auto Channel.new();
  Thread sender = Thread.start_raw(_channel_sender, &channel, sizeof(channel));
  channel.close();
  int rejected = 0;
  try sender.join();
  catch %(join-fail *): rejected = 1;
  sender.free();
  EXPECT_TRUE(rejected);
  EXPECT_TRUE(channel.receive() is void);
}

static void channel_close_rejects_blocked_bounded_send(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  channel.send(12);
  atomic_store(&channel_probe_ready, 0);
  Thread sender = Thread.start_raw(_channel_sender, &channel, sizeof(channel));
  while (!atomic_load(&channel_probe_ready)) sched_yield();
  channel.close();
  int rejected = 0;
  try sender.join();
  catch %(join-fail (errors ?errors)): {
    List error = errors.list().car();
    rejected = error.assoc(<code>) == <bad-state> &&
               error.assoc(<detail>).list().assoc(<closed>) == 1;
  }
  sender.free();
  EXPECT_TRUE(rejected);
  EXPECT_INT_EQ(channel.receive().integer(), 12);
  EXPECT_TRUE(channel.receive() is void);
}

static void channel_payload_ownership_is_unchanged(void) {
  $test.scoped();
  Channel channel = auto Channel.new(2);
  Map payload = {};
  payload[<value>] = 83;
  Scope parent = payload.scope().parent();
  channel.send(payload);
  channel.send(payload);
  Map first = channel.receive(), second = channel.receive();
  EXPECT_PTR_EQ(first, payload);
  EXPECT_PTR_EQ(second, payload);
  EXPECT_PTR_EQ(payload.scope().parent(), parent);
  payload[<value>] = 89;
  EXPECT_INT_EQ(first[<value>].integer(), 89);
}

static atomic_int channel_payload_drops;

static void _channel_drop_payload(void *bytes) {
  (void) bytes;
  atomic_fetch_add(&channel_payload_drops, 1);
}

static void _channel_queue_owned_result(Channel channel) {
  Map part = {};
  Scope storage = part;
  Scope.malloc_finalized_in(&storage, sizeof(int), _channel_drop_payload);
  channel.send_owned(part);
}

static void channel_cleanup_reclaims_only_owned_storage(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel explicit = Channel.new(1);
  _channel_queue_owned_result(explicit);
  explicit.free();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);

  Scope owner = Scope.child();
  Scope.push(&owner);
  Channel inherited = Channel.new(1);
  Scope.pop();
  _channel_queue_owned_result(inherited);
  owner.destroy();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 2);

  Map borrowed = {};
  borrowed[<value>] = 97;
  Channel references = Channel.new(1);
  references.send(borrowed);
  references.free();
  EXPECT_INT_EQ(borrowed[<value>].integer(), 97);
}

static void channel_close_wakes_exhausted_receivers(void) {
  $test.scoped();
  for (int capacity = 0; capacity < 2; ++capacity) {
    Channel channel = auto Channel.new(capacity);
    atomic_store(&channel_probe_ready, 0);
    Thread receiver = Thread.start_raw(
      _channel_receiver, &channel, sizeof(channel));
    while (!atomic_load(&channel_probe_ready)) sched_yield();
    channel.close();
    EXPECT_TRUE(receiver.join() is void);
    receiver.free();
  }
}

static Map _channel_owned_result(void) {
  Map part = {};
  part[<value>] = 107;
  Scope storage = part;
  Scope.malloc_finalized_in(&storage, sizeof(int), _channel_drop_payload);
  return part;
}

static void channel_owned_receive_joins_receiver_scope(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new(1);
  Scope source = Scope.child();
  Scope.push(&source);
  Map part = _channel_owned_result();
  Scope.pop();
  channel.send_owned(part);
  source.destroy();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 0);
  Map received = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(received), *Scope.top());
  EXPECT_INT_EQ(received[<value>].integer(), 107);
  received.cleanup();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
}

static void channel_owned_closed_send_restores_parent(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new(1);
  channel.close();
  Map part = _channel_owned_result();
  Scope original = Scope.owner(part);
  int rejected = 0;
  try channel.send_owned(part);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
  EXPECT_TRUE(rejected);
  EXPECT_PTR_EQ(Scope.owner(part), original);
  part.cleanup();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);

  Map detached = _channel_owned_result();
  Scope detached_storage = Scope.new();
  detached.move_to(&detached_storage);
  rejected = 0;
  try channel.send_owned(detached);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
  EXPECT_TRUE(rejected);
  EXPECT_PTR_EQ(Scope.owner(detached), detached_storage);
  EXPECT_NULL(detached_storage.parent());
  detached.cleanup();
  detached_storage.destroy();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 2);
}

static void channel_owned_type_failure_keeps_sender_ownership(void) {
  $test.scoped();
  Channel channel = auto Channel.new(<i32>, 1);
  Map part = {};
  Scope original = Scope.owner(part);
  int rejected = 0;
  try channel.send_owned(part);
  catch %(bad-types *): rejected = 1;
  EXPECT_TRUE(rejected);
  EXPECT_PTR_EQ(Scope.owner(part), original);
}

static Var _channel_owned_stopped_sender(const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  Map part = _channel_owned_result();
  Scope original = Scope.owner(part);
  atomic_store(&channel_probe_ready, 1);
  int restored = 0;
  try channel.send_owned(part);
  catch %(bad-state (operation "Thread.stop") (cancelled 1)):
    restored = Scope.owner(part) == original;
  return restored;
}

static void channel_owned_stopped_send_restores_parent(void) {
  $test.scoped();
  for (int capacity = 0; capacity < 2; ++capacity) {
    atomic_store(&channel_payload_drops, 0);
    Channel channel = auto Channel.new(capacity);
    if (capacity) channel.send(109);
    atomic_store(&channel_probe_ready, 0);
    Thread sender = Thread.start_raw(
      _channel_owned_stopped_sender, &channel, sizeof(channel));
    while (!atomic_load(&channel_probe_ready)) sched_yield();
    sender.stop();
    EXPECT_INT_EQ(sender.join().integer(), 1);
    sender.free();
    EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
    channel.close();
    if (capacity) EXPECT_INT_EQ(channel.receive().integer(), 109);
    EXPECT_TRUE(channel.receive() is void);
  }
}

static Var _channel_owned_sender(const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  channel.send_owned(_channel_owned_result());
  return 1;
}

static Var _channel_owned_failing_receiver(const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  Map received = channel.receive();
  if (received[<value>] != 107) raise %(bad-state);
  raise %(recv-fail);
  return void;
}

static void channel_owned_queue_survives_sender_exit(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = Channel.new(1);
  Thread sender = Thread.start_raw(
    _channel_owned_sender, &channel, sizeof(channel));
  EXPECT_INT_EQ(sender.join().integer(), 1);
  sender.free();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 0);
  channel.free();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
}

static void channel_owned_receive_failure_reclaims_payload(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = Channel.new(1);
  channel.send_owned(_channel_owned_result());
  Thread receiver = Thread.start_raw(
    _channel_owned_failing_receiver, &channel, sizeof(channel));
  int failed = 0;
  try receiver.join();
  catch %(join-fail (errors ?errors)):
    failed = errors.list().car().list().assoc(<code>) == <recv-fail>;
  receiver.free();
  EXPECT_TRUE(failed);
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
  channel.free();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
}

static Var _channel_owned_return(Var input) {
  Array args = input;
  Channel channel = args[0];
  Scope output = args[1];
  Map received = channel.receive();
  received.move_to(&output);
  return received;
}

static void channel_owned_rendezvous_commit_survives_stop(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new();
  for (int i = 0; i < 16; ++i) {
    Thread sender = Thread.start_raw(
      _channel_owned_sender, &channel, sizeof(channel));
    Map received = channel.receive();
    sender.stop();
    EXPECT_INT_EQ(sender.join().integer(), 1);
    sender.free();
    EXPECT_INT_EQ(received[<value>].integer(), 107);
    received.cleanup();
    EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 2 * i + 1);

    Scope output = Scope.child();
    Thread receiver = Thread.start(_channel_owned_return, [channel, output]);
    channel.send_owned(_channel_owned_result());
    receiver.stop();
    Map joined = receiver.join();
    receiver.free();
    EXPECT_INT_EQ(joined[<value>].integer(), 107);
    joined.cleanup();
    output.destroy();
    EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 2 * i + 2);
  }
}

static void channel_owned_plain_map_moves_and_grows(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  Scope source = Scope.child();
  Scope.push(&source);
  Map part = {};
  part[<first>] = 1;
  Scope.pop();
  channel.send_owned(part);
  source.destroy();
  Map received = channel.receive();
  EXPECT_INT_EQ(received[<first>].integer(), 1);
  for (int i = 0; i < 256; ++i) received[i] = i + 1;
  EXPECT_INT_EQ(received.len(), 257);
  EXPECT_INT_EQ(received[255].integer(), 256);
  received.cleanup();
}

static void channel_owned_plain_array_moves_and_grows(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  Scope source = Scope.child();
  Scope.push(&source);
  Array part = [3];
  Scope.pop();
  channel.send_owned(part);
  source.destroy();
  Array received = channel.receive();
  for (int i = 0; i < 256; ++i) received.push(i);
  EXPECT_INT_EQ(received.len(), 257);
  EXPECT_INT_EQ(received[0].integer(), 3);
  EXPECT_INT_EQ(received[256].integer(), 255);
  received.free();
}

static void channel_owned_nested_contents_move_with_record(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new(1);
  Scope source = Scope.child();
  Scope.push(&source);
  Map part = _channel_owned_result();
  Array child = [7];
  Scope contents = part;
  child.move_to(&contents);
  part[<child>] = child;
  Scope.pop();
  channel.send_owned(part);
  source.destroy();
  Map received = channel.receive();
  Array nested = received[<child>];
  for (int i = 0; i < 128; ++i) {
    received[i] = i;
    nested.push(i);
  }
  EXPECT_INT_EQ(received[127].integer(), 127);
  EXPECT_INT_EQ(nested.len(), 129);
  received.cleanup();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);
}

static void channel_owned_failure_restores_contents_parent(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new(1);
  channel.close();
  for (int detached = 0; detached < 2; ++detached) {
    Map part = _channel_owned_result();
    Scope original = Scope.owner(part), contents = part;
    Scope separate = detached ? NULL : Scope.child();
    contents.transfer(separate);
    int rejected = 0;
    try channel.send_owned(part);
    catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
    EXPECT_TRUE(rejected);
    EXPECT_PTR_EQ(Scope.owner(part), original);
    EXPECT_PTR_EQ(contents.parent(), separate);
    EXPECT_INT_EQ(part[<value>].integer(), 107);
    part.cleanup();
    EXPECT_INT_EQ(atomic_load(&channel_payload_drops), detached + 1);
    if (separate) separate.destroy();
  }
}

static void channel_owned_typed_array_and_detached_handoff(void) {
  $test.scoped();
  Channel channel = auto Channel.new(2);
  Scope source = Scope.child();
  Scope.push(&source);
  ArrayInt part = ArrayInt.new();
  part.push(11);
  Scope.pop();
  channel.send_owned(part);
  source.destroy();
  ArrayInt received = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(received), *Scope.top());
  for (int i = 0; i < 256; ++i) received.push(i);
  EXPECT_INT_EQ(received.len(), 257);
  EXPECT_INT_EQ(received[0], 11);
  EXPECT_INT_EQ(received[256], 255);
  received.free();

  /* Non-exporter allocations keep the explicit detached-scope contract. */
  atomic_store(&channel_payload_drops, 0);
  Scope transport = Scope.new();
  int *raw = Scope.malloc_finalized_in(
    &transport, sizeof(int), _channel_drop_payload);
  *raw = 41;
  channel.send_owned(raw);
  Var received_raw = channel.receive();
  int *out = received_raw.pointer();
  EXPECT_INT_EQ(*out, 41);
  EXPECT_PTR_EQ(Scope.owner(out), transport);
  EXPECT_PTR_EQ(transport.parent(), *Scope.top());
  transport.destroy();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);

  /* Closed send restores the explicit subtree's original parent. */
  Channel closed = auto Channel.new(1);
  closed.close();
  Scope parent = Scope.child();
  Scope group = Scope.new();
  group.transfer(parent);
  int *kept = Scope.malloc_in(&group, sizeof(int));
  *kept = 55;
  int rejected = 0;
  try closed.send_owned(kept);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
  EXPECT_TRUE(rejected);
  EXPECT_PTR_EQ(group.parent(), parent);
  EXPECT_INT_EQ(*kept, 55);
  parent.destroy();
}

static void channel_owned_block_bytes_and_buffer(void) {
  $test.scoped();
  atomic_store(&channel_payload_drops, 0);
  Channel channel = auto Channel.new(4);
  Scope source = Scope.child();
  Scope.push(&source);
  Block block = Block.new(sizeof(int));
  int first = 17;
  block.push(&first);
  Scope block_contents = block;
  Scope.malloc_finalized_in(
    &block_contents, sizeof(int), _channel_drop_payload);
  Bytes bytes = Bytes.new(sizeof(int));
  int second = 23;
  bytes = bytes.push(&second);
  Buffer buf = Buffer.new();
  buf.write("hello");
  buf.push();
  Scope.pop();

  channel.send_owned(block);
  channel.send_owned(bytes);
  channel.send_owned(buf);
  source.destroy();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 0);

  Block recv_block = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(recv_block), *Scope.top());
  for (int i = 0; i < 64; ++i) recv_block.push(&i);
  EXPECT_INT_EQ(recv_block.len(), 65);
  EXPECT_INT_EQ(((int *) recv_block.bytes)[0], 17);
  recv_block.free();
  EXPECT_INT_EQ(atomic_load(&channel_payload_drops), 1);

  Bytes recv_bytes = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(recv_bytes.block()), *Scope.top());
  for (int i = 0; i < 64; ++i) recv_bytes = recv_bytes.push(&i);
  EXPECT_INT_EQ(recv_bytes.len(), 65);
  EXPECT_INT_EQ(((int *) recv_bytes)[0], 23);
  EXPECT_INT_EQ(((int *) recv_bytes)[64], 63);
  recv_bytes.free();

  Buffer recv_buf = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(recv_buf), *Scope.top());
  recv_buf.write(" world");
  EXPECT_STR_EQ(recv_buf.str(), "hello world");
  EXPECT_INT_EQ((int) recv_buf.tabstop(), 5);
  recv_buf.free();

  /* Abandoned queued Bytes and Buffer reclaim cleanly on Channel.free. */
  Channel abandoned = Channel.new(2);
  Bytes dropped_bytes = Bytes.new(sizeof(int));
  dropped_bytes = dropped_bytes.push(&second);
  Buffer dropped_buf = Buffer.new();
  dropped_buf.write("queued");
  abandoned.send_owned(dropped_bytes);
  abandoned.send_owned(dropped_buf);
  abandoned.free();

  int null_rejected = 0;
  try channel.send_owned(Bytes.var(NULL));
  catch %(bad-arg (operation "Channel.send_owned")): null_rejected = 1;
  EXPECT_TRUE(null_rejected);
}

static void channel_owned_buffer_rollback_restores_parents(void) {
  $test.scoped();
  Channel closed = auto Channel.new(1);
  closed.close();
  size_t scopes_before = Scope.stats().live_scopes;
  for (int detached = 0; detached < 2; ++detached) {
    Buffer buf = Buffer.new();
    buf.write("keep");
    buf.push();
    Scope original = Scope.owner(buf);
    Scope content_scope = buf.content;
    Scope indents_scope = buf.indents;
    Scope content_parent = detached ? NULL : Scope.child();
    Scope indents_parent = detached ? NULL : Scope.child();
    content_scope.transfer(content_parent);
    indents_scope.transfer(indents_parent);
    int rejected = 0;
    try closed.send_owned(buf);
    catch %(bad-state (operation "Channel.send") (closed 1)): rejected = 1;
    EXPECT_TRUE(rejected);
    EXPECT_PTR_EQ(Scope.owner(buf), original);
    EXPECT_PTR_EQ(content_scope.parent(), content_parent);
    EXPECT_PTR_EQ(indents_scope.parent(), indents_parent);
    EXPECT_STR_EQ(buf.str(), "keep");
    buf.free();
    if (content_parent) content_parent.destroy();
    if (indents_parent) indents_parent.destroy();
  }
  EXPECT_INT_EQ(Scope.stats().live_scopes, scopes_before);
}

static void channel_owned_typed_containers_and_custom_class(void) {
  $test.scoped();
  Channel channel = auto Channel.new(8);

  /* Shared-pool O(1) handoff across typed arrays and maps. */
  Scope source = Scope.child();
  Scope.push(&source);
  ArrayString strings = ArrayString.new();
  strings.push("alpha");
  strings.push("beta");
  MapIntInt ints = MapIntInt.new();
  ints[3] = 30;
  MapStringString map_ss = MapStringString.new();
  map_ss["k1"] = "v1";
  MapStringInt map_si = MapStringInt.new();
  map_si["hits"] = 7;
  Scope.pop();

  channel.send_owned(strings);
  channel.send_owned(ints);
  channel.send_owned(map_ss);
  channel.send_owned(map_si);
  source.destroy();

  ArrayString recv_strings = channel.receive();
  MapIntInt recv_ints = channel.receive();
  MapStringString recv_ss = channel.receive();
  MapStringInt recv_si = channel.receive();
  EXPECT_PTR_EQ(Scope.owner(recv_strings), *Scope.top());
  EXPECT_PTR_EQ(Scope.owner(recv_ints), *Scope.top());
  EXPECT_PTR_EQ(Scope.owner(recv_ss), *Scope.top());
  EXPECT_PTR_EQ(Scope.owner(recv_si), *Scope.top());
  EXPECT_STR_EQ(recv_strings[0], "alpha");
  EXPECT_STR_EQ(recv_strings[1], "beta");
  EXPECT_INT_EQ(recv_ints[3], 30);
  EXPECT_STR_EQ(recv_ss["k1"], "v1");
  EXPECT_INT_EQ(recv_si["hits"], 7);
  recv_strings.push("gamma");
  recv_ints[4] = 40;
  recv_ss["k2"] = "v2";
  recv_si["hits"] += 1;
  EXPECT_STR_EQ(recv_strings[2], "gamma");
  EXPECT_INT_EQ(recv_ints[4], 40);
  EXPECT_STR_EQ(recv_ss["k2"], "v2");
  EXPECT_INT_EQ(recv_si["hits"], 8);
  recv_strings.free();
  recv_ints.cleanup();
  recv_ss.cleanup();
  recv_si.cleanup();

  /* Isolated Context recanonicalizes private strings into the root pool. */
  Context isolated = Context.open_isolated_named("channel iso");
  ArrayString iso_as = ArrayString.new();
  iso_as.push(String.new("iso-array-str"));
  MapStringString iso_ss = MapStringString.new();
  iso_ss[String.new("iso-ss-k")] = String.new("iso-ss-v");
  MapStringInt iso_si = MapStringInt.new();
  iso_si[String.new("iso-si-k")] = 99;
  Array nested = [String.new("iso-item-elem")];
  ChannelOwnedItem item = ChannelOwnedItem.new(
    String.new("iso-item-label"), nested);
  channel.send_owned(iso_as);
  channel.send_owned(iso_ss);
  channel.send_owned(iso_si);
  channel.send_owned(item);
  isolated.close();

  ArrayString got_as = channel.receive();
  MapStringString got_ss = channel.receive();
  MapStringInt got_si = channel.receive();
  ChannelOwnedItem got_item = channel.receive();
  EXPECT_TRUE(Pool.is_permanent(got_as[0]));
  EXPECT_STR_EQ(got_as[0], "iso-array-str");
  EXPECT_TRUE(Pool.is_permanent(got_ss["iso-ss-k"]));
  EXPECT_STR_EQ(got_ss["iso-ss-k"], "iso-ss-v");
  EXPECT_INT_EQ(got_si["iso-si-k"], 99);
  EXPECT_TRUE(Pool.is_permanent(got_item.label));
  EXPECT_STR_EQ(got_item.label, "iso-item-label");
  EXPECT_PTR_EQ(Scope.owner(got_item), *Scope.top());
  EXPECT_PTR_EQ(Scope.owner(got_item.items), *Scope.top());
  EXPECT_STR_EQ(got_item.items[0].string(), "iso-item-elem");
  got_item.items.push(2);
  EXPECT_INT_EQ(got_item.items.len(), 2);
  got_as.free();
  got_ss.cleanup();
  got_si.cleanup();
}

static Var _channel_owned_stopped_typed_sender(
  const void *bytes, size_t size) {
  (void) size;
  Channel channel = *(Channel const *) bytes;
  ArrayInt part = ArrayInt.new();
  part.push(77);
  Scope original = Scope.owner(part);
  atomic_store(&channel_probe_ready, 1);
  int restored = 0;
  try channel.send_owned(part);
  catch %(bad-state (operation "Thread.stop") (cancelled 1)):
    restored = Scope.owner(part) == original && part[0] == 77;
  return restored;
}

static void channel_owned_exporter_rollback(void) {
  $test.scoped();
  Channel closed = auto Channel.new(1);
  closed.close();
  Channel typed = auto Channel.new(<i32>, 1);

  /* Closed and type-mismatch rollback restore owner without leaking scopes. */
  size_t scopes_before = Scope.stats().live_scopes;
  ArrayInt ints = ArrayInt.new();
  ints.push(13);
  Scope original_ints = Scope.owner(ints);
  int rejected = 0;
  try closed.send_owned(ints);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected++;
  EXPECT_PTR_EQ(Scope.owner(ints), original_ints);
  EXPECT_INT_EQ(ints[0], 13);
  try typed.send_owned(ints);
  catch %(bad-types *): rejected++;
  EXPECT_PTR_EQ(Scope.owner(ints), original_ints);
  ints.free();

  MapStringInt msi = MapStringInt.new();
  msi["keep"] = 5;
  Scope original_msi = Scope.owner(msi);
  try closed.send_owned(msi);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected++;
  EXPECT_PTR_EQ(Scope.owner(msi), original_msi);
  EXPECT_INT_EQ(msi["keep"], 5);
  msi.cleanup();

  ChannelOwnedItem item = ChannelOwnedItem.new("lbl", [9]);
  Scope original_item = Scope.owner(item);
  try closed.send_owned(item);
  catch %(bad-state (operation "Channel.send") (closed 1)): rejected++;
  EXPECT_PTR_EQ(Scope.owner(item), original_item);
  EXPECT_PTR_EQ(Scope.owner(item.items), original_item);
  EXPECT_INT_EQ(item.items[0].int(), 9);
  item.items.free();
  xfree(item);

  /* Failing custom exporter releases transport scope cleanly. */
  ContextProbe probe = xmalloc(sizeof(struct ContextProbe));
  probe.value = 1;
  probe.exports = 1;
  probe.fail_at = 1;
  try closed.send_owned(Var.new(<ctxprobe>, probe));
  catch %(thread-exp *): rejected++;
  xfree(probe);

  EXPECT_INT_EQ(rejected, 5);
  EXPECT_INT_EQ(Scope.stats().live_scopes, scopes_before);

  /* Stopped worker restores typed-array owner on bounded and rendezvous. */
  for (int capacity = 0; capacity < 2; ++capacity) {
    Channel ch = auto Channel.new(capacity);
    if (capacity) ch.send(109);
    atomic_store(&channel_probe_ready, 0);
    Thread sender = Thread.start_raw(
      _channel_owned_stopped_typed_sender, &ch, sizeof(ch));
    while (!atomic_load(&channel_probe_ready)) sched_yield();
    sender.stop();
    EXPECT_INT_EQ(sender.join().integer(), 1);
    sender.free();
    ch.close();
    if (capacity) EXPECT_INT_EQ(ch.receive().integer(), 109);
    EXPECT_TRUE(ch.receive() is void);
  }
}

static void channel_owned_auto_null_handoff_pattern(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  {
    auto Map p = {value: 321};
    channel.send_owned(p);
    p = NULL;
  }
  Map received = channel.receive();
  EXPECT_INT_EQ(received[<value>].int(), 321);
  received.cleanup();
}

static void channel_owned_receive_releases_transport_scope(void) {
  $test.scoped();
  Channel channel = auto Channel.new(1);
  size_t scopes = Scope.stats().live_scopes;
  for (int i = 0; i < 32; ++i) {
    Map map = _channel_owned_result();
    channel.send_owned(map);
    Map received_map = channel.receive();
    received_map.cleanup();

    Array array = [i];
    channel.send_owned(array);
    Array received_array = channel.receive();
    received_array.free();

    Block block = Block.new(sizeof(int));
    block.push(&i);
    channel.send_owned(block);
    Block received_block = channel.receive();
    received_block.free();

    Bytes bytes = Bytes.new(sizeof(int));
    bytes = bytes.push(&i);
    channel.send_owned(bytes);
    Bytes received_bytes = channel.receive();
    received_bytes.free();

    Buffer buf = Buffer.new();
    buf.write("x");
    channel.send_owned(buf);
    Buffer received_buf = channel.receive();
    received_buf.free();

    ArrayInt ints = ArrayInt.new();
    ints.push(i);
    channel.send_owned(ints);
    ArrayInt received_ints = channel.receive();
    received_ints.free();

    ArrayString strs = ArrayString.new();
    strs.push("s");
    channel.send_owned(strs);
    ArrayString received_strs = channel.receive();
    received_strs.free();

    MapIntInt mii = MapIntInt.new();
    mii[i] = i;
    channel.send_owned(mii);
    MapIntInt received_mii = channel.receive();
    received_mii.cleanup();

    MapStringString mss = MapStringString.new();
    mss["k"] = "v";
    channel.send_owned(mss);
    MapStringString received_mss = channel.receive();
    received_mss.cleanup();

    MapStringInt msi = MapStringInt.new();
    msi["k"] = i;
    channel.send_owned(msi);
    MapStringInt received_msi = channel.receive();
    received_msi.cleanup();

    ChannelOwnedItem item = ChannelOwnedItem.new("n", [i]);
    channel.send_owned(item);
    ChannelOwnedItem received_item = channel.receive();
    received_item.items.free();
    xfree(received_item);

    EXPECT_INT_EQ(Scope.stats().live_scopes, scopes);
  }
}

/* An unmanaged pthread has no Thread token or native-thread cleanup hook.
   Repeated blocking calls use the Channel monitor without thread cleanup state. */
static void *_channel_unmanaged_exchange(void *bytes) {
  Channel channel = bytes;
  Pool.thread_initialize();
  for (int i = 0; i < 64; ++i) {
    channel.send(i);
    channel.receive();
  }
  x2c_thread_state_release();
  return NULL;
}

static void channel_unmanaged_blocking_calls(void) {
  $test.scoped();
  Channel channel = auto Channel.new();
  pthread_t native;
  Pool.thread_start();
  EXPECT_INT_EQ(pthread_create(
    &native, NULL, _channel_unmanaged_exchange, channel), 0);
  for (int i = 0; i < 64; ++i) {
    EXPECT_INT_EQ(channel.receive().integer(), i);
    channel.send(i);
  }
  EXPECT_INT_EQ(pthread_join(native, NULL), 0);
}

static void channel_cancelled_waiters_pass_buffered_opportunities(void) {
  $test.scoped();
  for (int sending = 0; sending < 2; ++sending) {
    Channel channel = auto Channel.new(1);
    if (sending) channel.send(12);
    Thread stopped[8];
    for (int i = 0; i < 8; ++i)
      stopped[i] = Thread.start_raw(
        sending ? _channel_sender : _channel_receiver, &channel, sizeof(channel));
    for (int i = 0; i < 8; ++i) stopped[i].stop();
    Thread live = Thread.start_raw(
      sending ? _channel_sender : _channel_receiver, &channel, sizeof(channel));
    if (sending) {
      EXPECT_INT_EQ(channel.receive().integer(), 12);
      EXPECT_INT_EQ(channel.receive().integer(), 71);
      EXPECT_INT_EQ(live.join().integer(), 1);
    }
    else {
      channel.send(73);
      EXPECT_INT_EQ(live.join().integer(), 73);
    }
    live.free();
    for (int i = 0; i < 8; ++i) _channel_expect_stopped(stopped[i]);
  }
}

static void channel_registration_reuses_idle_and_preserves_stop(void) {
  $test.scoped();
  Channel first = auto Channel.new(1), second = auto Channel.new(1);
  int stopped = 0;
  Thread.run([
    %!(void) => {
      for (int i = 0; i < 128; ++i) {
        first.send(i);
        if (first.receive() != i) return 0;
        second.send(i);
        if (second.receive() != i) return 0;
      }
      Thread self = x2c_thread_wait_owner();
      self.stop();
      self.stop();
      int caught = 0;
      try first.send(999);
      catch %(bad-state (operation "Thread.stop") (cancelled 1)): caught++;
      try second.receive();
      catch %(bad-state (operation "Thread.stop") (cancelled 1)): caught++;
      return caught;
    }
  ], %!(Var result) using &stopped => { stopped = result.integer(); });
  EXPECT_INT_EQ(stopped, 2);
  first.send(7);
  EXPECT_INT_EQ(first.receive().integer(), 7);
}

static void channel_stop_broadcast_keeps_unrelated_receiver_live(void) {
  $test.scoped();
  for (int i = 0; i < 16; ++i) {
    Channel channel = auto Channel.new();
    Thread stopped = Thread.start_raw(_channel_receiver, &channel, sizeof(channel));
    Thread live = Thread.start_raw(_channel_receiver, &channel, sizeof(channel));
    stopped.stop();
    channel.send(83);
    EXPECT_INT_EQ(live.join().integer(), 83);
    live.free();
    _channel_expect_stopped(stopped);
  }
}

static void channel_try_states_and_rollback(void) {
  $test.scoped();
  Channel queue = auto Channel.new(1);
  Var output = 77;
  EXPECT_TRUE(queue.try_receive(output) == <empty>);
  EXPECT_INT_EQ(output.integer(), 77);
  EXPECT_TRUE(queue.try_send(1));
  EXPECT_FALSE(queue.try_send(9));
  auto Map payload = {item: 42};
  Scope previous = Scope.owner(payload);
  EXPECT_FALSE(queue.try_send_owned(payload));
  EXPECT_PTR_EQ(Scope.owner(payload), previous);
  EXPECT_INT_EQ(payload[<item>].integer(), 42);
  EXPECT_TRUE(queue.try_receive(output) == <data>);
  EXPECT_INT_EQ(output.integer(), 1);
  EXPECT_TRUE(queue.try_send_owned(payload));
  payload = NULL;
  queue.close();
  EXPECT_TRUE(queue.try_receive(output) == <data>);
  Map received = output;
  EXPECT_INT_EQ(received[<item>].integer(), 42);
  EXPECT_TRUE(queue.try_receive(output) == <closed>);
  EXPECT_TRUE(output is void);
}

static void channel_select_fairness_timeout_and_close(void) {
  $test.scoped();
  Channel a = auto Channel.new(1), b = auto Channel.new(1);
  int hits[2] = {0};
  ChannelCase send[] = {Channel.send_case(a, 3), Channel.send_case(b, 7)};
  for (int i = 0; i < 40; i++) {
    int winner = Channel.select(send, 2, 0);
    hits[winner]++;
    send[winner].channel.receive();
  }
  EXPECT_INT_EQ(hits[0], 20);
  EXPECT_INT_EQ(hits[1], 20);
  ChannelCase recv[] = {Channel.recv_case(a), Channel.recv_case(b)};
  EXPECT_INT_EQ(Channel.select(recv, 2, 3), -1);
  Map payload = {a: 1};
  ChannelCase duplicate[] = {Channel.send_owned_case(a, payload),
                             Channel.send_owned_case(b, payload)};
  int rejected = 0;
  try Channel.select(duplicate, 2, 0);
  catch %(bad-arg (operation "Channel.select")
                  (reason "duplicate owned payload")): rejected++;
  EXPECT_INT_EQ(rejected, 1);
  Var output = void;
  EXPECT_TRUE(a.try_receive(output) == <empty>);
  EXPECT_TRUE(b.try_receive(output) == <empty>);
  EXPECT_INT_EQ(payload[<a>].int(), 1);
  b.close();
  EXPECT_INT_EQ(Channel.select(recv, 2, -1), 1);
  EXPECT_TRUE(recv[1].closed);
  EXPECT_TRUE(recv[1].value is void);
  try Channel.select(&send[1], 1, 0);
  catch %(bad-state *): rejected++;
  EXPECT_INT_EQ(rejected, 2);
}

static Var _opposing_sender(Var value) {
  List pair = value;
  Channel a = pair[0], b = pair[1];
  ChannelCase arms[] = {Channel.send_case(b, 1), Channel.send_case(a, 2)};
  for (int i = 0; i < 1000; i++)
    if (Channel.select(arms, 2, 2000) < 0) return i;
  return 1000;
}

static void channel_select_opposing_thread_and_task(void) {
  $test.scoped();
  Channel a = auto Channel.new(), b = auto Channel.new();
  Thread peer = Thread.start(_opposing_sender, $(a, b));
  defer peer.free();
  int received = 0, timed_out = 0;
  Task.run([
    %!(void) using &received => {
      ChannelCase arms[] = {Channel.recv_case(a), Channel.recv_case(b)};
      for (int i = 0; i < 1000; i++) {
        int winner = Channel.select(arms, 2, 2000);
        if (winner < 0 || arms[winner].value != 2 - winner) break;
        received++;
      }
      return void;
    },
    %!(void) using &timed_out => {
      Channel idle = auto Channel.new();
      ChannelCase arm = Channel.recv_case(idle);
      timed_out = Channel.select(&arm, 1, 5) == -1;
      return void;
    }
  ]);
  EXPECT_TRUE(timed_out);
  EXPECT_INT_EQ(peer.join().integer(), 1000);
  EXPECT_INT_EQ(received, 1000);
}

/* Two distinct roots can share the same transport. Only the chosen
   alternative may detach it, even when the other queue comes first. */
static void channel_select_reserves_before_moving(void) {
  $test.scoped();
  Scope transport = Scope.child();
  int *a = Scope.malloc_in(&transport, sizeof(int));
  int *b = Scope.malloc_in(&transport, sizeof(int));
  Channel full = auto Channel.new(1), ready = auto Channel.new(1);
  full.send(9);
  ChannelCase cases[] = {Channel.send_owned_case(full, a),
                         Channel.send_owned_case(ready, b)};
  EXPECT_INT_EQ(Channel.select(cases, 2, 0), 1);
  EXPECT_NULL(transport.parent());
  EXPECT_PTR_EQ(ready.receive().pointer(), b);
  EXPECT_PTR_EQ(transport.parent(), *Scope.top());
  EXPECT_INT_EQ(full.receive().integer(), 9);
}

static void channel_owned_select_waits_for_receiver(void) {
  $test.scoped();
  Channel a = auto Channel.new(), b = auto Channel.new();
  int chosen = -1, observed = 0;
  Task.run([
    %!(void) using &chosen => {
      auto Map data = {value: 73};
      auto Map other = {value: 41};
      ChannelCase cases[] = {Channel.send_owned_case(a, other),
                             Channel.send_owned_case(b, data)};
      chosen = Channel.select(cases, 2, 1000);
      if (chosen == 1) data = NULL;
      return void;
    },
    %!(void) using &observed => {
      ChannelCase accept = Channel.recv_case(b);
      if (Channel.select(&accept, 1, 1000) >= 0) {
        Map response = accept.value;
        observed = response[<value>].int();
      }
      return void;
    }
  ]);
  EXPECT_INT_EQ(chosen, 1);
  EXPECT_INT_EQ(observed, 73);
}

static void _retry_reserved_receiver(int selecting) {
  Channel ch = auto Channel.new();
  int caught = 0, accepted = 0, received = 0;
  Task.run([
    %!(void) using &received => {
      Var message = void;
      if (selecting) {
        ChannelCase arm = Channel.recv_case(ch);
        if (Channel.select(&arm, 1, 1000) == 0) message = arm.value;
      }
      else message = ch.receive();
      received = message is void ? 0 : message.int();
      return void;
    },
    %!(void) using &caught, &accepted => {
      ContextProbe probe = Scope.malloc(sizeof(struct ContextProbe));
      *probe = (struct ContextProbe) { .value = 1, .exports = 1, .fail_at = 1 };
      Scope previous = Scope.owner(probe);
      try ch.try_send_owned(Var.new(<ctxprobe>, probe));
      catch %(thread-exp *): caught = Scope.owner(probe) == previous;
      accepted = ch.try_send(83);
      ch.close();
      return void;
    }
  ]);
  EXPECT_TRUE(caught);
  EXPECT_TRUE(accepted);
  EXPECT_INT_EQ(received, 83);
}

static void channel_reserved_export_failure_releases_receiver(void) {
  $test.scoped();
  _retry_reserved_receiver(0);
  _retry_reserved_receiver(1);
}

void channel_suite(void) {
  $test.run(channel_reserved_export_failure_releases_receiver);
  $test.run(channel_select_reserves_before_moving);
  $test.run(channel_owned_select_waits_for_receiver);
  $test.run(channel_try_states_and_rollback);
  $test.run(channel_select_fairness_timeout_and_close);
  $test.run(channel_select_opposing_thread_and_task);

  $test.run(channel_stop_broadcast_keeps_unrelated_receiver_live);
  $test.run(channel_registration_reuses_idle_and_preserves_stop);
  $test.run(channel_unmanaged_blocking_calls);
  $test.run(channel_cancelled_waiters_pass_buffered_opportunities);
  $test.run(channel_owned_receive_releases_transport_scope);
  $test.run(channel_owned_plain_map_moves_and_grows);
  $test.run(channel_owned_plain_array_moves_and_grows);
  $test.run(channel_owned_nested_contents_move_with_record);
  $test.run(channel_owned_failure_restores_contents_parent);
  $test.run(channel_owned_typed_array_and_detached_handoff);
  $test.run(channel_owned_block_bytes_and_buffer);
  $test.run(channel_owned_buffer_rollback_restores_parents);
  $test.run(channel_owned_typed_containers_and_custom_class);
  $test.run(channel_owned_exporter_rollback);
  $test.run(channel_owned_auto_null_handoff_pattern);
  $test.run(channel_owned_receive_joins_receiver_scope);
  $test.run(channel_owned_closed_send_restores_parent);
  $test.run(channel_owned_type_failure_keeps_sender_ownership);
  $test.run(channel_owned_stopped_send_restores_parent);
  $test.run(channel_owned_queue_survives_sender_exit);
  $test.run(channel_owned_receive_failure_reclaims_payload);
  $test.run(channel_owned_rendezvous_commit_survives_stop);
  $test.run(channel_cleanup_reclaims_only_owned_storage);
  $test.run(channel_close_wakes_exhausted_receivers);
  $test.run(channel_constructor_forms_and_boxing);
  $test.run(channel_close_drains_and_preserves_null_data);
  $test.run(channel_rejects_void_and_exact_tag_mismatch);
  $test.run(channel_rejects_invalid_construction);
  $test.run(channel_unbounded_fifo);
  $test.run(channel_rendezvous_iteration);
  $test.run(channel_many_senders_share_bounded_queue);
  $test.run(channel_buffer_transitions_wake_all_waiter_classes);
  $test.run(channel_stopped_sender_does_not_enqueue);
  $test.run(channel_stopped_receiver_does_not_consume);
  $test.run(channel_rendezvous_commit_survives_later_stop);
  $test.run(channel_stopped_rendezvous_peer_is_not_matched);
  $test.run(channel_close_rejects_unaccepted_rendezvous_send);
  $test.run(channel_close_rejects_blocked_bounded_send);
  $test.run(channel_payload_ownership_is_unchanged);
  $test.run(channel_null_handle_contract);
}
