"""Gemini を呼んで、指摘の JSON を受け取る。"""

from __future__ import annotations

import json
import logging
from typing import Any

from review_bot.models import AiReview, Finding, Flag, Severity
from review_bot.ports import AiUnavailableError
from review_bot.prompt import RESPONSE_SCHEMA

log = logging.getLogger(__name__)


class GeminiAi:
    """ports.Ai の Gemini 版。回数切れのときは次のモデルを試す。"""

    def __init__(self, api_key: str, models: tuple[str, ...]) -> None:
        self.api_key = api_key
        self.models = models
        self._client: Any = None

    def _get_client(self) -> Any:  # noqa: ANN401
        if self._client is None:
            from google import genai

            self._client = genai.Client(api_key=self.api_key) if self.api_key else genai.Client()
        return self._client

    def review(self, system: str, prompt: str) -> AiReview:
        """プロンプトを渡して指摘の一覧を受け取る。"""
        from google.genai import types

        last: Exception | None = None
        for model in self.models:
            try:
                res = self._get_client().models.generate_content(
                    model=model,
                    contents=prompt,
                    config=types.GenerateContentConfig(
                        system_instruction=system,
                        response_mime_type="application/json",
                        response_json_schema=RESPONSE_SCHEMA,
                        temperature=0.2,
                    ),
                )
                return parse_review(res.text or "")
            except AiUnavailableError:
                raise
            except Exception as e:
                log.warning("Gemini %s failed: %s", model, type(e).__name__)
                last = e
        raise AiUnavailableError(str(last) if last else "no model")


def parse_review(text: str) -> AiReview:
    """AI の返事を厳しく確かめて AiReview にする。形が崩れていたら AiUnavailableError。"""
    try:
        raw = json.loads(text)
    except ValueError as e:
        raise AiUnavailableError("not json") from e
    if not isinstance(raw, dict) or not isinstance(raw.get("findings"), list):
        raise AiUnavailableError("bad shape")
    findings = []
    for item in raw["findings"]:
        if not isinstance(item, dict):
            raise AiUnavailableError("bad finding")
        try:
            findings.append(
                Finding(
                    path=str(item["path"]),
                    line=int(item["line"]),
                    severity=Severity(item["severity"]),
                    title=str(item["title"])[:200],
                    body=str(item["body"])[:3000],
                    flags=tuple(Flag(f) for f in item.get("flags") or []),
                    suggestion=str(item.get("suggestion") or "")[:3000],
                )
            )
        except (KeyError, ValueError, TypeError) as e:
            raise AiUnavailableError("bad finding") from e
    return AiReview(
        summary=str(raw.get("summary") or "")[:2000],
        findings=tuple(findings),
        injection_suspected=bool(raw.get("injection_suspected")),
    )
