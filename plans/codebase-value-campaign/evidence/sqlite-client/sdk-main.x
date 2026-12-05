import "sqlitesdk" with Sqlite3, Sqlite3Stmt;
#include "sqlite3-raw.h"

int main(void) {
  auto Sqlite3 db = NULL;
  if (sqlite3_open(":memory:", &db) != SQLITE_OK) return 1;
  auto Sqlite3Stmt query = NULL;
  if (db.prepare_v2("SELECT 6 * 7", -1, &query, NULL) != SQLITE_OK) return 2;
  if (query.step() != SQLITE_ROW) return 3;
  printf("SQLite %s, answer %d\n", sqlite3_libversion(), query.column_int(0));
  return 0;
}
