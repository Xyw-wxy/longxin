#!/usr/bin/env python3
"""Loongson AV4 security-sentinel host viewer.

Shows UVC camera preview and alarm type from board UART evidence
(115200 N81). Camera / COM can be chosen in the UI after launch.

Usage:
  py -3 sentinel_viewer.py
  py -3 sentinel_viewer.py --camera 1 --port COM5
"""
from __future__ import annotations

import argparse
import re
import sys
import threading
import time
import tkinter as tk
from dataclasses import dataclass, field
from tkinter import messagebox, ttk
from typing import Optional

import cv2
import numpy as np
import serial
from PIL import Image, ImageTk
from serial.tools import list_ports

RE_DECISION = re.compile(
    r"DECISION=(ALARM audio\+vision|WARN audio-only|WARN vision-only|CLEAR)"
)
# Live stream may insert peak= between level and samples.
RE_AUDIO = re.compile(
    r"AUDIO cpu1 level=(\d+)(?:\s+peak=(\d+))?\s+samples=(\d+)\s+hit=(\d+)"
)
# Live: class= [raw=] score= ... ink= [ctr= mean=] cnn=
RE_VISION = re.compile(
    r"VISION cpu2 class=(\d+)(?:\s+raw=(\d+))?\s+score=(-?\d+)"
    r"(?:.*?\s+alarm=(\d+))?(?:.*?\s+ink=(\d+))?"
)
# Compact host-facing line: digit + threshold flag.
RE_STATUS = re.compile(
    r"STATUS digit=(\d+)\s+audio_over=(\d+)(?:\s+level=(\d+))?(?:\s+peak=(\d+))?(?:\s+ink=(\d+))?"
)
RE_PASS = re.compile(r"SENTINEL (PASS|FAIL)")

# Host-side audio gate. Board firmware still uses mean=2000 / peak=4000;
# lower here so quieter speech/claps trip the viewer without a reflash.
AUDIO_HIT_MEAN = 500
AUDIO_HIT_PEAK = 1000


def host_audio_hit(
    level: Optional[int], peak: Optional[int], uart_hit: Optional[int]
) -> Optional[int]:
    if level is None and peak is None:
        return uart_hit
    mean_ok = level is not None and level >= AUDIO_HIT_MEAN
    peak_ok = peak is not None and peak >= AUDIO_HIT_PEAK
    return 1 if (mean_ok or peak_ok) else 0


def fuse_decision(audio_hit: Optional[int], vision_alarm: Optional[int], fallback: str) -> str:
    if audio_hit == 1 and vision_alarm == 1:
        return "ALARM"
    if audio_hit == 1:
        return "WARN_AUDIO"
    if vision_alarm == 1:
        return "WARN_VISION"
    if audio_hit == 0:
        return "CLEAR"
    return fallback


ALARM_LABELS = {
    "CLEAR": ("CLEAR / 正常", "#1b8a3a"),
    "WARN_AUDIO": ("WARN / 仅音频超阈值", "#c9a227"),
    "WARN_VISION": ("WARN / 仅识别到危险数字", "#c9a227"),
    "ALARM": ("ALARM / 数字+音量同时触发", "#c62828"),
    "UNKNOWN": ("等待板端证据…", "#546e7a"),
}


@dataclass
class SentinelState:
    decision: str = "UNKNOWN"
    phase: str = "idle"  # idle|booting|wait_boot|live|fail
    audio_level: Optional[int] = None
    audio_peak: Optional[int] = None
    audio_hit: Optional[int] = None
    vision_class: Optional[int] = None
    vision_score: Optional[int] = None
    vision_alarm: Optional[int] = None
    vision_ink: Optional[int] = None
    sentinel_pass: Optional[str] = None
    last_line: str = ""
    uart_lines: list[str] = field(default_factory=list)
    rx_bytes: int = 0
    last_rx_mono: float = 0.0
    lock: threading.Lock = field(default_factory=threading.Lock)

    def _reset_evidence(self) -> None:
        self.decision = "UNKNOWN"
        self.phase = "idle"
        self.audio_level = None
        self.audio_peak = None
        self.audio_hit = None
        self.vision_class = None
        self.vision_score = None
        self.vision_alarm = None
        self.vision_ink = None
        self.sentinel_pass = None

    def clear_log(self) -> None:
        with self.lock:
            self.uart_lines = []
            self.last_line = ""
            self.rx_bytes = 0
            self.last_rx_mono = 0.0
            self._reset_evidence()

    def push_line(self, line: str) -> None:
        line = line.strip()
        if not line:
            return
        with self.lock:
            self.last_line = line
            self.uart_lines.append(line)
            if len(self.uart_lines) > 80:
                self.uart_lines = self.uart_lines[-80:]

            if "==== SENTINEL AV4 EVIDENCE" in line:
                self._reset_evidence()
                self.phase = "booting"
            elif "AV4 releasing peers" in line or "AV4 wait BOOT" in line \
                    or "AV4 waiting BOOT" in line or "AV4 poll BOOT" in line:
                self.phase = "wait_boot"
            elif "AV4 go audio" in line or "AV4 waiting DONE" in line \
                    or "AV4 go vision" in line or "AV4 waiting VISION" in line \
                    or "AV4 vision wait" in line:
                self.phase = "wait_workers"
            elif "LIVE=continuous" in line or "LIVE=phased" in line \
                    or "LIVE STREAM" in line or "AV4 AUDIO_DONE" in line \
                    or "AV4 VISION_DONE" in line or "TIMEOUT cpu2" in line \
                    or "LIVE heartbeat" in line:
                self.phase = "live"
            elif "AV4 TIMEOUT" in line or "AV4 FAIL" in line:
                self.phase = "fail"

            m = RE_DECISION.search(line)
            if m:
                raw = m.group(1)
                if raw.startswith("ALARM"):
                    self.decision = "ALARM"
                elif raw == "WARN audio-only":
                    self.decision = "WARN_AUDIO"
                elif raw == "WARN vision-only":
                    self.decision = "WARN_VISION"
                else:
                    self.decision = "CLEAR"
                if self.phase not in ("fail",):
                    self.phase = "live"

            m = RE_AUDIO.search(line)
            if m:
                self.audio_level = int(m.group(1))
                self.audio_peak = int(m.group(2)) if m.group(2) else None
                self.audio_hit = int(m.group(4))
                if self.phase not in ("fail",):
                    self.phase = "live"

            m = RE_VISION.search(line)
            if m:
                self.vision_class = int(m.group(1))
                self.vision_score = int(m.group(3))
                if m.group(4) is not None:
                    self.vision_alarm = int(m.group(4))
                elif self.vision_class in (1, 4, 7):
                    self.vision_alarm = 1
                else:
                    self.vision_alarm = 0
                if m.group(5) is not None:
                    self.vision_ink = int(m.group(5))
                if self.phase not in ("fail",):
                    self.phase = "live"

            m = RE_STATUS.search(line)
            if m:
                self.vision_class = int(m.group(1))
                self.audio_hit = int(m.group(2))
                if m.group(3) is not None:
                    self.audio_level = int(m.group(3))
                if m.group(4) is not None:
                    self.audio_peak = int(m.group(4))
                if m.group(5) is not None:
                    self.vision_ink = int(m.group(5))
                if self.phase not in ("fail",):
                    self.phase = "live"
            m = re.search(r"\bink=(\d+)", line)
            if m and "STATUS" not in line:
                self.vision_ink = int(m.group(1))

            m = RE_PASS.search(line)
            if m:
                self.sentinel_pass = m.group(1)

    def add_rx(self, n: int) -> None:
        with self.lock:
            self.rx_bytes += n
            self.last_rx_mono = time.monotonic()

    def snapshot(self) -> dict:
        with self.lock:
            idle = (
                (time.monotonic() - self.last_rx_mono)
                if self.last_rx_mono > 0.0
                else 1e9
            )
            audio_hit = host_audio_hit(
                self.audio_level, self.audio_peak, self.audio_hit
            )
            decision = fuse_decision(audio_hit, self.vision_alarm, self.decision)
            return {
                "decision": decision,
                "phase": self.phase,
                "audio_level": self.audio_level,
                "audio_peak": self.audio_peak,
                "audio_hit": audio_hit,
                "vision_class": self.vision_class,
                "vision_score": self.vision_score,
                "vision_alarm": self.vision_alarm,
                "vision_ink": self.vision_ink,
                "sentinel_pass": self.sentinel_pass,
                "last_line": self.last_line,
                "uart_text": "\n".join(self.uart_lines[-40:]),
                "rx_bytes": self.rx_bytes,
                "rx_idle_s": idle,
            }


def open_camera(index: int, prefer_qqvga: bool = True) -> cv2.VideoCapture:
    if sys.platform.startswith("win"):
        cap = cv2.VideoCapture(index, cv2.CAP_DSHOW)
    else:
        cap = cv2.VideoCapture(index)
    if prefer_qqvga:
        cap.set(cv2.CAP_PROP_FRAME_WIDTH, 160)
        cap.set(cv2.CAP_PROP_FRAME_HEIGHT, 120)
    return cap


def list_cameras(max_index: int = 8) -> list[tuple[int, int, int]]:
    found: list[tuple[int, int, int]] = []
    for i in range(max_index):
        cap = open_camera(i, prefer_qqvga=False)
        if not cap.isOpened():
            cap.release()
            continue
        ok, _frame = cap.read()
        if not ok:
            cap.release()
            continue
        w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
        h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        found.append((i, w, h))
        cap.release()
    return found


def camera_label(idx: int, w: int, h: int) -> str:
    hint = ""
    if w <= 160 and h <= 120:
        hint = " · 板子UVC?"
    elif w >= 640:
        hint = " · 笔记本/USB摄像头?"
    return f"{idx} — {w}x{h}{hint}"


def parse_camera_choice(text: str) -> Optional[int]:
    text = (text or "").strip()
    if not text:
        return None
    head = text.split("—", 1)[0].split("-", 1)[0].strip()
    try:
        return int(head)
    except ValueError:
        return None


class UartWorker(threading.Thread):
    def __init__(self, port: str, baud: int, state: SentinelState, stop: threading.Event):
        super().__init__(daemon=True)
        self.port = port
        self.baud = baud
        self.state = state
        self.stop = stop
        self.error: Optional[str] = None

    def run(self) -> None:
        try:
            # Avoid accidental board reset via USB-UART DTR/RTS on open.
            ser = serial.Serial(
                self.port,
                self.baud,
                timeout=0.2,
                dsrdtr=False,
                rtscts=False,
            )
            ser.dtr = False
            ser.rts = False
        except Exception as exc:  # noqa: BLE001
            self.error = str(exc)
            self.state.push_line(f"[UART OPEN FAIL] {exc}")
            return
        self.state.push_line(f"[UART] opened {self.port} @ {self.baud}")
        self.state.push_line(
            "[重要] 烧完 bit 后必须点「重连串口」再按板子复位。"
            "先连串口再烧 bit 会使 USB-UART 句柄僵死，界面一直 WAIT。"
            "LIVE 固件应持续刷 AUDIO/VISION/DECISION。"
        )
        buf = b""
        idle = 0
        try:
            while not self.stop.is_set():
                try:
                    chunk = ser.read(256)
                except serial.SerialException as exc:
                    self.error = str(exc)
                    self.state.push_line(f"[UART STALE] {exc} — 请点「重连串口」")
                    break
                if not chunk:
                    idle += 1
                    if idle >= 10 and buf:
                        text = buf.decode("utf-8", errors="replace")
                        buf = b""
                        self.state.push_line(text)
                    continue
                idle = 0
                self.state.add_rx(len(chunk))
                buf += chunk.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    text = line.decode("utf-8", errors="replace")
                    self.state.push_line(text)
        finally:
            try:
                ser.close()
            except Exception:  # noqa: BLE001
                pass
            self.state.push_line("[UART] closed")


class SentinelViewerApp:
    def __init__(
        self,
        camera: Optional[int],
        port: Optional[str],
        baud: int,
        scale: int,
    ):
        self.state = SentinelState()
        self.app_stop = threading.Event()
        self.uart_stop = threading.Event()
        self.scale = max(2, scale)
        self.baud = baud
        self.cam_index: Optional[int] = None
        self.cap: Optional[cv2.VideoCapture] = None
        self.cap_lock = threading.Lock()
        self.port: Optional[str] = None
        self.uart: Optional[UartWorker] = None
        self._cam_map: dict[str, int] = {}
        self._photo = None
        self._cam_busy = False
        self._uart_auto_reopens = 0
        self._last_auto_reopen = 0.0
        self._uart_open_mono = 0.0

        self.root = tk.Tk()
        self.root.title("龙芯安全哨兵监视器 / Sentinel Viewer")
        self.root.protocol("WM_DELETE_WINDOW", self.on_close)
        self.root.geometry("1020x760")
        self.root.configure(bg="#101418")

        style = ttk.Style(self.root)
        try:
            style.theme_use("clam")
        except tk.TclError:
            pass

        # ---- device picker bar ----
        bar = tk.Frame(self.root, bg="#1a222a")
        bar.pack(fill=tk.X, padx=0, pady=0)
        inner = tk.Frame(bar, bg="#1a222a")
        inner.pack(fill=tk.X, padx=12, pady=8)

        tk.Label(
            inner, text="摄像头", font=("Microsoft YaHei UI", 10),
            fg="#eceff1", bg="#1a222a",
        ).pack(side=tk.LEFT)
        self.cam_var = tk.StringVar()
        self.cam_combo = ttk.Combobox(
            inner, textvariable=self.cam_var, width=36, state="readonly"
        )
        self.cam_combo.pack(side=tk.LEFT, padx=(6, 4))
        self.btn_cam_open = tk.Button(
            inner, text="打开", command=self.apply_camera,
            font=("Microsoft YaHei UI", 9), bg="#263238", fg="#eceff1",
            relief=tk.FLAT, padx=10,
        )
        self.btn_cam_open.pack(side=tk.LEFT, padx=2)
        self.btn_cam_close = tk.Button(
            inner, text="关闭", command=self.close_camera,
            font=("Microsoft YaHei UI", 9), bg="#263238", fg="#eceff1",
            relief=tk.FLAT, padx=10,
        )
        self.btn_cam_close.pack(side=tk.LEFT, padx=2)

        tk.Label(
            inner, text="串口", font=("Microsoft YaHei UI", 10),
            fg="#eceff1", bg="#1a222a",
        ).pack(side=tk.LEFT, padx=(16, 0))
        self.port_var = tk.StringVar()
        self.port_combo = ttk.Combobox(
            inner, textvariable=self.port_var, width=14, state="readonly"
        )
        self.port_combo.pack(side=tk.LEFT, padx=(6, 4))
        tk.Button(
            inner, text="连接", command=self.connect_uart,
            font=("Microsoft YaHei UI", 9), bg="#263238", fg="#eceff1",
            relief=tk.FLAT, padx=10,
        ).pack(side=tk.LEFT, padx=2)
        tk.Button(
            inner, text="断开", command=self.disconnect_uart,
            font=("Microsoft YaHei UI", 9), bg="#263238", fg="#eceff1",
            relief=tk.FLAT, padx=10,
        ).pack(side=tk.LEFT, padx=2)
        tk.Button(
            inner, text="重连串口", command=self.reconnect_uart,
            font=("Microsoft YaHei UI", 9), bg="#c62828", fg="#ffffff",
            relief=tk.FLAT, padx=10,
        ).pack(side=tk.LEFT, padx=2)
        tk.Button(
            inner, text="刷新设备", command=self.refresh_devices,
            font=("Microsoft YaHei UI", 9), bg="#37474f", fg="#eceff1",
            relief=tk.FLAT, padx=10,
        ).pack(side=tk.LEFT, padx=(12, 0))

        top = tk.Frame(self.root, bg="#101418")
        top.pack(fill=tk.X, padx=12, pady=10)
        self.alarm_var = tk.StringVar(value=ALARM_LABELS["UNKNOWN"][0])
        self.alarm_label = tk.Label(
            top,
            textvariable=self.alarm_var,
            font=("Microsoft YaHei UI", 22, "bold"),
            fg="#eceff1",
            bg="#546e7a",
            padx=16,
            pady=10,
        )
        self.alarm_label.pack(fill=tk.X)

        evidence = tk.Frame(self.root, bg="#101418")
        evidence.pack(fill=tk.X, padx=12, pady=(0, 6))
        self.digit_var = tk.StringVar(value="识别数字\n—")
        self.digit_label = tk.Label(
            evidence,
            textvariable=self.digit_var,
            font=("Microsoft YaHei UI", 18, "bold"),
            fg="#eceff1",
            bg="#263238",
            padx=12,
            pady=12,
            justify=tk.CENTER,
        )
        self.digit_label.pack(side=tk.LEFT, fill=tk.BOTH, expand=True, padx=(0, 6))
        self.audio_var = tk.StringVar(value="音量超阈值\n—")
        self.audio_label = tk.Label(
            evidence,
            textvariable=self.audio_var,
            font=("Microsoft YaHei UI", 18, "bold"),
            fg="#eceff1",
            bg="#263238",
            padx=12,
            pady=12,
            justify=tk.CENTER,
        )
        self.audio_label.pack(side=tk.LEFT, fill=tk.BOTH, expand=True, padx=(6, 0))

        info = tk.Frame(self.root, bg="#101418")
        info.pack(fill=tk.X, padx=12)
        self.detail_var = tk.StringVar(value="请连接串口：烧 bit → 重连串口 → 板子复位，右侧应持续刷 STATUS/AUDIO/VISION")
        tk.Label(
            info,
            textvariable=self.detail_var,
            font=("Consolas", 11),
            fg="#b0bec5",
            bg="#101418",
            anchor="w",
            justify=tk.LEFT,
        ).pack(fill=tk.X)

        body = tk.Frame(self.root, bg="#101418")
        body.pack(fill=tk.BOTH, expand=True, padx=12, pady=8)

        self.video_label = tk.Label(
            body,
            bg="#000000",
            text="未打开摄像头\n在上方下拉框选择后点「打开」",
            fg="#78909c",
            font=("Microsoft YaHei UI", 14),
            justify=tk.CENTER,
        )
        self.video_label.pack(side=tk.LEFT, fill=tk.BOTH, expand=True)

        right = tk.Frame(body, bg="#101418", width=340)
        right.pack(side=tk.RIGHT, fill=tk.Y, padx=(10, 0))
        right.pack_propagate(False)
        tk.Label(
            right,
            text="串口证据 (UART 115200)",
            font=("Microsoft YaHei UI", 11, "bold"),
            fg="#eceff1",
            bg="#101418",
            anchor="w",
        ).pack(fill=tk.X)
        self.log = tk.Text(
            right,
            width=42,
            height=30,
            bg="#0d1117",
            fg="#c9d1d9",
            insertbackground="#c9d1d9",
            font=("Consolas", 9),
            relief=tk.FLAT,
        )
        self.log.pack(fill=tk.BOTH, expand=True, pady=(6, 0))

        bottom = tk.Frame(self.root, bg="#101418")
        bottom.pack(fill=tk.X, padx=12, pady=8)
        self.status_var = tk.StringVar(value="就绪")
        tk.Label(
            bottom,
            textvariable=self.status_var,
            font=("Microsoft YaHei UI", 9),
            fg="#78909c",
            bg="#101418",
            anchor="w",
        ).pack(fill=tk.X)

        self.refresh_devices()
        if camera is not None:
            for label, idx in self._cam_map.items():
                if idx == camera:
                    self.cam_var.set(label)
                    break
            self.apply_camera()
        elif self.cam_combo["values"]:
            # Prefer QQVGA (board) if present, else first entry.
            preferred = None
            for label, idx in self._cam_map.items():
                if "板子UVC" in label:
                    preferred = label
                    break
            self.cam_var.set(preferred or self.cam_combo["values"][0])

        if port:
            self.port_var.set(port)
            self.connect_uart()

        self.root.after(30, self.tick)

    def refresh_devices(self) -> None:
        if self._cam_busy:
            return
        prev_cam = self.cam_var.get()
        prev_port = self.port_var.get()
        kept_index = self.cam_index

        # Probing other indexes while holding a device can hang DirectShow.
        # Close current camera first, then rescan, then user can reopen.
        was_open = self.cap is not None
        if was_open:
            self.close_camera(silent=True)
            self.state.push_line("[设备] 刷新前已关闭当前摄像头")

        cams = list_cameras()
        labels = []
        self._cam_map = {}
        for idx, w, h in cams:
            label = camera_label(idx, w, h)
            labels.append(label)
            self._cam_map[label] = idx
        self.cam_combo["values"] = labels
        if prev_cam in labels:
            self.cam_var.set(prev_cam)
        elif kept_index is not None:
            for label, idx in self._cam_map.items():
                if idx == kept_index:
                    self.cam_var.set(label)
                    break
            else:
                if labels:
                    self.cam_var.set(labels[0])
        elif labels:
            board = next((x for x in labels if "板子UVC" in x), None)
            self.cam_var.set(board or labels[0])
        else:
            self.cam_var.set("")

        ports = [p.device for p in list_ports.comports()]
        self.port_combo["values"] = ports
        if prev_port in ports:
            self.port_var.set(prev_port)
        elif ports and not self.port_var.get():
            self.port_var.set(ports[0])

        self.state.push_line(
            f"[设备] 摄像头 {len(labels)} 个, 串口 {len(ports)} 个"
        )
        if not labels:
            self.state.push_line("[提示] 未发现摄像头：烧 bit 并接好 UVC USB 后点「刷新设备」")
        if was_open:
            self.state.push_line("[提示] 刷新完成，请重新点「打开」")

    def _set_cam_busy(self, busy: bool) -> None:
        self._cam_busy = busy
        state = tk.DISABLED if busy else tk.NORMAL
        self.btn_cam_open.configure(state=state)
        self.btn_cam_close.configure(state=state)

    def close_camera(self, silent: bool = False) -> None:
        with self.cap_lock:
            old = self.cap
            self.cap = None
            self.cam_index = None
        if old is not None:
            try:
                old.release()
            except Exception:  # noqa: BLE001
                pass
            # Give DirectShow a moment to free the device.
            self.root.update_idletasks()
        self._photo = None
        self.video_label.configure(
            image="",
            text="摄像头已关闭\n选择设备后点「打开」",
        )
        if not silent:
            self.state.push_line("[CAM] closed")

    def apply_camera(self) -> None:
        if self._cam_busy:
            return
        idx = self._cam_map.get(self.cam_var.get())
        if idx is None:
            idx = parse_camera_choice(self.cam_var.get())
        if idx is None:
            messagebox.showwarning("摄像头", "请先选择摄像头")
            return

        self._set_cam_busy(True)
        self.status_var.set(f"正在打开摄像头 #{idx}…")
        # MUST release first — reopening the same DSHOW device while held freezes.
        self.close_camera(silent=True)

        def worker() -> None:
            err = None
            new_cap = None
            w = h = 0
            try:
                new_cap = open_camera(idx, prefer_qqvga=True)
                if not new_cap.isOpened():
                    new_cap.release()
                    new_cap = None
                    err = f"无法打开摄像头 #{idx}"
                else:
                    ok, frame = new_cap.read()
                    if not ok or frame is None:
                        new_cap.release()
                        new_cap = None
                        err = f"摄像头 #{idx} 打不开画面"
                    else:
                        w = int(new_cap.get(cv2.CAP_PROP_FRAME_WIDTH))
                        h = int(new_cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
            except Exception as exc:  # noqa: BLE001
                err = str(exc)
                if new_cap is not None:
                    try:
                        new_cap.release()
                    except Exception:  # noqa: BLE001
                        pass
                    new_cap = None

            def done() -> None:
                if err:
                    self.state.push_line(f"[CAM] {err}")
                    messagebox.showerror("摄像头", err)
                else:
                    with self.cap_lock:
                        self.cap = new_cap
                        self.cam_index = idx
                    self.video_label.configure(text="")
                    self.state.push_line(f"[CAM] opened #{idx} {w}x{h}")
                self._set_cam_busy(False)

            self.root.after(0, done)

        threading.Thread(target=worker, daemon=True).start()

    def disconnect_uart(self) -> None:
        self.uart_stop.set()
        if self.uart is not None and self.uart.is_alive():
            self.uart.join(timeout=1.0)
        self.uart = None
        self.port = None

    def connect_uart(self) -> None:
        port = (self.port_var.get() or "").strip()
        if not port:
            messagebox.showwarning("串口", "请先选择串口（没有的话先插 USB-UART 再刷新）")
            return
        self.disconnect_uart()
        self.uart_stop = threading.Event()
        self.port = port
        self._uart_open_mono = time.monotonic()
        self.uart = UartWorker(port, self.baud, self.state, self.uart_stop)
        self.uart.start()

    def reconnect_uart(self) -> None:
        """Burning a bit while UART is open often freezes the COM handle."""
        port = (self.port_var.get() or self.port or "").strip()
        if not port:
            messagebox.showwarning("串口", "请先选择串口")
            return
        self.port_var.set(port)
        self.state.clear_log()
        self.state.push_line("[UART] 重连中…（烧 bit 后请再按板子复位）")
        self.connect_uart()

    def draw_hud(self, frame: np.ndarray, snap: dict) -> np.ndarray:
        h, w = frame.shape[:2]
        out = cv2.resize(
            frame,
            (w * self.scale, h * self.scale),
            interpolation=cv2.INTER_NEAREST,
        )
        decision = snap["decision"]
        # Host-side HUD only (board UVC has no colored ROI box).
        if decision == "ALARM":
            cv2.rectangle(out, (0, 0), (out.shape[1] - 1, out.shape[0] - 1),
                          (40, 40, 220), 3)
        elif decision.startswith("WARN"):
            cv2.rectangle(out, (0, 0), (out.shape[1] - 1, 14), (40, 180, 220), -1)

        if decision != "UNKNOWN":
            label = {
                "ALARM": "ALARM",
                "WARN_AUDIO": "WARN AUDIO",
                "WARN_VISION": "WARN VISION",
                "CLEAR": "CLEAR",
            }.get(decision, decision)
            cv2.putText(
                out, label, (8, 24), cv2.FONT_HERSHEY_SIMPLEX, 0.7,
                (255, 255, 255), 2, cv2.LINE_AA,
            )
        # Host guide: board CNN maps nearly-full 140x112 → 28x28.
        s = self.scale
        cv2.rectangle(
            out, (0, 0), (140 * s - 1, 112 * s - 1),
            (220, 220, 220), 1,
        )

        cls = snap["vision_class"]
        hit = snap["audio_hit"]
        y = out.shape[0] - 12
        if cls is not None:
            if cls >= 10:
                cv2.putText(
                    out, "no digit", (8, y),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.55, (180, 180, 180), 2,
                    cv2.LINE_AA,
                )
            else:
                danger = cls in (1, 4, 7)
                cv2.putText(
                    out, f"digit={cls}", (8, y),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.55,
                    (80, 80, 255) if danger else (240, 240, 240), 2, cv2.LINE_AA,
                )
        if hit is not None:
            cv2.putText(
                out, f"audio={'OVER' if hit else 'ok'}", (140, y),
                cv2.FONT_HERSHEY_SIMPLEX, 0.55,
                (40, 40, 220) if hit else (80, 200, 80), 2, cv2.LINE_AA,
            )
        return out

    def tick(self) -> None:
        if self.app_stop.is_set():
            return

        frame = None
        with self.cap_lock:
            cap = self.cap
            idx = self.cam_index
            if cap is not None:
                ok, frame = cap.read()
                if not ok:
                    frame = None

        snap = self.state.snapshot()
        if frame is not None:
            hud = self.draw_hud(frame, snap)
            rgb = cv2.cvtColor(hud, cv2.COLOR_BGR2RGB)
            img = Image.fromarray(rgb)
            self._photo = ImageTk.PhotoImage(image=img)
            self.video_label.configure(image=self._photo)

        text, color = ALARM_LABELS.get(snap["decision"], ALARM_LABELS["UNKNOWN"])
        idle = float(snap.get("rx_idle_s") or 1e9)
        open_age = (
            (time.monotonic() - self._uart_open_mono)
            if self._uart_open_mono > 0.0
            else 0.0
        )
        stale = False
        if self.port and snap["rx_bytes"] > 0 and idle > 3.0:
            stale = True  # had data, then went silent (typical after re-burn)
        elif self.port and snap["rx_bytes"] == 0 and open_age > 8.0:
            stale = True  # opened but never got a byte
        if snap["decision"] == "UNKNOWN":
            phase = snap.get("phase") or "idle"
            if stale:
                text = "串口无新数据 — 点「重连串口」再按板子复位"
                color = "#c62828"
                now = time.monotonic()
                if (
                    self._uart_auto_reopens < 2
                    and (now - self._last_auto_reopen) > 6.0
                ):
                    self._uart_auto_reopens += 1
                    self._last_auto_reopen = now
                    self.state.push_line(
                        f"[UART] 无新数据，自动重连 ({self._uart_auto_reopens}/2)"
                    )
                    self.root.after(50, self.reconnect_uart)
            elif phase == "wait_boot":
                text = "板端卡在释放从核/等 BOOT… 请点「重连串口」→复位"
                color = "#c9a227"
            elif phase == "wait_workers":
                text = "BOOT 已过，正在等 AUDIO/VISION DONE…"
                color = "#c9a227"
            elif phase == "booting":
                text = "板端已启动，等待 AUDIO/VISION 证据…"
                color = "#c9a227"
            elif phase == "fail":
                text = "板端 TIMEOUT/FAIL — 看右侧 UART"
                color = "#c62828"
            elif phase == "live":
                text = "LIVE 中，等待下一帧 DECISION…"
                color = "#546e7a"
        elif snap["rx_bytes"] > 0 and idle < 2.0:
            self._uart_auto_reopens = 0
        if snap["sentinel_pass"]:
            text = f"{text}  |  SENTINEL {snap['sentinel_pass']}"
        self.alarm_var.set(text)
        self.alarm_label.configure(bg=color)

        cls = snap["vision_class"]
        hit = snap["audio_hit"]
        if cls is None:
            self.digit_var.set("识别数字\n等待 UART…")
            self.digit_label.configure(bg="#263238", fg="#90a4ae")
        elif cls >= 10 or cls < 0:
            ink = snap.get("vision_ink")
            self.digit_var.set(
                f"未识别到数字\n把数字放进画面框内 ink={ink}"
            )
            self.digit_label.configure(bg="#455a64", fg="#eceff1")
        else:
            danger = cls in (1, 4, 7)
            ink = snap.get("vision_ink")
            tag = "危险数字(1/4/7)" if danger else "普通数字"
            self.digit_var.set(f"识别数字  {cls}\n{tag} ink={ink}")
            self.digit_label.configure(
                bg="#c62828" if danger else "#1b8a3a",
                fg="#ffffff",
            )
        if hit is None:
            self.audio_var.set("音量超阈值\n等待 UART…")
            self.audio_label.configure(bg="#263238", fg="#90a4ae")
        elif hit:
            lvl = snap["audio_level"]
            pk = snap["audio_peak"]
            self.audio_var.set(f"音量超阈值  是\nlevel={lvl} peak={pk}")
            self.audio_label.configure(bg="#c62828", fg="#ffffff")
        else:
            lvl = snap["audio_level"]
            pk = snap["audio_peak"]
            self.audio_var.set(f"音量超阈值  否\nlevel={lvl} peak={pk}")
            self.audio_label.configure(bg="#1b8a3a", fg="#ffffff")

        self.detail_var.set(
            "   ".join(
                [
                    f"cam=#{idx}",
                    f"digit={cls}",
                    f"audio_over={hit}",
                    f"level={snap['audio_level']}",
                    f"peak={snap['audio_peak']}",
                    f"score={snap['vision_score']}",
                    f"vision_alarm={snap['vision_alarm']}",
                    f"rx_idle={idle:.1f}s",
                ]
            )
        )

        uart_text = snap["uart_text"]
        current = self.log.get("1.0", tk.END).rstrip("\n")
        if uart_text != current:
            self.log.delete("1.0", tk.END)
            self.log.insert(tk.END, uart_text)
            self.log.see(tk.END)

        if self.uart and self.uart.error:
            uart_status = f"串口错误: {self.uart.error}"
        elif self.port:
            uart_status = f"串口 {self.port} @ {self.baud} | RX={snap['rx_bytes']}B"
        else:
            uart_status = "串口未连接"
        cam_status = f"摄像头 #{idx}" if idx is not None else "摄像头未打开"
        if self.port and snap["rx_bytes"] == 0 and snap["decision"] == "UNKNOWN":
            self.status_var.set(
                f"{cam_status} | {uart_status} | 无数据：烧完 bit 后重连串口并按复位"
            )
        elif self.port and snap["decision"] == "UNKNOWN" and snap.get("phase") == "wait_boot":
            self.status_var.set(
                f"{cam_status} | {uart_status} | 卡在 BOOT：断开串口重连后按复位"
            )
        else:
            self.status_var.set(f"{cam_status} | {uart_status}")

        self.root.after(30, self.tick)

    def on_close(self) -> None:
        self.app_stop.set()
        self.disconnect_uart()
        self.close_camera(silent=True)
        self.root.destroy()

    def run(self) -> None:
        self.root.mainloop()


def main() -> int:
    ap = argparse.ArgumentParser(description="安全哨兵 UVC+UART 监视器")
    ap.add_argument("--camera", type=int, default=None, help="启动时预选摄像头索引")
    ap.add_argument("--port", default=None, help="启动时预选串口，如 COM5")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--scale", type=int, default=4, help="画面放大倍数")
    ap.add_argument("--list", action="store_true", help="列出设备后退出")
    args = ap.parse_args()

    if args.list:
        print("=== 串口 COM ===")
        ports = list(list_ports.comports())
        if not ports:
            print("(无)")
        for p in ports:
            print(f"  {p.device:8}  {p.description}")
        print()
        print("=== 摄像头索引 ===")
        cams = list_cameras()
        if not cams:
            print("(无)")
        for idx, w, h in cams:
            print(f"  {camera_label(idx, w, h)}")
        return 0

    app = SentinelViewerApp(args.camera, args.port, args.baud, args.scale)
    app.run()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
