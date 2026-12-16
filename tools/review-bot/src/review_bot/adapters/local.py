"""自分のサーバーや Docker で動かすときの部品。外のサービスを使わない。"""

from __future__ import annotations

import logging
import os
import sqlite3
import threading
import time
from collections.abc import Callable
from pathlib import Path

from review_bot.models import Job

log = logging.getLogger(__name__)


class _Db:
    """スレッドをまたいで 1 つの SQLite ファイルを使う。"""

    def __init__(self, path: str) -> None:
        if path != ":memory:":
            Path(path).parent.mkdir(parents=True, exist_ok=True)
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.lock = threading.Lock()
        with self.lock, self.conn:
            self.conn.execute("PRAGMA journal_mode=WAL")
            self.conn.execute(
                "CREATE TABLE IF NOT EXISTS deliveries (id TEXT PRIMARY KEY, at REAL)"
            )
            self.conn.execute("CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT)")
            self.conn.execute(
                "CREATE TABLE IF NOT EXISTS jobs (id INTEGER PRIMARY KEY AUTOINCREMENT,"
                " body TEXT NOT NULL, tries INTEGER NOT NULL DEFAULT 0, not_before REAL NOT NULL)"
            )


class SqliteStore:
    """ports.Store の SQLite 版。"""

    def __init__(self, db: _Db) -> None:
        self.db = db

    def remember_delivery(self, delivery_id: str) -> bool:
        """初めての通知なら記録して True。"""
        with self.db.lock, self.db.conn:
            cur = self.db.conn.execute(
                "INSERT OR IGNORE INTO deliveries (id, at) VALUES (?, ?)",
                (delivery_id, time.time()),
            )
            return cur.rowcount == 1

    def get_value(self, key: str) -> str | None:
        """値を読む。"""
        with self.db.lock:
            row = self.db.conn.execute("SELECT v FROM kv WHERE k = ?", (key,)).fetchone()
        return row[0] if row else None

    def set_value(self, key: str, value: str) -> None:
        """値を書く。"""
        with self.db.lock, self.db.conn:
            self.db.conn.execute("INSERT OR REPLACE INTO kv (k, v) VALUES (?, ?)", (key, value))


class SqliteQueue:
    """ports.Queue の SQLite 版。プロセスの中の 1 本の処理係が順に取り出す。

    積んだ仕事はファイルに残るので、途中で止まっても次に起きたときに続きから動く。
    失敗した仕事は 1 分・5 分・30 分あけて、合わせて 4 回まで試す。
    """

    RETRY_DELAYS = (60.0, 300.0, 1800.0)

    def __init__(self, db: _Db) -> None:
        self.db = db
        self._wake = threading.Event()
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    def enqueue(self, job: Job) -> None:
        """仕事を積む。"""
        with self.db.lock, self.db.conn:
            self.db.conn.execute(
                "INSERT INTO jobs (body, not_before) VALUES (?, ?)", (job.to_json(), time.time())
            )
        self._wake.set()

    def take(self) -> tuple[int, Job, int] | None:
        """いま動かせる仕事を 1 つ取り出す。"""
        with self.db.lock:
            row = self.db.conn.execute(
                "SELECT id, body, tries FROM jobs WHERE not_before <= ? ORDER BY id LIMIT 1",
                (time.time(),),
            ).fetchone()
        if row is None:
            return None
        return row[0], Job.from_json(row[1]), row[2]

    def done(self, job_id: int) -> None:
        """終わった仕事を消す。"""
        with self.db.lock, self.db.conn:
            self.db.conn.execute("DELETE FROM jobs WHERE id = ?", (job_id,))

    def failed(self, job_id: int, tries: int) -> None:
        """失敗した仕事を、時間をあけてもう一度動かす。回数を超えたら捨てる。"""
        with self.db.lock, self.db.conn:
            if tries >= len(self.RETRY_DELAYS):
                self.db.conn.execute("DELETE FROM jobs WHERE id = ?", (job_id,))
                log.error("job %s dropped after %s tries", job_id, tries + 1)
                return
            self.db.conn.execute(
                "UPDATE jobs SET tries = ?, not_before = ? WHERE id = ?",
                (tries + 1, time.time() + self.RETRY_DELAYS[tries], job_id),
            )

    def run_once(self, handler: Callable[[Job], object]) -> bool:
        """仕事を 1 つ動かす。動かしたら True。"""
        item = self.take()
        if item is None:
            return False
        job_id, job, tries = item
        try:
            handler(job)
        except Exception:
            log.exception("job %s failed", job_id)
            self.failed(job_id, tries)
        else:
            self.done(job_id)
        return True

    def start(self, handler: Callable[[Job], object]) -> None:
        """処理係のスレッドを動かし始める。"""

        def loop() -> None:
            while not self._stop.is_set():
                if not self.run_once(handler):
                    self._wake.wait(timeout=5)
                    self._wake.clear()

        self._thread = threading.Thread(target=loop, name="review-worker", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        """処理係を止める。"""
        self._stop.set()
        self._wake.set()


class Ticker:
    """決まった間隔で処理を呼ぶ時計 (cron の代わり)。"""

    def __init__(self, interval: float, fn: Callable[[], object]) -> None:
        self.interval = interval
        self.fn = fn
        self._stop = threading.Event()

    def start(self) -> None:
        """動かし始める。"""

        def loop() -> None:
            while not self._stop.wait(self.interval):
                try:
                    self.fn()
                except Exception:
                    log.exception("scheduled job failed")

        threading.Thread(target=loop, name="review-ticker", daemon=True).start()

    def stop(self) -> None:
        """止める。"""
        self._stop.set()


class EnvSecrets:
    """ports.Secrets の環境変数版。`NAME` か、`NAME_FILE` に書いたファイルから読む。

    Docker secrets や Secret Manager のファイル差し込みは `NAME_FILE` で使える。
    """

    def __init__(self, env: dict[str, str] | None = None) -> None:
        self.env = os.environ if env is None else env

    def get(self, name: str) -> str:
        """鍵を読む。"""
        if self.env.get(name):
            return self.env[name]
        path = self.env.get(f"{name}_FILE")
        if path:
            return Path(path).read_text(encoding="utf-8").strip()
        raise KeyError(name)


def open_local(data_dir: str) -> tuple[SqliteStore, SqliteQueue]:
    """1 つの SQLite ファイルで記録と列を作る。"""
    path = ":memory:" if data_dir == ":memory:" else str(Path(data_dir) / "review-bot.sqlite3")
    db = _Db(path)
    return SqliteStore(db), SqliteQueue(db)
