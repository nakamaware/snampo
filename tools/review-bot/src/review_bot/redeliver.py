"""届かなかった通知を、GitHub に届け直してもらう。

GitHub は失敗した通知を自分では届け直さず、届け直せるのは 3 日以内の分だけ。
そのため 1 時間おきにこれを動かす。
"""

from __future__ import annotations

import logging
from datetime import UTC, datetime, timedelta
from typing import Any, Protocol

from review_bot.ports import Store

log = logging.getLogger(__name__)
WINDOW = timedelta(hours=6)
MAX_PAGES = 10


class Deliveries(Protocol):
    """通知の一覧と届け直し。"""

    def list(self, cursor: str | None = None) -> tuple[list[dict[str, Any]], str | None]:
        """新しい順に読む。"""
        ...

    def redeliver(self, delivery_id: int) -> None:
        """届け直す。"""
        ...


def redeliver_failed(api: Deliveries, store: Store, now: datetime | None = None) -> list[int]:
    """直近 6 時間に失敗したままの通知を 1 回ずつ届け直し、届け直した番号を返す。"""
    now = now or datetime.now(UTC)
    since = now - WINDOW
    by_guid: dict[str, list[dict[str, Any]]] = {}
    cursor: str | None = None
    for _ in range(MAX_PAGES):
        items, cursor = api.list(cursor)
        old = False
        for d in items:
            at = _parse_time(d.get("delivered_at"))
            if at is not None and at < since:
                old = True
                continue
            by_guid.setdefault(str(d.get("guid")), []).append(d)
        if old or not cursor:
            break

    done: list[int] = []
    for guid, attempts in by_guid.items():
        if any(200 <= int(a.get("status_code") or 0) < 300 for a in attempts):
            continue
        key = f"redelivered:{guid}"
        if store.get_value(key):
            continue
        latest = max(attempts, key=lambda a: int(a.get("id") or 0))
        try:
            api.redeliver(int(latest["id"]))
        except Exception as e:
            log.warning("redeliver %s failed: %s", latest.get("id"), type(e).__name__)
            continue
        store.set_value(key, now.isoformat())
        done.append(int(latest["id"]))
    return done


def _parse_time(text: object) -> datetime | None:
    if not isinstance(text, str):
        return None
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
