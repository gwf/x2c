/*  struct-consumer.x -- call a generated method on caller-owned C storage. */

import "feed" with FeedStats;

int main(void) {
  feed_stats stats = { .items = 2, .bytes = 17 };
  FeedStats handle = &stats;
  return handle.size() == 17 ? 0 : 1;
}
