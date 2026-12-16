"""置き場所ごとに差し替える部品 (差し込み口) の決まり。

判定の本体はここに書いた形だけを使い、Cloud Run や SQLite のことは知らない。
"""

from __future__ import annotations

from typing import Protocol

from review_bot.models import AiReview, Job


class Queue(Protocol):
    """仕事を 1 本ずつ処理係に渡す列。"""

    def enqueue(self, job: Job) -> None:
        """仕事を積む。すぐに戻ること (GitHub の 10 秒の決まりのため)。"""
        ...


class Store(Protocol):
    """処理した通知の番号と、小さな値を覚えておく場所。"""

    def remember_delivery(self, delivery_id: str) -> bool:
        """通知の番号を記録する。初めての番号なら True、2 回目以降なら False。"""
        ...

    def get_value(self, key: str) -> str | None:
        """覚えておいた値を読む。"""
        ...

    def set_value(self, key: str, value: str) -> None:
        """値を覚えておく。"""
        ...


class Secrets(Protocol):
    """鍵の読み出し。本体は名前で頼むだけで、どこにしまってあるかは知らない。"""

    def get(self, name: str) -> str:
        """鍵を読む。なければ KeyError。"""
        ...


class Ai(Protocol):
    """指摘の一覧を返す AI。"""

    def review(self, system: str, prompt: str) -> AiReview:
        """プロンプトを渡して指摘の一覧を受け取る。失敗したら AiUnavailableError。"""
        ...


class AiUnavailableError(Exception):
    """AI が答えなかった (エラー・時間切れ・回数切れ・形の崩れ)。"""
