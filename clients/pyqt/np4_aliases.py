"""Local-only contact nicknames keyed by full peer ID.

Stored next to the identity (<identity>.aliases.json). Peer IDs remain the
wire identity and are always used for sending; aliases are display-only.
"""

from __future__ import annotations

import json
import re
from pathlib import Path

ALIAS_LIMIT = 500
ALIAS_MAX_LENGTH = 32


def sanitize_alias(raw: str) -> str:
    collapsed = re.sub(r"\s+", " ", raw).strip()
    return collapsed[:ALIAS_MAX_LENGTH]


class ContactAliases:
    def __init__(self, path: str | Path) -> None:
        self.path = Path(path)

    def load(self) -> dict[str, str]:
        try:
            raw = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError, TypeError):
            return {}
        if not isinstance(raw, dict):
            return {}
        out: dict[str, str] = {}
        for peer_id, alias in raw.items():
            if not isinstance(peer_id, str) or not isinstance(alias, str):
                continue
            clean = sanitize_alias(alias)
            if peer_id and clean:
                out[peer_id] = clean
                if len(out) >= ALIAS_LIMIT:
                    break
        return out

    def save(self, aliases: dict[str, str]) -> None:
        clean: dict[str, str] = {}
        for peer_id, alias in aliases.items():
            if not peer_id:
                continue
            value = sanitize_alias(alias)
            if value:
                clean[peer_id] = value
                if len(clean) >= ALIAS_LIMIT:
                    break
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.path.write_text(
                json.dumps(clean, ensure_ascii=False), encoding="utf-8")
        except OSError as e:
            print(f"[np4] contact aliases write failed: {e}", flush=True)
