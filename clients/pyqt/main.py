"""NP4 匿名聊天 — PyQt6 桌面客户端 (Windows / macOS / Linux)。

Layering: pages (this file, pure rendering) ← signals ← ChatController
(np4_controller.py, all state & business logic) ← BridgeWorker
(np4_worker.py, native calls on one thread) ← np4bridge (Go).

Visual language: layered deep-space surfaces, one emerald accent, clear
information hierarchy, and calm state-change motion — mirrored by the
Flutter client so the two GUIs feel like one product.

Run:  python main.py
Demo: NP4_BOOTSTRAP=<multiaddr> NP4_AUTOCONNECT=1 python main.py
"""

from __future__ import annotations

import json
import os
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

from PyQt6.QtCore import (
    QAbstractAnimation,
    QStandardPaths,
    QEasingCurve,
    QPropertyAnimation,
    QSettings,
    Qt,
    QTimer,
    pyqtSignal,
)
from PyQt6.QtGui import QColor, QFont, QFontMetrics, QIcon, QPalette
from PyQt6.QtWidgets import (
    QApplication,
    QComboBox,
    QFrame,
    QHBoxLayout,
    QInputDialog,
    QLabel,
    QLineEdit,
    QListWidget,
    QListWidgetItem,
    QMainWindow,
    QMessageBox,
    QPushButton,
    QStackedWidget,
    QTextEdit,
    QVBoxLayout,
    QWidget,
)

from np4_aliases import ContactAliases, sanitize_alias
from np4_controller import AUTOCONNECT, BOOTSTRAP_ENV, ChatController, validate_bootstrap

APP_VERSION = "0.0.2"

# -- design tokens (mirror lib/app/theme.dart and the dashboard CSS) --------
BG = "#080D18"
SURFACE = "#101827"
SURFACE_HIGH = "#172235"
ELEVATED = "#1D2A42"
BORDER = "#25344D"
ACCENT = "#34D399"
ACCENT_CONTAINER = "#102C21"
ON_ACCENT = "#041A13"
TEXT = "#F1F4FA"
MUTED = "#A4AEC2"
FAINT = "#7C889E"
WARN = "#F3B94D"
DANGER = "#F0716E"

GLOBAL_QSS = f"""
QMainWindow, QWidget#page {{ background: {BG}; }}
QLabel {{ color: {TEXT}; font-size: 13px; }}
QLabel#eyebrow {{ color: {ACCENT}; font-size: 11px; font-weight: 700; }}
QLabel#title {{ font-size: 30px; font-weight: 700; color: {TEXT}; }}
QLabel#subtitle {{ color: {MUTED}; font-size: 14px; }}
QLabel#hint {{ color: {FAINT}; font-size: 11.5px; }}
QLabel#trust {{ color: {MUTED}; font-size: 11.5px; }}
QLabel#origin {{ font-size: 11px; font-weight: 600; }}
QLabel#ts {{ color: {FAINT}; font-size: 10px; }}
QLabel#dateDivider {{ color: {FAINT}; font-size: 10.5px; font-weight: 600; }}
QFrame#dateLine {{ background: {BORDER}; border: none; }}
QLabel#fieldLabel {{ color: {MUTED}; font-size: 12px; font-weight: 600; }}
QLabel#sectionTitle {{ color: {TEXT}; font-size: 15px; font-weight: 600; }}
QLabel#headerTitle {{ color: {TEXT}; font-size: 14px; font-weight: 600; }}
QLabel#statusLine {{ color: {MUTED}; font-size: 11.5px; }}
QLabel#avatar {{
    background: {ACCENT_CONTAINER};
    color: {ACCENT};
    border: 1px solid rgba(52, 211, 153, 0.30);
    border-radius: 18px;
    font-size: 14px;
    font-weight: 700;
}}
QLabel#badge {{
    background: {ACCENT_CONTAINER};
    color: {ACCENT};
    border: 1px solid rgba(52, 211, 153, 0.25);
    border-radius: 9px;
    padding: 3px 8px;
    font-size: 10px;
    font-weight: 700;
}}
QFrame#accentBar {{ background: {ACCENT}; border: none; border-radius: 1px; }}
QFrame#card {{
    background: {SURFACE};
    border: 1px solid {BORDER};
    border-radius: 20px;
}}
QFrame#emptyIcon {{
    background: {SURFACE};
    border: 1px solid {BORDER};
    border-radius: 26px;
}}
QFrame#bubbleMine {{
    background: {ACCENT_CONTAINER};
    border: 1px solid rgba(52, 211, 153, 0.30);
    border-radius: 16px;
}}
QFrame#bubbleTheirs {{
    background: {SURFACE_HIGH};
    border: 1px solid {BORDER};
    border-radius: 16px;
}}

QLineEdit, QTextEdit, QComboBox {{
    background: {SURFACE_HIGH};
    color: {TEXT};
    border: 1px solid {BORDER};
    border-radius: 12px;
    padding: 10px 13px;
    font-size: 13px;
    selection-background-color: {ACCENT};
    selection-color: {ON_ACCENT};
}}
QLineEdit:focus, QTextEdit:focus, QComboBox:focus {{
    border: 1px solid {ACCENT};
}}
QComboBox::drop-down {{ border: none; width: 26px; }}
QComboBox QAbstractItemView {{
    background: {SURFACE};
    color: {TEXT};
    border: 1px solid {BORDER};
    selection-background-color: {ACCENT_CONTAINER};
    selection-color: {ACCENT};
    outline: none;
}}

QPushButton {{
    background: {SURFACE_HIGH};
    color: {MUTED};
    border: 1px solid {BORDER};
    border-radius: 11px;
    padding: 9px 14px;
    font-size: 12.5px;
    font-weight: 500;
}}
QPushButton:hover {{ color: {ACCENT}; border-color: rgba(52,211,153,.45); }}
QPushButton:focus {{ border: 1px solid {ACCENT}; }}
QPushButton:disabled {{ color: {FAINT}; }}
QPushButton#primary:focus {{ border: 2px solid #A7F3D0; }}
QPushButton#ghost {{
    background: transparent;
    border: 1px solid {BORDER};
    padding: 7px 11px;
    font-size: 11.5px;
}}
QPushButton#ghost:hover {{ background: {SURFACE_HIGH}; }}
QPushButton#primary {{
    background: {ACCENT};
    color: {ON_ACCENT};
    font-size: 14px;
    font-weight: 700;
    padding: 13px;
    border: none;
    border-radius: 13px;
}}
QPushButton#primary:hover {{ background: #45E0A8; }}
QPushButton#primary:disabled {{ background: {SURFACE_HIGH}; color: {FAINT}; }}
QPushButton#send {{
    background: {ACCENT};
    color: {ON_ACCENT};
    border: none;
    border-radius: 14px;
    font-size: 13px;
    font-weight: 700;
    padding: 0 18px;
}}
QPushButton#send:hover {{ background: #45E0A8; }}
QPushButton#send:disabled {{ background: {SURFACE_HIGH}; color: {FAINT}; }}

QListWidget {{
    background: transparent;
    border: none;
    outline: none;
}}
QListWidget::item {{ background: transparent; }}
QListWidget::item:selected {{ background: transparent; }}

QScrollBar:vertical {{
    background: transparent; width: 8px; margin: 2px;
}}
QScrollBar::handle:vertical {{
    background: {BORDER}; border-radius: 4px; min-height: 30px;
}}
QScrollBar::add-line, QScrollBar::sub-line {{ height: 0; }}
QFrame#header {{
    background: {SURFACE};
    border: 1px solid {BORDER};
    border-radius: 16px;
}}
QFrame#footer {{
    background: {SURFACE};
    border: 1px solid {BORDER};
    border-radius: 18px;
}}
"""


def _dark_palette(app: QApplication) -> None:
    """Fusion + dark palette so native widgets (menus, dialogs) match too."""
    app.setStyle("Fusion")
    p = QPalette()
    p.setColor(QPalette.ColorRole.Window, QColor(BG))
    p.setColor(QPalette.ColorRole.WindowText, QColor(TEXT))
    p.setColor(QPalette.ColorRole.Base, QColor(SURFACE))
    p.setColor(QPalette.ColorRole.AlternateBase, QColor(SURFACE_HIGH))
    p.setColor(QPalette.ColorRole.Text, QColor(TEXT))
    p.setColor(QPalette.ColorRole.Button, QColor(SURFACE))
    p.setColor(QPalette.ColorRole.ButtonText, QColor(TEXT))
    p.setColor(QPalette.ColorRole.Highlight, QColor(ACCENT))
    p.setColor(QPalette.ColorRole.HighlightedText, QColor(ON_ACCENT))
    p.setColor(QPalette.ColorRole.ToolTipBase, QColor(SURFACE))
    p.setColor(QPalette.ColorRole.ToolTipText, QColor(TEXT))
    p.setColor(QPalette.ColorRole.PlaceholderText, QColor(FAINT))
    app.setPalette(p)


def _fade_in(widget: QWidget, ms: int = 240) -> None:
    """One-shot top-level fade. Window opacity only — no paint hacks; widgets
    inside layouts use _expand_into_list (pure geometry)."""
    widget.setWindowOpacity(0.0)
    anim = QPropertyAnimation(widget, b"windowOpacity", widget)
    anim.setDuration(ms)
    anim.setStartValue(0.0)
    anim.setEndValue(1.0)
    anim.setEasingCurve(QEasingCurve.Type.OutCubic)
    anim.start(QAbstractAnimation.DeletionPolicy.DeleteWhenStopped)


def _expand_into_list(messages: QListWidget, row: QWidget, ms: int = 260) -> None:
    """Row entrance as a vertical expand: pure geometry, no paint effects —
    QGraphicsOpacityEffect inside a QListWidget viewport fights its painter.
    The item's size hint and the row's maximum height are driven together."""
    from PyQt6.QtCore import QSize, QVariantAnimation

    full = row.sizeHint().height()
    width = row.sizeHint().width()
    item = messages.item(messages.count() - 1)
    anim = QVariantAnimation(messages)
    anim.setStartValue(24.0)
    anim.setEndValue(float(max(full, 24)))
    anim.setDuration(ms)
    anim.setEasingCurve(QEasingCurve.Type.OutCubic)

    def apply(value) -> None:
        h = int(value)
        item.setSizeHint(QSize(width, h))
        row.setMaximumHeight(h)

    anim.valueChanged.connect(apply)
    anim.start(QAbstractAnimation.DeletionPolicy.DeleteWhenStopped)


def _stamp() -> str:
    return datetime.now().strftime("%H:%M")


def _now_iso() -> str:
    return datetime.now().isoformat(timespec="seconds")


def _display_time(raw: str) -> str:
    """Accepts new ISO timestamps and legacy HH:MM strings."""
    if not raw:
        return _stamp()
    try:
        return datetime.fromisoformat(raw).strftime("%H:%M")
    except ValueError:
        return raw


def _parse_ts_date(raw: str) -> date | None:
    if not raw:
        return None
    try:
        return datetime.fromisoformat(raw).date()
    except ValueError:
        return None


def _short_peer(peer_id: str, max_chars: int = 14) -> str:
    if len(peer_id) <= max_chars:
        return peer_id
    tail = 4 if max_chars >= 10 else 2
    head = max(1, max_chars - tail - 1)
    return f"{peer_id[:head]}…{peer_id[-tail:]}"


def _date_divider_label(day: date, today: date | None = None) -> str:
    ref = today or date.today()
    if day == ref:
        return "今天"
    if day == ref - timedelta(days=1):
        return "昨天"
    if day.year == ref.year:
        return f"{day.month}月{day.day}日"
    return f"{day.year}年{day.month}月{day.day}日"


class ConnectPage(QWidget):
    connect_requested = pyqtSignal(str, int)  # bootstrap multiaddr, hops

    def __init__(self, settings=None) -> None:
        super().__init__()
        self._settings = (settings if settings is not None
                          else QSettings("NP4", "np4chat"))
        saved_bootstrap = self._settings.value("bootstrap", "", type=str) or ""
        saved_hops = self._settings.value("hops", "1", type=str) or "1"
        try:
            hops_value = int(saved_hops)
            if not 1 <= hops_value <= 25:
                saved_hops = "1"
        except ValueError:
            saved_hops = "1"
        self.setObjectName("page")
        outer = QVBoxLayout(self)
        outer.setContentsMargins(32, 24, 32, 24)
        outer.setSpacing(0)

        # Brand bar: product identity first, chrome second.
        topbar = QHBoxLayout()
        topbar.setSpacing(9)
        icon_path = Path(__file__).resolve().parent / "assets" / "icon.png"
        mark = QLabel()
        if icon_path.exists():
            mark.setPixmap(_pixmap_icon(icon_path, 28))
        topbar.addWidget(mark)
        wordmark = QLabel("NP4")
        wordmark.setStyleSheet(
            f"color: {TEXT}; font-size: 15px; font-weight: 700;")
        topbar.addWidget(wordmark)
        topbar.addStretch(1)
        badge = QLabel("MIXNET")
        badge.setObjectName("badge")
        topbar.addWidget(badge)
        outer.addLayout(topbar)
        outer.addStretch(1)

        hero = QWidget()
        hero.setFixedWidth(480)
        layout = QVBoxLayout(hero)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(0)

        accent_bar = QFrame()
        accent_bar.setObjectName("accentBar")
        accent_bar.setFixedSize(32, 2)
        layout.addWidget(accent_bar)
        layout.addSpacing(14)
        eyebrow = QLabel("PRIVATE CONVERSATION")
        eyebrow.setObjectName("eyebrow")
        layout.addWidget(eyebrow)
        layout.addSpacing(8)
        title = QLabel("NP4 匿名聊天")
        title.setObjectName("title")
        layout.addWidget(title)
        layout.addSpacing(10)
        subtitle = QLabel(
            "消息经洋葱路由与批量混洗，网络只看得到等长密文，看不到你在和谁说话。"
        )
        subtitle.setObjectName("subtitle")
        subtitle.setWordWrap(True)
        layout.addWidget(subtitle)
        layout.addSpacing(10)
        trust = QLabel("定长 4096B cell   ·   逐跳洋葱加密   ·   送达可验证")
        trust.setObjectName("trust")
        layout.addWidget(trust)
        layout.addSpacing(18)

        card = QFrame()
        card.setObjectName("card")
        card_layout = QVBoxLayout(card)
        card_layout.setContentsMargins(20, 18, 20, 20)
        card_layout.setSpacing(8)

        card_head = QHBoxLayout()
        section = QLabel("连接到网络")
        section.setObjectName("sectionTitle")
        card_head.addWidget(section)
        card_head.addStretch(1)
        local_note = QLabel("身份仅保存在本机")
        local_note.setObjectName("hint")
        card_head.addWidget(local_note)
        card_layout.addLayout(card_head)
        card_layout.addSpacing(5)

        field_label = QLabel("Bootstrap 节点")
        field_label.setObjectName("fieldLabel")
        card_layout.addWidget(field_label)
        self.bootstrap = QLineEdit(BOOTSTRAP_ENV or saved_bootstrap)
        self.bootstrap.setPlaceholderText("/ip4/203.0.113.7/tcp/4000/p2p/12D3KooW...")
        self.bootstrap.setClearButtonEnabled(True)
        self.bootstrap.setFixedHeight(42)
        card_layout.addWidget(self.bootstrap)

        addr_hint = QLabel(
            "填写服务器 ./bootstrap start 输出的地址；云服务器请使用公网 IP"
        )
        addr_hint.setObjectName("hint")
        addr_hint.setWordWrap(True)
        card_layout.addWidget(addr_hint)
        card_layout.addSpacing(6)

        hops_row = QHBoxLayout()
        hops_row.setSpacing(10)
        hops_label = QLabel("洋葱跳数")
        hops_label.setObjectName("fieldLabel")
        hops_row.addWidget(hops_label)
        self.hops = QLineEdit(saved_hops)
        self.hops.setFixedSize(68, 40)
        self.hops.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.hops.setToolTip("1–25；单服务器部署保持 1")
        hops_row.addWidget(self.hops)
        hops_hint = QLabel("单服务器保持 1；多中继可选 2–3")
        hops_hint.setObjectName("hint")
        hops_hint.setWordWrap(True)
        hops_row.addWidget(hops_hint, 1)
        card_layout.addLayout(hops_row)
        card_layout.addSpacing(8)

        self.connect_btn = QPushButton("进入匿名网络  →")
        self.connect_btn.setObjectName("primary")
        self.connect_btn.setFixedHeight(46)
        self.connect_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        self.connect_btn.clicked.connect(self._emit_connect)
        card_layout.addWidget(self.connect_btn)

        self.status = QLabel("")
        self.status.setObjectName("subtitle")
        self.status.setWordWrap(True)
        self.status.setVisible(False)
        card_layout.addSpacing(2)
        card_layout.addWidget(self.status)

        layout.addWidget(card)
        layout.addSpacing(16)
        hint = QLabel("消息为尽力送达，对方离线即丢失；收到回执后才会显示已送达。")
        hint.setObjectName("hint")
        hint.setWordWrap(True)
        layout.addWidget(hint)
        outer.addWidget(hero, 0, Qt.AlignmentFlag.AlignHCenter)
        outer.addStretch(1)

    def _set_status(self, text: str, tone: str = "muted") -> None:
        color = {"error": DANGER, "warn": WARN, "muted": MUTED}[tone]
        self.status.setStyleSheet(
            f"color: {color}; font-size: 12px;")
        self.status.setText(text)
        self.status.setVisible(bool(text))

    def _emit_connect(self) -> None:
        bootstrap = self.bootstrap.text().strip()
        if error := validate_bootstrap(bootstrap):
            self._set_status(error, "error")
            return
        raw_hops = self.hops.text().strip() or "1"
        try:
            hops = int(raw_hops)
        except ValueError:
            self._set_status("跳数必须是 1–25 的整数", "error")
            return
        if not 1 <= hops <= 25:
            self._set_status("跳数必须是 1–25 的整数", "error")
            return
        self._settings.setValue("bootstrap", bootstrap)
        self._settings.setValue("hops", str(hops))
        self.connect_btn.setEnabled(False)
        self.connect_btn.setText("正在连接…")
        self._set_status("正在创建节点，加载身份并启动网络…", "muted")
        self.connect_requested.emit(bootstrap, hops)

    def set_busy(self, status: str) -> None:
        self._set_status(status, "muted")

    def mark_failed(self, message: str) -> None:
        self.connect_btn.setEnabled(True)
        self.connect_btn.setText("进入匿名网络  →")
        self._set_status(message, "error")


class SendTextEdit(QTextEdit):
    """QTextEdit that honors the placeholder's promise: Ctrl+Enter sends."""

    send_requested = pyqtSignal()

    def keyPressEvent(self, event) -> None:  # noqa: N802 (Qt naming)
        ctrl = event.modifiers() & Qt.KeyboardModifier.ControlModifier
        if ctrl and event.key() in (
            Qt.Key.Key_Return,
            Qt.Key.Key_Enter,
        ):
            self.send_requested.emit()
            return
        super().keyPressEvent(event)


class Bubble(QFrame):
    """One chat message: content first, attribution and receipt as metadata."""

    def __init__(
        self,
        text: str,
        origin: str,
        mine: bool,
        origin_color: str,
        ts: str = "",
        delivered: bool = False,
    ) -> None:
        super().__init__()
        self._mine = mine
        self._queued_origin = origin
        self.setObjectName("bubbleMine" if mine else "bubbleTheirs")
        v = QVBoxLayout(self)
        v.setContentsMargins(14, 10, 14, 9)
        v.setSpacing(5)

        content = QLabel(text)
        content.setWordWrap(True)
        content.setTextFormat(Qt.TextFormat.PlainText)
        content.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        font = content.font()
        font.setPixelSize(14)
        content.setFont(font)
        metrics = QFontMetrics(font)
        lines = text.splitlines() or [text]
        natural = max(metrics.horizontalAdvance(line) for line in lines)
        content.setMinimumWidth(min(430, max(64, natural + 4)))
        content.setStyleSheet(f"color: {TEXT};")

        self._origin_label = QLabel(origin)
        self._origin_label.setObjectName("origin")
        if mine:
            v.addWidget(content)
            footer = QHBoxLayout()
            footer.setContentsMargins(0, 0, 0, 0)
            footer.setSpacing(8)
            footer.addWidget(self._origin_label)
            footer.addStretch(1)
            ts_label = QLabel(_display_time(ts) if ts else _stamp())
            ts_label.setObjectName("ts")
            footer.addWidget(ts_label)
            v.addLayout(footer)
            self.set_delivered(delivered)
        else:
            self._origin_label.setStyleSheet(
                f"color: {origin_color}; font-size: 11px; font-weight: 600;")
            v.addWidget(self._origin_label)
            v.addWidget(content)
            ts_label = QLabel(_display_time(ts) if ts else _stamp())
            ts_label.setObjectName("ts")
            ts_label.setAlignment(Qt.AlignmentFlag.AlignRight)
            v.addWidget(ts_label)

    def set_delivered(self, delivered: bool) -> None:
        if not self._mine:
            return
        if delivered:
            self._origin_label.setText("我 · 已送达 ✓✓")
            color = ACCENT
        else:
            self._origin_label.setText(self._queued_origin)
            color = MUTED
        self._origin_label.setStyleSheet(
            f"color: {color}; font-size: 11px; font-weight: 600;")


class MessageRow(QWidget):
    """A list row holding one bubble, aligned right (mine) or left (theirs)."""

    def __init__(self, bubble: Bubble, mine: bool) -> None:
        super().__init__()
        h = QHBoxLayout(self)
        h.setContentsMargins(6, 4, 6, 4)
        if mine:
            h.addStretch(1)
            h.addWidget(bubble, 0, Qt.AlignmentFlag.AlignBottom)
        else:
            h.addWidget(bubble, 0, Qt.AlignmentFlag.AlignBottom)
            h.addStretch(1)


class _DateDivider(QWidget):
    """Centered day marker with thin rules on both sides."""

    def __init__(self, label: str) -> None:
        super().__init__()
        h = QHBoxLayout(self)
        h.setContentsMargins(8, 8, 8, 4)
        h.setSpacing(10)
        left = QFrame()
        left.setObjectName("dateLine")
        left.setFixedHeight(1)
        h.addWidget(left, 1)
        text = QLabel(label)
        text.setObjectName("dateDivider")
        h.addWidget(text)
        right = QFrame()
        right.setObjectName("dateLine")
        right.setFixedHeight(1)
        h.addWidget(right, 1)


def _history_row(
    text: str,
    ts: str,
    origin: str,
    mine: bool,
    verified: bool | None = None,
    delivered: bool = False,
) -> tuple[QListWidgetItem, MessageRow, Bubble]:
    """Build a persisted row with the same visual semantics as a live one."""
    if mine:
        bubble = Bubble(
            text, origin or "我 · 已进入匿名队列", mine=True,
            origin_color=MUTED, ts=ts, delivered=delivered)
    else:
        is_verified = origin.startswith("✓") if verified is None else verified
        display_origin = origin or (
            "✓ 已验证" if is_verified else "⚠ 未验证来源")
        bubble = Bubble(
            text, display_origin, mine=False,
            origin_color=ACCENT if is_verified else WARN, ts=ts)
    row = MessageRow(bubble, mine=mine)
    item = QListWidgetItem()
    hint = row.sizeHint()
    from PyQt6.QtCore import QSize
    item.setSizeHint(QSize(max(hint.width(), 360), max(hint.height(), 44)))
    return item, row, bubble


class ChatPage(QWidget):
    send_requested = pyqtSignal(str, str)  # dest, text
    refresh_requested = pyqtSignal()

    HISTORY_LIMIT = 500  # keep the most recent messages on disk

    def __init__(
        self,
        peer_id: str,
        history_path: Path | None = None,
        aliases_path: Path | None = None,
    ) -> None:
        super().__init__()
        self.setObjectName("page")
        self._peer_id = peer_id
        self._contacts: list[str] = []
        self._alias_store = (
            ContactAliases(aliases_path) if aliases_path is not None else None)
        self._aliases = self._alias_store.load() if self._alias_store else {}
        # Chat history lives next to the identity file (same trust boundary,
        # same backup story). Plaintext by design: anyone with filesystem
        # access to the identity already owns this identity's messages.
        self._history_path = history_path
        # msg_id → outgoing bubble, for delivery receipts.
        self._tracked: dict[str, Bubble] = {}
        self._send_pending = False
        self._last_date: date | None = None
        layout = QVBoxLayout(self)
        layout.setContentsMargins(16, 12, 16, 14)
        layout.setSpacing(12)

        # Header: who/what this page is, network health, and my identity.
        header = QFrame()
        header.setObjectName("header")
        header_layout = QHBoxLayout(header)
        header_layout.setContentsMargins(14, 10, 12, 10)
        header_layout.setSpacing(11)
        avatar = QLabel("N")
        avatar.setObjectName("avatar")
        avatar.setFixedSize(36, 36)
        avatar.setAlignment(Qt.AlignmentFlag.AlignCenter)
        header_layout.addWidget(avatar)

        heading = QVBoxLayout()
        heading.setSpacing(2)
        title = QLabel("匿名会话")
        title.setObjectName("headerTitle")
        heading.addWidget(title)
        status_row = QHBoxLayout()
        status_row.setSpacing(6)
        self.dot = QLabel()
        self.dot.setFixedSize(7, 7)
        self.dot.setStyleSheet(
            f"background: {MUTED}; border-radius: 3px;")
        status_row.addWidget(self.dot, 0, Qt.AlignmentFlag.AlignVCenter)
        self.state = QLabel("连接中…")
        self.state.setObjectName("statusLine")
        status_row.addWidget(self.state)
        status_row.addStretch(1)
        heading.addLayout(status_row)
        header_layout.addLayout(heading, 1)

        actions = QHBoxLayout()
        actions.setSpacing(6)
        self._copy_btn = QPushButton("复制我的 ID")
        self._copy_btn.setObjectName("ghost")
        self._copy_btn.setToolTip(peer_id)
        self._copy_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        self._copy_btn.clicked.connect(self._copy_identity)
        actions.addWidget(self._copy_btn)
        self._clear_btn = QPushButton("清空记录")
        self._clear_btn.setObjectName("ghost")
        self._clear_btn.setToolTip("删除本机保存的聊天记录")
        self._clear_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        self._clear_btn.clicked.connect(self._on_clear_history_clicked)
        actions.addWidget(self._clear_btn)
        header_layout.addLayout(actions)
        layout.addWidget(header)

        self.messages = QListWidget()
        self.messages.setWordWrap(True)
        self.messages.setSelectionMode(QListWidget.SelectionMode.NoSelection)
        self.messages.setVerticalScrollMode(QListWidget.ScrollMode.ScrollPerPixel)
        self.messages.setHorizontalScrollBarPolicy(
            Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self._empty = self._build_empty_state()
        self.message_stack = QStackedWidget()
        self.message_stack.addWidget(self._empty)
        self.message_stack.addWidget(self.messages)
        layout.addWidget(self.message_stack, 1)

        footer = QFrame()
        footer.setObjectName("footer")
        footer_layout = QVBoxLayout(footer)
        footer_layout.setContentsMargins(14, 12, 14, 14)
        footer_layout.setSpacing(8)

        dest_row = QHBoxLayout()
        dest_row.setSpacing(8)
        dest_label = QLabel("发送给")
        dest_label.setObjectName("fieldLabel")
        dest_row.addWidget(dest_label)
        self.dest = QComboBox()
        self.dest.setEditable(True)
        self.dest.setInsertPolicy(QComboBox.InsertPolicy.NoInsert)
        self.dest.setMinimumContentsLength(22)
        self.dest.setSizeAdjustPolicy(
            QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon
        )
        self.dest.setPlaceholderText("选择在线联系人，或粘贴 Peer ID")
        dest_row.addWidget(self.dest, 1)
        refresh_btn = QPushButton("刷新")
        refresh_btn.setObjectName("ghost")
        refresh_btn.setToolTip("刷新在线节点列表")
        refresh_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        refresh_btn.clicked.connect(self.refresh_requested)
        dest_row.addWidget(refresh_btn)
        alias_btn = QPushButton("备注")
        alias_btn.setObjectName("ghost")
        alias_btn.setToolTip("给当前联系人设置本地备注（仅本机保存）")
        alias_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        alias_btn.clicked.connect(self._edit_alias)
        dest_row.addWidget(alias_btn)
        footer_layout.addLayout(dest_row)

        self.dest_hint = QLabel("")
        self.dest_hint.setObjectName("hint")
        self.dest_hint.setWordWrap(True)
        footer_layout.addWidget(self.dest_hint)

        self.send_error = QLabel("")
        self.send_error.setStyleSheet(
            f"color: {DANGER}; font-size: 11.5px; font-weight: 500;")
        self.send_error.setWordWrap(True)
        self.send_error.setVisible(False)
        footer_layout.addWidget(self.send_error)
        self._error_timer = QTimer(self)
        self._error_timer.setSingleShot(True)
        self._error_timer.timeout.connect(
            lambda: self.send_error.setVisible(False))

        input_row = QHBoxLayout()
        input_row.setSpacing(8)
        self.input = SendTextEdit()
        self.input.send_requested.connect(self._emit_send)
        self.input.setFixedHeight(58)
        self.input.setPlaceholderText("输入消息…  Ctrl+Enter 发送")
        input_row.addWidget(self.input, 1)
        self.send_btn = QPushButton("发送")
        self.send_btn.setObjectName("send")
        self.send_btn.setFixedSize(88, 58)
        self.send_btn.setCursor(Qt.CursorShape.PointingHandCursor)
        self.send_btn.clicked.connect(self._emit_send)
        input_row.addWidget(self.send_btn)
        footer_layout.addLayout(input_row)
        layout.addWidget(footer)

        self.dest.currentTextChanged.connect(self._update_dest_hint)
        self._load_history()
        self._update_dest_hint()

    def _build_empty_state(self) -> QWidget:
        holder = QWidget()
        v = QVBoxLayout(holder)
        v.setContentsMargins(24, 24, 24, 24)
        v.setSpacing(0)
        v.addStretch(2)
        icon_frame = QFrame()
        icon_frame.setObjectName("emptyIcon")
        icon_frame.setFixedSize(84, 84)
        icon_layout = QVBoxLayout(icon_frame)
        icon_layout.setContentsMargins(0, 0, 0, 0)
        icon_layout.setAlignment(Qt.AlignmentFlag.AlignCenter)
        icon_path = Path(__file__).resolve().parent / "assets" / "icon.png"
        icon = QLabel()
        if icon_path.exists():
            icon.setPixmap(_pixmap_icon(icon_path, 48))
        else:
            icon.setText("N")
            icon.setAlignment(Qt.AlignmentFlag.AlignCenter)
            icon.setStyleSheet(f"color: {ACCENT}; font-size: 24px; font-weight: 700;")
        icon_layout.addWidget(icon)
        v.addWidget(icon_frame, 0, Qt.AlignmentFlag.AlignHCenter)
        v.addSpacing(16)
        title = QLabel("开始一段匿名对话")
        title.setAlignment(Qt.AlignmentFlag.AlignCenter)
        title.setStyleSheet(f"color: {TEXT}; font-size: 16px; font-weight: 600;")
        v.addWidget(title)
        v.addSpacing(6)
        body = QLabel("从下方选择在线联系人，消息经混洗网络送达。\n对方的身份只在验证标签通过后显示。")
        body.setObjectName("hint")
        body.setAlignment(Qt.AlignmentFlag.AlignCenter)
        body.setWordWrap(True)
        v.addWidget(body)
        v.addStretch(3)
        return holder

    def _copy_identity(self) -> None:
        QApplication.clipboard().setText(self._peer_id)
        self._copy_btn.setText("已复制")
        QTimer.singleShot(1500, lambda: self._copy_btn.setText("复制我的 ID"))

    def _set_send_pending(self, pending: bool) -> None:
        self._send_pending = pending
        self.send_btn.setEnabled(not pending)
        self.send_btn.setText("发送中" if pending else "发送")
        self._clear_btn.setEnabled(not pending)

    def _finish_send(self) -> None:
        self._set_send_pending(False)
        self._error_timer.stop()
        self.send_error.setVisible(False)

    def show_send_error(self, message: str) -> None:
        self._set_send_pending(False)
        self.send_error.setText(message)
        self.send_error.setVisible(True)
        self._error_timer.start(5000)
        # The footer grows on the next layout pass: keep the newest message
        # visible above it.
        QTimer.singleShot(0, self.messages.scrollToBottom)

    def _confirm_unknown_destination(self, dest: str) -> bool:
        box = QMessageBox(self)
        box.setIcon(QMessageBox.Icon.Warning)
        box.setWindowTitle("可能无法送达")
        box.setText("对方不在当前在线列表中")
        box.setInformativeText(
            f"{_short_peer(dest, 24)} 可能已离线，或地址已过期。\n"
            "消息仍会进入匿名队列，但大概率丢失。仍要发送吗？"
        )
        cancel = box.addButton("取消", QMessageBox.ButtonRole.RejectRole)
        send = box.addButton("仍要发送", QMessageBox.ButtonRole.AcceptRole)
        box.setDefaultButton(cancel)
        box.exec()
        return box.clickedButton() is send

    def _confirm_clear_history(self) -> bool:
        box = QMessageBox(self)
        box.setIcon(QMessageBox.Icon.Warning)
        box.setWindowTitle("清空聊天记录")
        box.setText("清空本机聊天记录？")
        box.setInformativeText(
            "只删除本机保存的消息，不会影响身份或对方。此操作无法撤销。"
        )
        cancel = box.addButton("取消", QMessageBox.ButtonRole.RejectRole)
        clear = box.addButton("清空", QMessageBox.ButtonRole.DestructiveRole)
        box.setDefaultButton(cancel)
        box.exec()
        return box.clickedButton() is clear

    def _on_clear_history_clicked(self) -> None:
        if self._confirm_clear_history():
            self.clear_history()

    def clear_history(self) -> None:
        self.messages.clear()
        self._tracked.clear()
        self._last_date = None
        self._finish_send()
        self.message_stack.setCurrentWidget(self._empty)
        if self._history_path is not None:
            try:
                if self._history_path.exists():
                    self._history_path.unlink()
            except OSError as e:
                print(f"[np4] chat history clear failed: {e}", flush=True)

    def _alias_for(self, peer_id: str) -> str:
        return self._aliases.get(peer_id, "")

    def _label_for_peer(self, peer_id: str, max_chars: int = 14) -> str:
        return self._alias_for(peer_id) or _short_peer(peer_id, max_chars)

    def _peer_display(self, peer_id: str) -> str:
        alias = self._alias_for(peer_id)
        if alias:
            return f"{alias} · {_short_peer(peer_id, 16)}"
        return _short_peer(peer_id, 28)

    def set_alias(self, peer_id: str, alias: str) -> None:
        clean = sanitize_alias(alias)
        if clean:
            self._aliases[peer_id] = clean
        else:
            self._aliases.pop(peer_id, None)
        if self._alias_store is not None:
            self._alias_store.save(self._aliases)
        self._populate_dest_items()

    def _edit_alias(self) -> None:
        dest = self._dest_peer_id()
        if not dest:
            return
        text, ok = QInputDialog.getText(
            self,
            "联系人备注",
            f"给 {_short_peer(dest, 24)} 设置备注（留空清除）：",
            QLineEdit.EchoMode.Normal,
            self._alias_for(dest),
        )
        if ok:
            self.set_alias(dest, text)

    def _dest_peer_id(self) -> str:
        text = self.dest.currentText().strip()
        index = self.dest.currentIndex()
        if 0 <= index < self.dest.count() and self.dest.itemText(index) == text:
            data = self.dest.itemData(index)
            if data:
                return str(data)
        index = self.dest.findText(text)
        if index >= 0:
            data = self.dest.itemData(index)
            if data:
                return str(data)
        return text

    def _emit_send(self) -> None:
        if self._send_pending:
            return
        dest = self._dest_peer_id()
        text = self.input.toPlainText().strip()
        if not dest or not text:
            return
        if dest not in self._contacts and not self._confirm_unknown_destination(dest):
            return
        self._error_timer.stop()
        self.send_error.setVisible(False)
        self._set_send_pending(True)
        self.send_requested.emit(dest, text)

    # -- rendering (called from controller signals) ---------------------------

    def set_state(self, state: str) -> None:
        self.state.setText(state)
        color = (DANGER if ("发送会失败" in state or "⚠" in state)
                 else ACCENT)
        self.dot.setStyleSheet(f"background: {color}; border-radius: 3px;")

    def _update_dest_hint(self, *_args) -> None:
        dest = self._dest_peer_id()
        self.dest.setToolTip(dest)
        if not dest:
            self.dest_hint.setText("选择在线联系人；也可以粘贴对方的 Peer ID")
            color = FAINT
        elif dest in self._contacts:
            self.dest_hint.setText("在线 · 消息会进入匿名队列，送达后显示已送达")
            color = MUTED
        else:
            self.dest_hint.setText("不在当前在线列表 · 对方可能离线或地址已过期")
            color = WARN
        self.dest_hint.setStyleSheet(f"color: {color}; font-size: 11.5px;")

    def _populate_dest_items(self) -> None:
        current = self._dest_peer_id()
        self.dest.blockSignals(True)
        self.dest.clear()
        selected = -1
        for index, peer_id in enumerate(self._contacts):
            self.dest.addItem(self._peer_display(peer_id), peer_id)
            self.dest.setItemData(
                index, peer_id, Qt.ItemDataRole.ToolTipRole)
            if peer_id == current:
                selected = index
        if selected >= 0:
            self.dest.setCurrentIndex(selected)
        elif current:
            # Keep a manually typed destination.
            self.dest.setCurrentText(current)
        self.dest.blockSignals(False)
        self._update_dest_hint()

    def set_peers(self, peers: list) -> None:
        self._contacts = [peer_id for peer_id, _addrs in peers]
        self._populate_dest_items()

    def _show_messages(self) -> None:
        self.message_stack.setCurrentWidget(self.messages)

    def _insert_date_divider(self, label: str) -> None:
        from PyQt6.QtCore import QSize
        divider = _DateDivider(label)
        item = QListWidgetItem()
        divider.adjustSize()
        hint = divider.sizeHint()
        # Keep the width hint modest: QListWidget stretches item widgets to the
        # viewport, while an oversized hint creates a horizontal scrollbar.
        item.setSizeHint(QSize(360, max(hint.height(), 28)))
        self.messages.addItem(item)
        self.messages.setItemWidget(item, divider)

    def _ensure_date_divider(self, day: date) -> None:
        if self._last_date == day:
            return
        self._last_date = day
        self._insert_date_divider(_date_divider_label(day))

    def _append_row(self, row: MessageRow) -> None:
        from PyQt6.QtCore import QSize
        self._ensure_date_divider(date.today())
        item = QListWidgetItem()
        self.messages.addItem(item)
        self.messages.setItemWidget(item, row)
        row.adjustSize()
        item.setSizeHint(QSize(360, 24))
        self._show_messages()
        self.messages.scrollToBottom()
        # Entrance: the bubble expands into place (geometry-only motion).
        _expand_into_list(self.messages, row, ms=220)

    def _append_history(self, entry: dict) -> None:
        """Append one entry to the JSONL history file, trimming to limit."""
        if self._history_path is None:
            return
        try:
            lines = []
            if self._history_path.exists():
                lines = self._history_path.read_text(encoding="utf-8").splitlines()
            lines.append(json.dumps(entry, ensure_ascii=False))
            lines = lines[-self.HISTORY_LIMIT:]
            self._history_path.write_text(
                "\n".join(lines) + "\n", encoding="utf-8")
        except OSError as e:
            print(f"[np4] chat history write failed: {e}", flush=True)

    def _load_history(self) -> None:
        """Render the persisted conversation on startup (most recent last)."""
        if self._history_path is None or not self._history_path.exists():
            return
        try:
            lines = self._history_path.read_text(encoding="utf-8").splitlines()
        except OSError as e:
            print(f"[np4] chat history read failed: {e}", flush=True)
            return
        loaded = 0
        for line in lines[-200:]:
            try:
                entry = json.loads(line)
            except json.JSONDecodeError:
                continue  # torn tail line: skip, next write rewrites cleanly
            mine = bool(entry.get("mine", False))
            delivered = bool(entry.get("delivered", False))
            verified_value = entry.get("verified")
            verified = None if verified_value is None else bool(verified_value)
            raw_ts = entry.get("ts", "")
            entry_day = _parse_ts_date(raw_ts)
            if entry_day is not None:
                self._ensure_date_divider(entry_day)
            entry_item, holder, bubble = _history_row(
                entry.get("content", ""), raw_ts,
                entry.get("origin", ""), mine, verified, delivered)
            self.messages.addItem(entry_item)
            self.messages.setItemWidget(entry_item, holder)
            msg_id = entry.get("msg_id", "")
            if mine and msg_id and not delivered:
                self._tracked[msg_id] = bubble
            loaded += 1
        if loaded:
            self._show_messages()
        self.messages.scrollToBottom()

    def _record(
        self,
        mine: bool,
        text: str,
        origin: str,
        msg_id: str = "",
        delivered: bool = False,
        verified: bool | None = None,
    ) -> None:
        entry = {
            "mine": mine, "content": text, "origin": origin, "ts": _now_iso(),
        }
        if mine:
            entry["delivered"] = delivered
        elif verified is not None:
            entry["verified"] = verified
        if msg_id:
            entry["msg_id"] = msg_id
        self._append_history(entry)

    def add_incoming(self, sender: str, content: str, verified: bool) -> None:
        # Sender attribution comes from the pairwise auth tag: a verified
        # message shows which contact sent it, an unverified one stays
        # anonymous and is badged so the reader treats it with suspicion.
        if verified:
            origin = f"✓ 已验证 · {self._label_for_peer(sender, 14)}"
            color = ACCENT
        else:
            origin = "⚠ 未验证来源"
            color = WARN
        bubble = Bubble(content, origin, mine=False, origin_color=color)
        self._append_row(MessageRow(bubble, mine=False))
        self._record(mine=False, text=content, origin=origin, verified=verified)

    def add_outgoing(self, text: str, msg_id: str = "") -> None:
        self._finish_send()
        origin = "我 · 已进入匿名队列"
        bubble = Bubble(text, origin, mine=True, origin_color=MUTED)
        self._append_row(MessageRow(bubble, mine=True))
        if msg_id:
            self._tracked[msg_id] = bubble
        self._record(
            mine=True, text=text, origin=origin, msg_id=msg_id, delivered=False)

    def mark_delivered(self, msg_id: str) -> None:
        """A verified receipt arrived: flip the bubble to ✓✓ and persist."""
        bubble = self._tracked.pop(msg_id, None)
        if bubble is not None:
            bubble.set_delivered(True)
        self._mark_history_delivered(msg_id)

    def _mark_history_delivered(self, msg_id: str) -> None:
        if (self._history_path is None or not msg_id
                or not self._history_path.exists()):
            return
        try:
            entries = []
            for line in self._history_path.read_text(encoding="utf-8").splitlines():
                try:
                    entry = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if entry.get("msg_id") == msg_id:
                    entry["delivered"] = True
                entries.append(entry)
            self._history_path.write_text(
                "\n".join(json.dumps(e, ensure_ascii=False) for e in entries) + "\n",
                encoding="utf-8")
        except OSError as e:
            print(f"[np4] chat history mark failed: {e}", flush=True)

    def clear_input(self, sent_text: str = "") -> None:
        # Only clear when the box still holds the message that finished
        # sending; text typed while the send was in flight must survive.
        if sent_text and self.input.toPlainText().strip() != sent_text.strip():
            return
        self.input.clear()


def _pixmap_icon(path: Path, size: int):
    from PyQt6.QtGui import QPixmap

    return QPixmap(str(path)).scaled(
        size, size,
        Qt.AspectRatioMode.KeepAspectRatio,
        Qt.TransformationMode.SmoothTransformation,
    )


class MainWindow(QMainWindow):
    def __init__(self) -> None:
        super().__init__()
        self.setWindowTitle("NP4 匿名聊天")
        self.resize(760, 720)
        self.setMinimumSize(580, 600)
        self.controller = ChatController(self)
        self._chat: ChatPage | None = None

        self.stack = QStackedWidget()
        self.connect_page = ConnectPage()
        self.stack.addWidget(self.connect_page)
        self.setCentralWidget(self.stack)

        # UI → controller
        self.connect_page.connect_requested.connect(self._on_connect_requested)

        # controller → UI
        self.controller.node_ready.connect(self._on_node_ready)
        self.controller.state_changed.connect(self._on_state)
        self.controller.message_received.connect(self._on_message)
        self.controller.peers_updated.connect(self._on_peers)
        self.controller.send_completed.connect(self._on_send_completed)
        self.controller.ack_received.connect(self._on_ack)
        self.controller.connect_failed.connect(self.connect_page.mark_failed)

        if AUTOCONNECT:
            QTimer.singleShot(350, self.connect_page._emit_connect)

    def _on_connect_requested(self, bootstrap: str, hops: int) -> None:
        self.controller.connect(bootstrap, hops)

    def _on_node_ready(self, node: dict) -> None:
        from np4_controller import default_identity_path

        identity = Path(default_identity_path())
        self._chat = ChatPage(
            node["peer_id"],
            history_path=identity.parent / (identity.name + ".chatlog"),
            aliases_path=identity.parent / (identity.name + ".aliases.json"),
        )
        # UI → controller (chat actions)
        self._chat.send_requested.connect(self.controller.send)
        self._chat.refresh_requested.connect(self.controller.refresh_peers)
        self.stack.addWidget(self._chat)
        self.stack.setCurrentWidget(self._chat)

    def _on_state(self, state: str) -> None:
        if self._chat is not None:
            self._chat.set_state(state)

    def _on_message(self, sender: str, content: str, verified: bool) -> None:
        print(f"[np4] message received from {sender} (verified={verified}): {content}", flush=True)
        if self._chat is not None:
            self._chat.add_incoming(sender, content, verified)

    def _on_peers(self, peers: list) -> None:
        if self._chat is not None:
            self._chat.set_peers(peers)

    def _on_send_completed(self, text: str, error: str, msg_id: str) -> None:
        if self._chat is None:
            return
        if error:
            self._chat.show_send_error(error)
            return
        # Echo exactly what was sent — never whatever is in the box now.
        self._chat.add_outgoing(text, msg_id=msg_id)
        self._chat.clear_input(text)

    def _on_ack(self, msg_id: str) -> None:
        if self._chat is not None and msg_id:
            self._chat.mark_delivered(msg_id)

    def closeEvent(self, event) -> None:  # noqa: N802 (Qt naming)
        self.controller.shutdown()
        super().closeEvent(event)


def _ui_excepthook(exc_type, exc, tb) -> None:
    """PyQt6 calls qFatal (abort) when a slot raises an unhandled exception —
    one bad handler would take the whole app down. Replace the hook so the
    traceback is printed and the app keeps running instead."""
    import traceback

    traceback.print_exception(exc_type, exc, tb, file=sys.stderr)


def _frozen_logging() -> None:
    """PyInstaller --windowed gives stdout/stderr a null writer: every
    diagnostic print would be lost. Redirect both to a log file next to
    the app's data so packaged builds are debuggable at all."""
    frozen = getattr(sys, "frozen", False)
    base = QStandardPaths.writableLocation(
        QStandardPaths.StandardLocation.AppDataLocation) or "/tmp"
    log_dir = Path(base)
    log_dir.mkdir(parents=True, exist_ok=True)
    (log_dir / "np4chat-boot.txt").write_text(
        f"frozen={frozen} base={base}\n", encoding="utf-8")
    if not frozen:
        return
    log_path = log_dir / "np4chat.log"
    log_file = open(log_path, "a", buffering=1, encoding="utf-8")
    sys.stdout = log_file
    sys.stderr = log_file


def main() -> int:
    sys.excepthook = _ui_excepthook
    app = QApplication(sys.argv)
    app.setApplicationVersion(APP_VERSION)
    _dark_palette(app)
    _frozen_logging()
    app.setStyleSheet(GLOBAL_QSS)
    # Unified NP4 brand icon (clients/tools/gen_icon.py) — window, taskbar
    # and dock all inherit it.
    icon_path = Path(__file__).resolve().parent / "assets" / "icon.png"
    if icon_path.exists():
        app.setWindowIcon(QIcon(str(icon_path)))
    window = MainWindow()
    window.show()
    _fade_in(window, ms=280)
    # Debug/CI hook: NP4_SCREENSHOT=<path> grabs the window then exits
    # (NP4_SCREENSHOT_DELAY_MS to wait for network choreography first).
    shot = os.environ.get("NP4_SCREENSHOT", "").strip()
    if shot:
        delay = int(os.environ.get("NP4_SCREENSHOT_DELAY_MS", "2500"))
        def _grab() -> None:
            window.grab().save(shot)
            app.quit()
        QTimer.singleShot(delay, _grab)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
