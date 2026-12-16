"""Headless UI behavior tests for the PyQt client.

Run with QT_QPA_PLATFORM=offscreen. Tests exercise the widget seams used by
main.py rather than reaching into controller internals.
"""

from __future__ import annotations

import json
import os
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PyQt6.QtWidgets import QApplication, QLabel, QPushButton  # noqa: E402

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

    def test_history_renders_date_dividers_and_compact_times(self) -> None:
        path = self._write_history([
            {
                "mine": False,
                "content": "第一天",
                "origin": "✓ 已验证 · peer…",
                "ts": "2019-01-02T10:15:00",
                "verified": True,
            },
            {
                "mine": True,
                "content": "第二天",
                "origin": "我 · 已进入匿名队列",
                "ts": "2019-01-03T11:30:00",
                "msg_id": "m2",
                "delivered": True,
            },
        ])
        page = main.ChatPage("peer-id", history_path=path)
        texts = [w.text() for w in page.findChildren(QLabel)]
        self.assertIn("2019年1月2日", texts)
        self.assertIn("2019年1月3日", texts)
        self.assertIn("10:15", texts)
        self.assertIn("11:30", texts)
        self.assertNotIn("2019-01-02T10:15:00", texts)

    def test_new_messages_persist_full_iso_timestamp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = Path(tmp.name) / "identity.chatlog"
        page = main.ChatPage("peer-id", history_path=path)
        page.add_outgoing("hello", msg_id="m1")
        entry = json.loads(path.read_text(encoding="utf-8").splitlines()[0])
        parsed = datetime.fromisoformat(entry["ts"])
        self.assertEqual(parsed.date(), datetime.now().date())

    def test_clear_history_removes_file_and_returns_to_empty_state(self) -> None:
        path = self._write_history([
            {
                "mine": True,
                "content": "旧消息",
                "origin": "我 · 已送达 ✓✓",
                "ts": "2025-12-30T10:00:00",
                "msg_id": "m1",
                "delivered": True,
            }
        ])
        page = main.ChatPage("peer-id", history_path=path)
        page.resize(720, 600)
        page.show()
        self.addCleanup(page.close)
        buttons = [
            b for b in page.findChildren(QPushButton)
            if b.text() == "清空记录"
        ]
        self.assertEqual(len(buttons), 1)
        page._confirm_clear_history = lambda: True
        buttons[0].click()
        self.assertEqual(page.messages.count(), 0)
        self.assertIsNot(page.message_stack.currentWidget(), page.messages)
        self.assertFalse(path.exists())
        # A late ack after clearing must not resurrect the deleted log.
        page.mark_delivered("m1")
        self.assertFalse(path.exists())

    def test_narrow_window_avoids_horizontal_overflow(self) -> None:
        path = self._write_history([
            {
                "mine": True,
                "content": "这是一条足够长的消息，用来验证窄窗口下气泡不会把列表撑出横向滚动条。",
                "origin": "我 · 已进入匿名队列",
                "ts": "2025-12-30T10:00:00",
                "msg_id": "m1",
                "delivered": True,
            }
        ])
        page = main.ChatPage("peer-id", history_path=path)
        page.resize(600, 600)
        page.show()
        self.addCleanup(page.close)
        QApplication.processEvents()
        self.assertEqual(page.messages.horizontalScrollBar().maximum(), 0)
        viewport_width = page.messages.viewport().width()
        for i in range(page.messages.count()):
            widget = page.messages.itemWidget(page.messages.item(i))
            if widget is not None:
                self.assertLessEqual(widget.width(), viewport_width)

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
    def _ready_page(self) -> tuple[main.ChatPage, list[tuple[str, str]]]:
        page = main.ChatPage("peer-id")
        page.set_peers([("peer-a", [])])
        page.dest.setCurrentText("peer-a")
        sent: list[tuple[str, str]] = []
        page.send_requested.connect(lambda dest, text: sent.append((dest, text)))
        return page, sent

    def test_send_completion_only_clears_the_text_that_was_sent(self) -> None:
        page = main.ChatPage("peer-id")
        page.input.setPlainText("first")
        page.clear_input("first")
        self.assertEqual(page.input.toPlainText(), "")

        page.input.setPlainText("second message")
        # A stale completion must not wipe text typed while send was in flight.
        page.clear_input("first")
        self.assertEqual(page.input.toPlainText(), "second message")

    def test_peers_show_short_id_but_send_full_id(self) -> None:
        long_id = "12D3KooWPeerOneExampleAddress1234567890abcd"
        page = main.ChatPage("peer-id")
        page.set_peers([(long_id, [])])
        page.dest.setCurrentIndex(0)
        shown = page.dest.currentText()
        self.assertNotEqual(shown, long_id)
        self.assertIn("…", shown)
        self.assertTrue(shown.endswith("abcd"))

        sent: list[tuple[str, str]] = []
        page.send_requested.connect(lambda dest, text: sent.append((dest, text)))
        page.input.setPlainText("hi")
        page._emit_send()
        self.assertEqual(sent, [(long_id, "hi")])

    def test_alias_persists_and_labels_picker_and_sender(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        alias_path = Path(tmp.name) / "identity.aliases.json"
        long_id = "12D3KooWPeerOneExampleAddress1234567890abcd"

        page = main.ChatPage("peer-id", aliases_path=alias_path)
        page.set_peers([(long_id, [])])
        page.set_alias(long_id, "  Alice   Home ")
        page.dest.setCurrentIndex(0)
        self.assertIn("Alice Home", page.dest.currentText())
        self.assertIn("abcd", page.dest.currentText())
        stored = json.loads(alias_path.read_text(encoding="utf-8"))
        self.assertEqual(stored, {long_id: "Alice Home"})

        before = page.findChildren(QLabel)
        page.add_incoming(long_id, "hi", verified=True)
        added = [w.text() for w in page.findChildren(QLabel) if w not in before]
        self.assertTrue(any("Alice Home" in text for text in added), added)

        restored = main.ChatPage("peer-id", aliases_path=alias_path)
        restored.set_peers([(long_id, [])])
        restored.dest.setCurrentIndex(0)
        self.assertIn("Alice Home", restored.dest.currentText())

        restored.set_alias(long_id, "")
        self.assertEqual(
            json.loads(alias_path.read_text(encoding="utf-8")), {})

    def test_verified_sender_label_keeps_group_and_tail(self) -> None:
        page = main.ChatPage("peer-id")
        before = page.findChildren(QLabel)
        page.add_incoming(
            "12D3KooWPeerOneExampleAddress1234567890abcd", "hi", verified=True)
        after = page.findChildren(QLabel)
        added = [w.text() for w in after if w not in before]
        self.assertTrue(any("…abcd" in text for text in added), added)

    def test_send_is_ignored_while_a_send_is_pending(self) -> None:
        page, sent = self._ready_page()
        page.input.setPlainText("one")
        page._emit_send()
        self.assertEqual(sent, [("peer-a", "one")])

        page.input.setPlainText("one again")
        page._emit_send()
        self.assertEqual(sent, [("peer-a", "one")])

        page.add_outgoing("one", msg_id="m1")
        page.input.setPlainText("two")
        page._emit_send()
        self.assertEqual(len(sent), 2)

    def test_send_error_is_inline_and_reenables_sending(self) -> None:
        page, sent = self._ready_page()
        page.input.setPlainText("one")
        page._emit_send()
        page.show_send_error("网络不可达")
        self.assertEqual(page.send_error.text(), "网络不可达")
        self.assertFalse(page.send_error.isHidden())

        page.input.setPlainText("two")
        page._emit_send()
        self.assertEqual(len(sent), 2)

    def test_unknown_destination_requires_confirmation(self) -> None:
        page = main.ChatPage("peer-id")
        page.set_peers([("known", [])])
        page.dest.setCurrentText("unknown")
        page.input.setPlainText("hi")
        sent: list[tuple[str, str]] = []
        page.send_requested.connect(lambda dest, text: sent.append((dest, text)))

        page._confirm_unknown_destination = lambda _dest: False
        page._emit_send()
        self.assertEqual(sent, [])

        page._confirm_unknown_destination = lambda _dest: True
        page._emit_send()
        self.assertEqual(sent, [("unknown", "hi")])


class _MemorySettings:
    def __init__(self, values: dict | None = None) -> None:
        self.values = values if values is not None else {}

    def value(self, key: str, default="", type=None):  # noqa: A002
        return self.values.get(key, default)

    def setValue(self, key: str, value) -> None:  # noqa: N802
        self.values[key] = value


class ReleaseVersionTest(unittest.TestCase):
    def test_app_version_matches_release(self) -> None:
        self.assertEqual(main.APP_VERSION, "0.0.2")


class ConnectionSettingsTest(unittest.TestCase):
    def test_connect_page_restores_and_saves_last_connection(self) -> None:
        store: dict = {}
        page = main.ConnectPage(settings=_MemorySettings(store))
        addr = "/ip4/127.0.0.1/tcp/4000/p2p/12D3KooWtest"
        page.bootstrap.setText(addr)
        page.hops.setText("2")
        emitted: list[tuple[str, int]] = []
        page.connect_requested.connect(
            lambda bootstrap, hops: emitted.append((bootstrap, hops)))
        page._emit_connect()
        self.assertEqual(emitted, [(addr, 2)])
        self.assertEqual(store, {"bootstrap": addr, "hops": "2"})

        restored = main.ConnectPage(settings=_MemorySettings(store))
        self.assertEqual(restored.bootstrap.text(), addr)
        self.assertEqual(restored.hops.text(), "2")


class MainWindowIntegrationTest(unittest.TestCase):
    def test_send_failure_is_reported_inline_without_modal(self) -> None:
        window = main.MainWindow()
        self.addCleanup(window.close)
        window._chat = main.ChatPage("peer-id")
        window._on_send_completed("hello", "网络不可达", "")
        self.assertEqual(window._chat.send_error.text(), "网络不可达")
        self.assertFalse(window._chat.send_error.isHidden())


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
