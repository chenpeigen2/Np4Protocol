"""Headless UI behavior tests for the PyQt client.

Run with QT_QPA_PLATFORM=offscreen. Tests exercise the widget seams used by
main.py rather than reaching into controller internals.
"""

from __future__ import annotations

import json
import os
import tempfile
import unittest
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PyQt6.QtWidgets import QApplication, QLabel  # noqa: E402

import main  # noqa: E402


_APP = QApplication.instance() or QApplication([])


class ChatHistoryUiTest(unittest.TestCase):
    def _write_history(self, entries: list[dict]) -> Path:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / "identity.chatlog"
        path.write_text(
            "\n".join(json.dumps(e, ensure_ascii=False) for e in entries) + "\n",
            encoding="utf-8",
        )
        return path

    def test_history_restores_delivery_state(self) -> None:
        path = self._write_history([
            {
                "mine": True,
                "content": "已收到的消息",
                "origin": "我 · 已进入匿名队列",
                "ts": "12:00",
                "msg_id": "abc",
                "delivered": True,
            }
        ])
        page = main.ChatPage("peer-id", history_path=path)
        texts = [w.text() for w in page.findChildren(QLabel)]
        self.assertIn("我 · 已送达 ✓✓", texts)

    def test_history_restores_unverified_warning_colour(self) -> None:
        path = self._write_history([
            {
                "mine": False,
                "content": "来源不明",
                "origin": "⚠ 未验证来源",
                "ts": "12:00",
                "verified": False,
            }
        ])
        page = main.ChatPage("peer-id", history_path=path)
        labels = [
            w for w in page.findChildren(QLabel)
            if w.text() == "⚠ 未验证来源"
        ]
        self.assertEqual(len(labels), 1)
        self.assertIn(main.WARN, labels[0].styleSheet())

    def test_history_restores_outgoing_tracking_for_late_ack(self) -> None:
        path = self._write_history([
            {
                "mine": True,
                "content": "等待回执",
                "origin": "我 · 已进入匿名队列",
                "ts": "12:00",
                "msg_id": "late-ack",
                "delivered": False,
            }
        ])
        page = main.ChatPage("peer-id", history_path=path)
        page.mark_delivered("late-ack")
        texts = [w.text() for w in page.findChildren(QLabel)]
        self.assertIn("我 · 已送达 ✓✓", texts)


class ComposerBehaviorTest(unittest.TestCase):
    def test_send_completion_only_clears_the_text_that_was_sent(self) -> None:
        page = main.ChatPage("peer-id")
        page.input.setPlainText("first")
        page.clear_input("first")
        self.assertEqual(page.input.toPlainText(), "")

        page.input.setPlainText("second message")
        # A stale completion must not wipe text typed while send was in flight.
        page.clear_input("first")
        self.assertEqual(page.input.toPlainText(), "second message")


class ConnectValidationTest(unittest.TestCase):
    def test_invalid_hops_are_rejected_before_connecting(self) -> None:
        page = main.ConnectPage()
        page.bootstrap.setText("/ip4/127.0.0.1/tcp/4000/p2p/12D3KooWtest")
        page.hops.setText("0")
        emitted: list[tuple[str, int]] = []
        page.connect_requested.connect(lambda addr, hops: emitted.append((addr, hops)))
        # Avoid blocking modal dialogs in the offscreen test: replace warning.
        original = main.QMessageBox.warning
        main.QMessageBox.warning = lambda *args, **kwargs: None
        self.addCleanup(setattr, main.QMessageBox, "warning", original)
        page._emit_connect()
        self.assertEqual(emitted, [])
        self.assertIn("跳数", page.status.text())


if __name__ == "__main__":
    unittest.main()
