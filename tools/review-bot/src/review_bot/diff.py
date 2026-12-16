"""PR の差分 (patch) から、コメントを付けられる行を取り出す。"""

from __future__ import annotations

import re

from review_bot.models import ChangedFile

HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@")


def annotate(file: ChangedFile) -> ChangedFile:
    """patch を読んで、新しい側の行番号のうちコメントできる行と足された行を埋める。"""
    line = 0
    in_hunk = False
    for raw in file.patch.splitlines():
        m = HUNK_RE.match(raw)
        if m:
            line = int(m.group(1))
            in_hunk = True
            continue
        if not in_hunk or raw.startswith("\\"):
            continue
        if raw.startswith("+"):
            file.commentable_lines.add(line)
            file.added_lines[line] = raw[1:]
            line += 1
        elif raw.startswith("-"):
            continue
        else:
            file.commentable_lines.add(line)
            line += 1
    return file


def numbered_patch(file: ChangedFile) -> str:
    """AI に渡すため、足した行と前後の行に新しい側の行番号を付けた差分を作る。"""
    out: list[str] = []
    line = 0
    for raw in file.patch.splitlines():
        m = HUNK_RE.match(raw)
        if m:
            line = int(m.group(1))
            out.append(raw)
            continue
        if raw.startswith("-"):
            out.append(f"     {raw}")
        elif raw.startswith("\\"):
            continue
        else:
            out.append(f"{line:>4} {raw}")
            line += 1
    return "\n".join(out)
