/*  consumer.x -- import a package that x2c bind generated and use it. */

import "feed" with FeedParser, FeedItem;

#include "feed-raw.h"
#include <string.h>

int main(void) {
  if (feed__FEED_VERSION != 3 || feed__FEED_DEFAULT != ((1ULL << 37) | 3) ||
      feed__FEED_CAST != 3 || feed__FEED_OFFSET != 7 || feed__FEED_SCALE != -1.25 ||
      strcmp(feed__FEED_TITLE, "feed library")) return 1;
  String text = "alpha\nbeta\ngamma\n";
  FeedParser parser = auto feed_open(text, text.len());
  printf("%d items\n", parser.count());
  feed_item *native = NULL;
  if (parser.names(1, 2, 3, 4, 5, 6, 7, &native) != 140) return 1;
  parser.item_new(1, &native);
  FeedItem item = auto native;
  printf("%s, %s\n", item.title(), feed_strerror(FEED_OK));
  return item.parser() == parser ? 0 : 1;
}
