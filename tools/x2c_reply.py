"""Read session identities and replies for incident capture and harness metrics.

`tools/harness-metrics.py` keeps the historical 100-word measure so results
remain comparable with the 2026-08-05 baseline. This measurement is not a
writing target.

Fenced and inline code are dropped before measuring. A snippet or a handoff
prompt Gary asked for is not a wall of text, and penalizing it by length
would only lead agents to paraphrase code in prose.
"""

from __future__ import annotations

import datetime as dt
from pathlib import Path
import re

# Historical reporting threshold. Do not present it to an agent as a target.
WORD_LIMIT = 100

FURNITURE = (
    ("a heading", re.compile(r"^\s{0,3}#{1,6}\s", re.M)),
    ("a bullet list", re.compile(r"^\s*[-*+]\s+\S", re.M)),
    ("a numbered list", re.compile(r"^\s*\d+[.)]\s+\S", re.M)),
    ("a table", re.compile(r"^\s*\|.*\|\s*$", re.M)),
    ("bold text", re.compile(r"\*\*\S")),
)


def prose(text: str) -> str:
    """Drop code Gary asked for; only the prose around it is the reply."""
    text = re.sub(r"```.*?```", " ", text, flags=re.S)
    return re.sub(r"`[^`]*`", " code ", text)


def measure(reply: str) -> tuple[int, list[str]]:
    """Prose word count and the names of any markdown furniture present."""
    body = prose(reply)
    return len(body.split()), [n for n, p in FURNITURE if p.search(body)]


def text_of(record: dict) -> str | None:
    """The assistant text in one transcript record, or None if it is not one.

    A record carrying a tool call is not a reply to Gary, so it reads as an
    empty string rather than None: it ends any reply that preceded it.
    """
    if record.get("type") != "assistant":
        return None
    content = (record.get("message") or {}).get("content")
    if not isinstance(content, list):
        return None
    if any(p.get("type") == "tool_use" for p in content if isinstance(p, dict)):
        return ""
    parts = [p.get("text", "") for p in content
             if isinstance(p, dict) and p.get("type") == "text"]
    return "\n".join(parts).strip()


def timestamp(value):
    try:
        result = dt.datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        if result.tzinfo is None:
            return None
        return result.astimezone(dt.timezone.utc)
    except ValueError:
        return None


def identity_of(record, path, agent):
    """Return the session recorded here, keeping nested workers separate."""
    if agent == "codex" and record.get("type") == "session_meta":
        payload = record.get("payload") or {}
        return payload.get("id") or payload.get("session_id")
    if agent == "claude" and record.get("sessionId"):
        worker = record.get("agentId")
        if not worker and "subagents" in Path(path).parts:
            worker = Path(path).stem
        session = str(record["sessionId"])
        return f"{session}:{worker}" if worker else session
    return None


def codex_records(records, coverage=None):
    """Yield (record, role, text) once per message, plus tools and metadata.

    The first session metadata describes the worker. Parent activity can be
    replayed with its original timestamps or with new outer timestamps.
    Paired event and response forms may arrive in either order.
    """
    born = session = pending = None
    replaying = False
    for record in records:
        payload = record.get("payload") or {}
        if not isinstance(payload, dict):
            continue
        kind = payload.get("type")
        stamp = timestamp(record.get("timestamp"))
        if record.get("type") == "session_meta" and session is None:
            session = identity_of(record, None, "codex") or ""
            born = timestamp(payload.get("timestamp")) or stamp
        if born and kind == "task_started":
            started = payload.get("started_at")
            if isinstance(started, (int, float)):
                replaying = started < int(born.timestamp())
        if kind == "thread_settings_applied" and payload.get("thread_id") == session:
            replaying = False
        if replaying or (born and stamp and stamp < born):
            if coverage is not None:
                coverage["replayed_records"] += 1
            continue

        if kind == "token_count":
            # Usage metadata can separate the event and response item.
            yield record, None, None
            continue
        role = text = None
        if kind == "message" and payload.get("role") in ("user", "assistant"):
            role = payload["role"]
            text = "\n".join(
                b.get("text", "") for b in payload.get("content") or []
                if isinstance(b, dict))
        elif kind in ("agent_message", "user_message"):
            role = "assistant" if kind == "agent_message" else "user"
            text = str(payload.get("message") or "")
        if pending:
            previous, speaker, said = pending
            previous_kind = previous["payload"]["type"]
            if (role == speaker and kind != previous_kind and
                    text.strip() == said.strip()):
                # Prefer a marked final when only one representation says so.
                if not is_final(payload):
                    record, text = previous, said
                pending = None
                yield record, role, text
                continue
            yield pending
            pending = None
        if role:
            pending = record, role, text
        else:
            yield record, None, None
    if pending:
        yield pending


def is_final(payload):
    return payload.get("phase") == "final_answer" or payload.get("channel") == "final"
