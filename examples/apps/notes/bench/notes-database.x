/*  notes-database.x -- database work shared by the Notes comparison servers */
#pragma once
#include "system-macros.x"
import "sqlite" with Database, Prepared;
#include "channel.x"
#include "json.x"

class Notes { Channel requests; Thread database; String path; } *;

typedef struct NotesRequest {
  Symbol operation;
  List arguments;
  Channel reply;
  Pool pool;
} NotesRequest;

typedef struct NotesReply {
  Var result;
  Symbol cause;
  List detail;
} NotesReply;

void Notes.init(Notes app) {
  app.requests = NULL; app.database = NULL; app.path = NULL;
}

/* The worker allocates SQLite's connection in its own scope and each
   result in a detached scope. The caller keeps the canonical Pool alive
   until the worker finishes the request and the caller consumes its reply. */
Var Notes.database_worker(Var value) {
  Notes app = value.pointer();
  auto Database db = NULL;
  foreach (Var message in app.requests) {
    NotesRequest *job = message.pointer();
    Channel reply = job.reply;
    Scope output = NULL;
    defer output.destroy();
    try {
      output = Scope.new();
      NotesReply *answer = make_reply(app, db, job, output);
      reply.send_owned(Var.new(<p48>, answer));
      output = NULL;
    }
    catch %(? *): reply.close();
  }
  return void;
}

static NotesReply *make_reply(Notes app, Database &db, NotesRequest *job,
  Scope output) {
  NotesReply *answer = Scope.calloc_in(&output, 1, sizeof(*answer));
  Pool previous = x2c_pool_exchange(job.pool);
  defer x2c_pool_exchange(previous);
  try {
    if (job.operation == <open>) {
      db = Database.open(app.path);
      db.execute($dedent(%"
        CREATE TABLE IF NOT EXISTS note (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          tags TEXT NOT NULL,
          created INTEGER NOT NULL,
          updated INTEGER NOT NULL
        )
      "));
    }
    else auto (&output) answer.result = execute(db, job.operation, job.arguments);
  }
  catch %(?cause *detail): {
    answer.cause = cause;
    answer.detail = Error.snapshot_in(detail, &output, job.pool);
  }
  return answer;
}

Var Notes.receive_reply(Channel reply) {
  Var message = reply.receive();
  if (message is void) raise %(invariant (operation "Notes reply closed"));
  NotesReply *answer = message.pointer();
  if (answer.cause) Error.raise(answer.cause, answer.detail);
  return answer.result;
}

Map Notes.note_json(List row) =>
  {"id": row[0].str(), "title": row[1], "body": row[2],
   "tags": Json.parse(row[3]), "created": row[4], "updated": row[5]};

static Var execute(Database db, Symbol operation, List arguments) {
  switch (operation) {
    case <list>: return rows(db,
      "SELECT id, title, body, tags, created, updated FROM note ORDER BY id");
    case <stats>: return rows(db, "SELECT title, body, tags FROM note");
    case <get>: {
      Prepared select = auto db.prepare(
        "SELECT id, title, body, tags, created, updated FROM note WHERE id = ?");
      return select.bind(@arguments).next();
    }
    case <create>: {
      Prepared insert = auto db.prepare(
        $dedent(%"
          INSERT INTO note (title, body, tags, created, updated)
          VALUES (?, ?, ?, ?, ?)
          RETURNING id
        "));
      List row = insert.bind(@arguments).next();
      insert.execute();
      return row;
    }
    case <update>: {
      Prepared update = auto db.prepare(
        $dedent(%"
          UPDATE note SET title = ?, body = ?, tags = ?, updated = ?
          WHERE id = ?
          RETURNING id, title, body, tags, created, updated
        "));
      List row = update.bind(@arguments).next();
      update.execute();
      return row;
    }
    case <delete>: {
      Prepared remove = auto db.prepare("DELETE FROM note WHERE id = ?");
      remove.bind(@arguments).execute();
      return (long) db.changes();
    }
    default: raise %(bad-arg (operation "database request"));
  }
}

static Array rows(Database db, String sql) {
  Prepared select = auto db.prepare(sql);
  Array result = [];
  foreach (List row in select) result.push(row);
  return result;
}
