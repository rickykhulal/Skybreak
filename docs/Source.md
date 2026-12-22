# Skybreak • Complete source by work package

Paths start at the extracted Skybreak project root. Each listing contains one whole file. The project includes the binaries, media and licenses listed in [Assets](Assets.md). For setup and controls see the [Windows guide](../README.md).

## WP1 • Hands

### Skybreak/gesture/config.json

````json
{
  "camera": 0,
  "width": 640,
  "height": 480,
  "fps": 30,
  "ports": {"control": 5005, "preview": 5006, "command": 5007},
  "preview_fps": 15,
  "primary": "auto",
  "second_hand": true,
  "min_detection": 0.55,
  "min_presence": 0.52,
  "min_tracking": 0.55,
  "min_luma": 48,
  "calibration_s": 3.0,
  "steady_distance": 0.045,
  "steady_degrees": 12.0,
  "lost_s": 1.5,
  "max_age_ms": 180,
  "smoothing": 0.62,
  "dead_zone": 0.10,
  "sensitivity": {"roll": 1.0, "pitch": 1.0, "yaw": 1.0},
  "range": {"tilt": 36.0, "vertical": 0.20, "horizontal": 0.25},
  "axes": {"tilt": "roll", "vertical": "pitch", "horizontal": "yaw"},
  "pinch_ratio": 0.34,
  "push_ratio": 1.36,
  "swipe_width": 0.16,
  "swipe_window_s": 0.30,
  "swipe_cooldown_s": 0.60,
  "dwell_ms": 30,
  "primary_map": {
    "open": "throttle_up", "fist": "throttle_down", "pinch": "gun",
    "peace": "missile", "thumbs_up": "gear", "push": "boost", "neutral": ""
  },
  "secondary_map": {
    "open": "flare", "fist": "lock", "swipe_left": "prev", "swipe_right": "next",
    "pinch": "", "peace": "", "thumbs_up": "", "neutral": ""
  }
}
````

### Skybreak/gesture/controls.py

````python
"""Deterministic hand geometry and state, independent of OpenCV and MediaPipe."""
from collections import deque
from dataclasses import dataclass
import json
from math import atan2, copysign, degrees, dist, hypot, isfinite
from pathlib import Path
from statistics import fmean

ROOT = Path(__file__).resolve().parent
AXES = ("roll", "pitch", "yaw")
OUTPUTS = {"", "gun", "missile", "gear", "boost", "flare", "lock", "prev", "next",
           "throttle_up", "throttle_down"}


def load_config(path=ROOT / "config.json"):
    c = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    bounds = {
        "camera": (0, 255), "width": (160, 4096), "height": (120, 2160), "fps": (30, 60),
        "preview_fps": (0, 60), "min_luma": (0, 255), "calibration_s": (0.1, 30),
        "steady_distance": (0.001, 1), "steady_degrees": (1, 180), "lost_s": (0.1, 10),
        "max_age_ms": (40, 1000), "smoothing": (0.01, 1), "dead_zone": (0, 0.95),
        "pinch_ratio": (0.05, 1), "push_ratio": (1.05, 3), "swipe_width": (0.01, 1),
        "swipe_window_s": (0.05, 2), "swipe_cooldown_s": (0.1, 5), "dwell_ms": (0, 1000),
        "min_detection": (0, 1), "min_tracking": (0, 1), "min_presence": (0, 1),
    }
    for key, (low, high) in bounds.items():
        if not low <= c[key] <= high:
            raise ValueError(f"{key} must be between {low} and {high}")
    for key in ("camera", "width", "height", "fps", "preview_fps"):
        if type(c[key]) is not int:
            raise ValueError(f"{key} must be a whole number")
    ports = [c["ports"][key] for key in ("control", "preview", "command")]
    if len(set(ports)) != 3 or not all(type(p) is int and 0 < p <= 65535 for p in ports):
        raise ValueError("Use three distinct UDP ports from 1 through 65535")
    if c["primary"] not in ("auto", "Left", "Right") or type(c["second_hand"]) is not bool:
        raise ValueError('Use "auto", "Left" or "Right" and a boolean second_hand')
    for key in ("primary_map", "secondary_map"):
        if not set(c[key].values()) <= OUTPUTS:
            raise ValueError(f"Unknown output in {key}")
    for key in ("tilt", "vertical", "horizontal"):
        if c["axes"][key].removeprefix("-") not in (*AXES, "") or not 0 < c["range"][key] <= 360:
            raise ValueError(f"Invalid binding or range for {key}")
    if not all(0 <= c["sensitivity"][key] <= 5 for key in AXES):
        raise ValueError("Set axis sensitivity between 0 and 5")
    return c


def clamp(x, low=0.0, high=1.0):
    return min(high, max(low, x))


def delta(angle, origin):
    return (angle - origin + 180) % 360 - 180


@dataclass(frozen=True)
class Hand:
    # Normalized image landmarks, with z in units of image width.
    points: tuple
    side: str
    score: float
    aspect: float

    def valid(self):
        return (len(self.points) == 21 and self.side in ("Left", "Right")
                and isfinite(self.score) and 0 < self.aspect < 10
                and all(len(p) == 3 and all(isfinite(n) for n in p) for p in self.points)
                and self.measure()[3] > 0.025)

    def measure(self):
        # Palm centres are less sensitive to finger articulation than fingertips.
        p = self.points
        x = fmean(p[i][0] for i in (0, 5, 9, 13, 17))
        y = fmean(p[i][1] for i in (0, 5, 9, 13, 17))
        vx = (p[9][0] - p[0][0]) * self.aspect
        vy = p[0][1] - p[9][1]
        span = hypot((p[5][0] - p[17][0]) * self.aspect, p[5][1] - p[17][1])
        return x, y, degrees(atan2(vx, vy)), (hypot(vx, vy) + span) * 0.5


def classify(hand, pinch_ratio):
    """Return pose and a bounded geometric confidence estimate, not a probability."""
    p = [(x * hand.aspect, y, z * hand.aspect) for x, y, z in hand.points]
    scale = max(1e-6, (dist(p[0], p[9]) + dist(p[5], p[17])) * 0.5)
    extended = []
    for m in (5, 9, 13, 17):
        pip, tip = m + 1, m + 3
        path = dist(p[m], p[pip]) + dist(p[pip], p[tip])
        straight = dist(p[m], p[tip]) / max(path, 1e-6)
        reach = (dist(p[0], p[tip]) - dist(p[0], p[pip])) / scale
        extended.append(straight > 0.87 and reach > 0.095)
    index, middle, ring, little = extended
    thumb = dist(p[4], p[9]) > 0.72 * scale and dist(p[4], p[5]) > 0.46 * scale
    separation = dist(p[4], p[8]) / scale
    raised = (p[2][1] - p[4][1] > 0.34 * scale and
              min(p[i][1] for i in (5, 9, 13, 17)) - p[4][1] > 0.22 * scale)
    certainty = 1.0
    if not any(extended) and raised:
        gesture = "thumbs_up"
    elif separation < pinch_ratio and (any(extended) or dist(p[8], p[0]) > 1.19 * scale):
        gesture = "pinch"
        certainty = 1.0 - 0.25 * separation / pinch_ratio
    elif index and middle and not ring and not little:
        gesture = "peace"
    elif all(extended) and thumb:
        gesture = "open"
    elif not any(extended):
        gesture = "fist"
    else:
        gesture = "neutral"
        certainty = 0.85
    return gesture, clamp(hand.score) * certainty


class Controller:
    def __init__(self, config):
        self.c = config
        self.reset()

    def reset(self):
        self.side = None if self.c["primary"] == "auto" else self.c["primary"]
        self.samples = []
        self.neutral = None
        self.last_seen = None
        self.progress = 0.0
        self.release()

    def release(self):
        self.filtered = dict.fromkeys(AXES, 0.0)
        self.history = deque()
        self.cooldown = 0.0
        self.swiped = ""
        self.dwell = {}
        self.push = False

    def blank(self, status, light=True):
        return dict(status=status, cal=round(self.progress, 3), gesture="none", confidence=0.0,
                    light=bool(light), roll=0.0, pitch=0.0, yaw=0.0, throttle=0.0, actions=[])

    def missing(self, now, light=True):
        self.release()
        if self.neutral is None:
            self.progress = 0.0
            self.samples.clear()
            if self.c["primary"] == "auto":
                self.side = None
            return self.blank("calibrating", light)
        lost = now - self.last_seen >= self.c["lost_s"]
        return self.blank("lost" if lost else "missing", light)

    def calibrate(self, now, measurement):
        x, y, tilt, scale = measurement
        if self.samples:
            t0, x0, y0, a0, s0 = self.samples[0]
            if (dist((x0, y0), (x, y)) > self.c["steady_distance"]
                    or abs(delta(tilt, a0)) > self.c["steady_degrees"]
                    or abs(scale / s0 - 1) > 0.22 or now - self.samples[-1][0] > 0.25):
                self.samples.clear()
            else:
                tilt = a0 + delta(tilt, a0)
        self.samples.append((now, x, y, tilt, scale))
        self.progress = clamp((now - self.samples[0][0]) / self.c["calibration_s"])
        if self.progress >= 1:
            self.neutral = tuple(fmean(row[i] for row in self.samples) for i in range(1, 5))
            self.samples.clear()

    def axes(self, x, y, tilt, scale):
        nx, ny, nt, ns = self.neutral
        axes = dict.fromkeys(AXES, 0.0)
        for channel, value in (("tilt", delta(tilt, nt)), ("vertical", ny - y), ("horizontal", x - nx)):
            binding = self.c["axes"][channel]
            dest = binding.removeprefix("-")
            if not dest:
                continue
            v = value * (-1 if binding.startswith("-") else 1) / self.c["range"][channel]
            dz = self.c["dead_zone"]
            axes[dest] += copysign(clamp((abs(v) - dz) / (1 - dz)), v)
        for axis in AXES:
            value = clamp(axes[axis] * self.c["sensitivity"][axis], -1, 1)
            self.filtered[axis] += self.c["smoothing"] * (value - self.filtered[axis])
        # Hysteresis prevents boost flicker around the threshold.
        threshold = self.c["push_ratio"]
        self.push = scale / ns > (1 + (threshold - 1) * 0.70 if self.push else threshold)
        return {axis: round(v, 4) for axis, v in self.filtered.items()}

    def stable(self, source, gesture, now):
        if source not in self.dwell or self.dwell[source][0] != gesture:
            self.dwell[source] = gesture, now
        return (now - self.dwell[source][1]) * 1000 >= self.c["dwell_ms"]

    def secondary(self, hand, now):
        if hand is None:
            self.history.clear()
            self.dwell.pop("secondary", None)
            self.swiped = ""
            return ""
        x = hand.measure()[0]
        while self.history and self.history[0][0] < now - self.c["swipe_window_s"]:
            self.history.popleft()
        if now < self.cooldown:
            return self.swiped if self.cooldown - now > self.c["swipe_cooldown_s"] - 0.12 else ""
        self.history.append((now, x))
        dx = x - self.history[0][1]
        if abs(dx) >= self.c["swipe_width"]:
            self.swiped = "swipe_right" if dx > 0 else "swipe_left"
            self.history.clear()
            self.cooldown = now + self.c["swipe_cooldown_s"]
            return self.swiped
        pose = classify(hand, self.c["pinch_ratio"])[0]
        return pose if self.stable("secondary", pose, now) else ""

    def update(self, hands, now, light=True):
        hands = sorted((h for h in hands if h.valid()), key=lambda h: h.score, reverse=True)
        if self.side is None and hands:
            self.side = hands[0].side
        # Do not silently promote the remaining secondary hand to pilot.
        primary = next((h for h in hands if h.side == self.side), None)
        if primary is None:
            return self.missing(now, light)
        self.last_seen = now
        measurement = primary.measure()
        if self.neutral is None:
            self.calibrate(now, measurement)
            if self.neutral is None:
                return self.blank("calibrating", light)
        packet = self.blank("tracking", light)
        packet.update(self.axes(*measurement))
        gesture, confidence = classify(primary, self.c["pinch_ratio"])
        packet.update(gesture="boost" if self.push else gesture, confidence=round(confidence, 3))
        signals = []
        if self.stable("primary", gesture, now):
            signals.append(self.c["primary_map"].get(gesture, ""))
        if self.push:
            signals.append(self.c["primary_map"].get("push", ""))
        if self.c["second_hand"]:
            other = next((h for h in hands if h.side != self.side), None)
            second = self.secondary(other, now)
            signals.append(self.c["secondary_map"].get(second, ""))
        for signal in signals:
            if signal == "throttle_up":
                packet["throttle"] += 1.0
            elif signal == "throttle_down":
                packet["throttle"] -= 1.0
            elif signal and signal not in packet["actions"]:
                packet["actions"].append(signal)
        packet["throttle"] = clamp(packet["throttle"], -1, 1)
        return packet
````

### Skybreak/gesture/server.py

````python
"""Skybreak's local MediaPipe hand tracker. Run from any working directory."""
import argparse
from hashlib import sha256
import json
import logging
from logging.handlers import RotatingFileHandler
import os
from pathlib import Path
import socket
import sys
from threading import Event, Thread
from time import monotonic, sleep, time_ns

import cv2
import numpy as np

from controls import AXES, ROOT, Controller, Hand, load_config
from synthetic import demo

HOST = "127.0.0.1"
MODEL_SHA = "fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1"
WINDOW = "SKYBREAK  /  Hand link"
LOG = logging.getLogger("skybreak.gesture")
EDGES = ((0, 1, 2, 3, 4), (0, 5, 6, 7, 8), (5, 9, 10, 11, 12),
         (9, 13, 14, 15, 16), (13, 17, 18, 19, 20), (17, 0))


def log_setup():
    handlers = [logging.StreamHandler()]
    try:
        root = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "Skybreak"
        root.mkdir(parents=True, exist_ok=True)
        handlers.append(RotatingFileHandler(root / "tracker.log", maxBytes=512000,
                                            backupCount=2, encoding="utf-8"))
    except OSError:
        print("File logging unavailable. Using terminal output.", file=sys.stderr)
    logging.basicConfig(handlers=handlers, level=logging.INFO,
                        format="%(asctime)s %(levelname)s %(message)s")


class Detector:
    def __init__(self, cfg):
        import mediapipe as mp
        model = (ROOT / "hand_landmarker.task").read_bytes()
        if sha256(model).hexdigest() != MODEL_SHA:
            raise ValueError("Unexpected model checksum. Run tools/setup_tracker.ps1 again.")
        self.mp = mp
        self.last_ms = -1
        options = mp.tasks.vision.HandLandmarkerOptions(
            base_options=mp.tasks.BaseOptions(model_asset_buffer=model),
            running_mode=mp.tasks.vision.RunningMode.VIDEO,
            num_hands=2 if cfg["second_hand"] else 1,
            min_hand_detection_confidence=cfg["min_detection"],
            min_hand_presence_confidence=cfg["min_presence"],
            min_tracking_confidence=cfg["min_tracking"])
        self.model = mp.tasks.vision.HandLandmarker.create_from_options(options)

    def detect(self, frame, timestamp):
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        image = self.mp.Image(image_format=self.mp.ImageFormat.SRGB, data=rgb)
        self.last_ms = max(self.last_ms + 1, int(timestamp * 1000))
        result = self.model.detect_for_video(image, self.last_ms)
        return [Hand(tuple((p.x, p.y, p.z) for p in points), hand[0].category_name,
                     hand[0].score, rgb.shape[1] / rgb.shape[0])
                for points, hand in zip(result.hand_landmarks, result.handedness) if hand]

    def close(self):
        self.model.close()


class Camera(Thread):
    """Capture on a separate thread so stalled drivers cannot freeze the link."""
    def __init__(self, cfg):
        super().__init__(name="Capture", daemon=True)
        self.cfg = cfg
        self.stop = Event()
        # Replace the entire tuple at once. Never mutate published images.
        self.latest = None

    def run(self):
        cfg = self.cfg
        while not self.stop.is_set():
            cap = None
            try:
                if os.name == "nt":
                    cap = cv2.VideoCapture(cfg["camera"], cv2.CAP_DSHOW)
                if cap is None or not cap.isOpened():
                    if cap is not None:
                        cap.release()
                    cap = cv2.VideoCapture(cfg["camera"])
                if not cap.isOpened():
                    raise RuntimeError(f"Camera {cfg['camera']} unavailable")
                cap.set(cv2.CAP_PROP_FRAME_WIDTH, cfg["width"])
                cap.set(cv2.CAP_PROP_FRAME_HEIGHT, cfg["height"])
                cap.set(cv2.CAP_PROP_FPS, cfg["fps"])
                cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
                while not self.stop.is_set():
                    ok, frame = cap.read()
                    if not ok or frame is None:
                        raise RuntimeError("Camera stopped sending frames")
                    self.latest = (monotonic(), time_ns() // 1_000_000, cv2.flip(frame, 1))
            except (RuntimeError, cv2.error, OSError) as exc:
                LOG.warning("%s. Retrying in three seconds.", exc)
            finally:
                self.latest = None
                if cap is not None:
                    cap.release()
            self.stop.wait(3.0)


class Link:
    def __init__(self, cfg):
        self.ports = cfg["ports"]
        self.tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.tx.setblocking(False)
        self.rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            self.rx.bind((HOST, self.ports["command"]))
        except OSError:
            self.close()
            raise
        self.rx.setblocking(False)
        self.seq = 0
        self.warned = False

    def recalibrate(self):
        requested = False
        for _ in range(8):
            try:
                payload, source = self.rx.recvfrom(64)
            except OSError:
                break
            if source[0] == HOST and payload == b"CALIBRATE":
                requested = True
        return requested

    def send(self, key, payload):
        try:
            self.tx.sendto(payload, (HOST, self.ports[key]))
        except OSError as exc:
            if not self.warned:
                LOG.warning("Dropped a %s packet (%s). Link will continue.", key, exc)
                self.warned = True

    def control(self, packet, stamp):
        self.seq += 1
        msg = dict(packet, v=1, t_ms=stamp, seq=self.seq)
        self.send("control", json.dumps(msg, allow_nan=False, separators=(",", ":")).encode())

    def preview(self, frame):
        small = cv2.resize(frame, (320, 240), interpolation=cv2.INTER_AREA)
        ok, encoded = cv2.imencode(".jpg", small, [cv2.IMWRITE_JPEG_QUALITY, 72])
        if ok and encoded.nbytes < 60 * 1024:
            self.send("preview", encoded.tobytes())

    def close(self):
        self.rx.close()
        self.tx.close()


def draw_view(frame, hands, primary, packet, fps, demo_mode):
    canvas = (np.full((360, 480, 3), (30, 25, 18), np.uint8) if frame is None
              else cv2.resize(frame, (480, 360), interpolation=cv2.INTER_AREA))
    ink, mint, gold, white = (32, 25, 16), (168, 241, 69), (72, 185, 255), (250, 247, 237)
    for hand in hands:
        color = mint if hand.side == primary else gold
        coords = [(round(x * 480), round(y * 360)) for x, y, _ in hand.points]
        for chain in EDGES:
            cv2.polylines(canvas, [np.asarray([coords[i] for i in chain], dtype=np.int32)],
                          False, color, 2, cv2.LINE_AA)
        for coord in coords:
            cv2.circle(canvas, coord, 4, ink, -1, cv2.LINE_AA)
            cv2.circle(canvas, coord, 2, white, -1, cv2.LINE_AA)

    def label(x, y, value, color=white, size=0.47):
        cv2.putText(canvas, value, (x, y), cv2.FONT_HERSHEY_SIMPLEX, size, color, 1, cv2.LINE_AA)

    status = packet["status"]
    cv2.rectangle(canvas, (0, 0), (480, 32), ink, -1)
    cv2.rectangle(canvas, (0, 308), (480, 360), ink, -1)
    label(12, 21, "SIMULATION" if demo_mode else "SKYBREAK", mint)
    label(150, 21, status.upper().replace("_", " "), mint if status == "tracking" else gold)
    label(370, 21, f"{fps:4.1f} FPS")
    if status == "tracking":
        label(12, 329, f"{primary.upper()}   {packet['gesture'].upper()}   {packet['confidence']:.0%}", mint)
        label(320, 329, " ".join(packet["actions"]).upper(), gold)
    elif status == "calibrating":
        text = "HOLD STILL" if primary and hands else "SHOW YOUR PILOT HAND"
        label(12, 329, f"{text}    {packet['cal']:.0%}", gold)
        cv2.rectangle(canvas, (0, 304), (round(479 * packet["cal"]), 307), mint, -1)
    elif status in ("missing", "lost"):
        label(12, 329, f"RETURN YOUR {primary.upper()} HAND", gold)
    else:
        label(12, 329, "KEYBOARD AVAILABLE  /  CHECK TRACKER LOG", gold)
    if not packet["light"]:
        cv2.rectangle(canvas, (0, 34), (118, 58), ink, -1)
        label(12, 51, "LOW LIGHT", gold)
    label(12, 349, "R   Recalibrate      Q   Close", white, 0.42)
    label(271, 349, "  ".join(f"{k[0].upper()}{packet[k]:+.2f}" for k in AXES), mint, 0.42)
    return canvas


def show_window(cfg):
    cv2.namedWindow(WINDOW, cv2.WINDOW_AUTOSIZE)
    for name in AXES:
        def change(value, key=name):
            cfg["sensitivity"][key] = value / 100
        cv2.createTrackbar(name.title(), WINDOW, round(cfg["sensitivity"][name] * 100), 500, change)


def serve(cfg, args):
    link = Link(cfg)
    state = Controller(cfg)
    camera = detector = None
    visible = not args.no_window
    failed = False
    if args.no_preview:
        cfg["preview_fps"] = 0
    try:
        if not (args.demo or args.no_camera):
            try:
                detector = Detector(cfg)
                camera = Camera(cfg)
                camera.start()
            except Exception:
                LOG.exception("Could not start MediaPipe. Keyboard is available.")
                failed = True
        if visible:
            try:
                show_window(cfg)
            except cv2.error:
                LOG.warning("Debug view unavailable. Continuing without a window.")
                visible = False
        period = 1 / cfg["fps"]
        started = next_frame = last_rate = origin = monotonic()
        next_preview = fps = count = 0
        previous_status = last_image = None
        packet = state.blank("no_camera")
        stamp = time_ns() // 1_000_000
        while True:
            now = monotonic()
            if args.seconds and now - started >= args.seconds:
                break
            if link.recalibrate():
                state.reset()
                last_image = None
                origin = now
            frame = None
            hands = []
            latest = camera.latest if camera else None
            if args.demo:
                hands = demo(now - origin, cfg)
                packet = state.update(hands, now)
                stamp = time_ns() // 1_000_000
                count += 1
            elif latest is not None and (now - latest[0]) * 1000 <= cfg["max_age_ms"]:
                captured, stamp, frame = latest
                if last_image != captured:
                    last_image = captured
                    try:
                        hands = detector.detect(frame, captured)
                        light = cv2.mean(cv2.cvtColor(frame[::8, ::8], cv2.COLOR_BGR2GRAY))[0]
                        if (monotonic() - captured) * 1000 <= cfg["max_age_ms"]:
                            packet = state.update(hands, captured, light >= cfg["min_luma"])
                        else:
                            packet = state.missing(monotonic())
                        count += 1
                    except Exception:
                        if previous_status != "error":
                            LOG.exception("Frame processing failed")
                        state.missing(now)
                        packet = state.blank("error")
                    last_hands = hands
                else:
                    hands = last_hands
            else:
                state.missing(now)
                packet = state.blank("error" if failed else "no_camera")
                stamp = time_ns() // 1_000_000
            link.control(packet, stamp)
            if packet["status"] != previous_status:
                previous_status = packet["status"]
                LOG.info("Link %s", previous_status)
            if now - last_rate >= 1:
                fps = count / (now - last_rate)
                last_rate, count = now, 0
            preview_due = cfg["preview_fps"] and now >= next_preview
            if visible or preview_due:
                view = draw_view(frame, hands, state.side, packet, fps, args.demo)
                if preview_due:
                    link.preview(view)
                    next_preview = max(next_preview + 1 / cfg["preview_fps"], now)
                if visible:
                    try:
                        cv2.imshow(WINDOW, view)
                        key = cv2.waitKey(1) & 255
                        if key in (ord("q"), ord("Q"), 27) or cv2.getWindowProperty(WINDOW, cv2.WND_PROP_VISIBLE) < 1:
                            break
                        if key in (ord("r"), ord("R")):
                            state.reset()
                            last_image = None
                            origin = monotonic()
                    except cv2.error:
                        LOG.warning("Debug window closed.")
                        break
            next_frame = max(next_frame + period, monotonic())
            sleep(max(0, next_frame - monotonic()))
    finally:
        link.control(state.blank("no_camera"), time_ns() // 1_000_000)
        link.close()
        if camera:
            camera.stop.set()
            camera.join(timeout=1)
        if detector:
            detector.close()
        if visible:
            cv2.destroyAllWindows()
        LOG.info("Tracker stopped")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, default=ROOT / "config.json")
    parser.add_argument("--seconds", type=float, default=0, help="stop after N seconds")
    parser.add_argument("--no-window", action="store_true", help="disable OpenCV debug view")
    parser.add_argument("--no-preview", action="store_true", help="disable local preview datagrams")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--camera", type=int, help="override configured camera index")
    group.add_argument("--demo", action="store_true", help="exercise simulated landmarks, no camera")
    group.add_argument("--no-camera", action="store_true", help="send disconnected status, no camera")
    args = parser.parse_args()
    log_setup()
    try:
        cfg = load_config(args.config)
        if args.camera is not None:
            if not 0 <= args.camera <= 255:
                raise ValueError("Camera index must be 0 through 255")
            cfg["camera"] = args.camera
        serve(cfg, args)
    except KeyboardInterrupt:
        return 0
    except (ValueError, TypeError, KeyError, AttributeError, OSError) as exc:
        LOG.error("Tracker unavailable (%s). Check config and close duplicate trackers.", exc)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
````

### Skybreak/gesture/synthetic.py

````python
"""Camera-free sample hands used by the tracker demonstration and tests."""
from math import cos, radians, sin

from controls import Hand


def sample(pose="neutral", *, x=0.5, y=0.55, tilt=0, scale=1, side="Right", aspect=4 / 3):
    """Create 21 points in palm units, then transform to a normalized video frame."""
    points = [(0, 0.8), (-0.34, 0.55), (-0.5, 0.3), (-0.35, 0.12), (-0.14, 0.04)]
    raised = {"open": 4, "neutral": 1, "peace": 2, "pinch": 4}.get(pose, 0)
    for i, xx in enumerate((-0.48, 0, 0.41, 0.72)):
        yy = -0.19 + abs(xx) * 0.17
        dx = (xx - 0.1) * 0.24
        points.append((xx, yy))
        if i < raised:
            length = (1.10, 1.28, 1.10, 0.84)[i]
            points.extend((xx + step * dx, yy - step * length) for step in (0.5, 0.80, 1.0))
        else:
            points.extend(((xx, yy - 0.26), (xx, yy + 0.05), (xx, yy + 0.25)))
    if pose == "open":
        points[2:5] = [(-0.64, 0.33), (-0.98, 0.11), (-1.21, -0.16)]
    elif pose == "pinch":
        points[2:5] = [(-0.66, 0.13), (-0.72, -0.19), (-0.59, -0.51)]
        points[6:9] = [(-0.56, -0.63), (-0.62, -0.68), (-0.57, -0.53)]
    elif pose == "thumbs_up":
        points[2:5] = [(-0.71, -0.13), (-0.76, -0.47), (-0.78, -0.95)]
    angle = radians(tilt)
    coords = []
    for u, v in points:
        u *= 1 if side == "Right" else -1
        xx = (u * cos(angle) - v * sin(angle)) * 0.20 * scale / aspect
        yy = (u * sin(angle) + v * cos(angle)) * 0.20 * scale
        coords.append((x + xx, y + yy, 0.0))
    return Hand(tuple(coords), side, 0.98, aspect)


def demo(t, config):
    t = max(0, t - config["calibration_s"] - 0.3) % 14
    if t > 11.8:
        return []
    pose = ("neutral", "open", "pinch", "peace", "thumbs_up", "fist")[int(t / 2)]
    return [sample(pose, x=0.5 + 0.09 * sin(t), y=0.55 - 0.055 * sin(1.4 * t),
                   tilt=16 * sin(1.1 * t), side="Left" if config["primary"] == "Left" else "Right")]
````

### Skybreak/gesture/test_controls.py

````python
"""Offline tests, including real MediaPipe model startup and UDP on ephemeral ports."""
from dataclasses import replace
import json
import math
import socket
import unittest

import cv2
import numpy as np

from controls import Controller, classify, delta, load_config
from server import Detector, HOST, Link, draw_view
from synthetic import sample


class GestureTests(unittest.TestCase):
    def setUp(self):
        self.cfg = load_config()
        self.c = Controller(self.cfg)

    def calibrated(self):
        for i in range(91):
            packet = self.c.update([sample()], i / 30)
        self.assertEqual(packet["status"], "tracking")
        self.assertEqual(packet["cal"], 1)
        self.assertEqual(packet["gesture"], "neutral")
        return packet

    def test_classifier(self):
        for side in ("Left", "Right"):
            for pose in ("neutral", "open", "fist", "pinch", "peace", "thumbs_up"):
                for scale in (0.7, 1.0, 1.4):
                    with self.subTest(side=side, pose=pose, scale=scale):
                        hand = sample(pose, scale=scale, side=side, aspect=16 / 9)
                        decision, confidence = classify(hand, self.cfg["pinch_ratio"])
                        self.assertEqual(decision, pose)
                        self.assertTrue(0.6 < confidence <= 1)

    def test_calibration_resets(self):
        for i in range(30):
            packet = self.c.update([sample()], i / 30)
        self.assertEqual(packet["status"], "calibrating")
        self.assertAlmostEqual(packet["cal"], 0.322, places=2)
        self.assertEqual(self.c.update([sample(x=0.8)], 1.0)["cal"], 0)
        self.assertEqual(self.c.update([], 1.1)["cal"], 0)
        self.c.update([sample()], 2.0)
        self.assertEqual(self.c.update([sample()], 5.1)["status"], "calibrating")
        self.assertIsNone(self.c.neutral)

    def test_missing_and_reacquisition(self):
        self.calibrated()
        self.c.update([sample("pinch")], 3.1)
        self.assertEqual(self.c.update([sample("pinch")], 3.2)["actions"], ["gun"])
        missing = self.c.update([sample("open", side="Left")], 3.3, False)
        self.assertEqual(missing["status"], "missing")
        self.assertFalse(missing["light"])
        self.assertEqual(missing["actions"], [])
        self.assertEqual(self.c.update([], 4.71)["status"], "lost")
        self.assertEqual(self.c.update([sample()], 4.8)["status"], "tracking")
        self.c.reset()
        self.assertEqual(self.c.update([sample()], 5)["status"], "calibrating")

    def test_noise_smoothing_and_directions(self):
        packet = self.calibrated()
        self.assertEqual(packet["roll"], 0)
        packet = self.c.update([sample(tilt=1.0, x=0.507, y=0.54)], 3.1)
        for axis in ("roll", "pitch", "yaw"):
            self.assertEqual(packet[axis], 0)
        packet = self.c.update([sample(tilt=60, x=0.9, y=0.2)], 3.2)
        for axis in ("roll", "pitch", "yaw"):
            self.assertAlmostEqual(packet[axis], self.cfg["smoothing"], places=3)
        packet = self.c.update([sample(tilt=-65, x=0.1, y=0.85)], 3.3)
        for axis in ("roll", "pitch", "yaw"):
            self.assertTrue(-1 <= packet[axis] < 0)
        self.assertEqual(delta(-179, 179), 2)

    def test_configurable_mapping(self):
        self.cfg["axes"]["vertical"] = "-roll"
        self.cfg["axes"]["tilt"] = ""
        self.cfg["primary_map"]["pinch"] = "lock"
        self.calibrated()
        self.c.update([sample("pinch")], 3.1)
        p = self.c.update([sample("pinch", y=0.35)], 3.2)
        self.assertLess(p["roll"], 0)
        self.assertEqual(p["pitch"], 0)
        self.assertEqual(p["actions"], ["lock"])

    def test_primary_actions_and_throttle(self):
        self.calibrated()
        for i, (pose, actions, throttle) in enumerate([
            ("open", [], 1), ("fist", [], -1), ("pinch", ["gun"], 0),
            ("thumbs_up", ["gear"], 0), ("peace", ["missile"], 0), ("neutral", [], 0)
        ]):
            first = self.c.update([sample(pose)], 3.1 + i)
            self.assertEqual(first["actions"], [])
            second = self.c.update([sample(pose)], 3.2 + i)
            self.assertEqual(second["actions"], actions)
            self.assertEqual(second["throttle"], throttle)

    def test_push_hysteresis(self):
        self.calibrated()
        for i, (size, expected) in enumerate([(1.2, False), (1.4, True), (1.3, True), (1.2, False)]):
            packet = self.c.update([sample(scale=size)], 3.1 + i / 30)
            self.assertEqual("boost" in packet["actions"], expected)

    def test_secondary_and_swipe_cooldown(self):
        self.calibrated()
        def send(t, pose, x):
            return self.c.update([sample(pose, side="Left", x=x), sample()], t)["actions"]
        send(3.1, "open", 0.3)
        self.assertEqual(send(3.15, "open", 0.3), ["flare"])
        send(3.25, "fist", 0.3)
        self.assertEqual(send(3.30, "fist", 0.3), ["lock"])
        self.assertEqual(send(3.35, "neutral", 0.55), ["next"])
        self.assertEqual(send(3.50, "neutral", 0.3), [])
        self.assertEqual(send(4.0, "neutral", 0.4), [])
        self.assertEqual(send(4.1, "neutral", 0.2), ["prev"])

    def test_nonfinite_or_bad_landmarks(self):
        self.calibrated()
        h = sample()
        for points in ((), ((math.nan, 0, 0),) + h.points[1:], ((0, 0, 0),) * 21):
            self.assertEqual(self.c.update([replace(h, points=points)], 3.1)["status"], "missing")

    def test_media_pipe_cpu_on_dark_frame(self):
        model = Detector(self.cfg)
        self.addCleanup(model.close)
        image = np.zeros((480, 640, 3), dtype=np.uint8)
        self.assertEqual(model.detect(image, 0.0), [])
        self.assertEqual(model.detect(image, 0.0), [])

    def test_udp_contract(self):
        receivers = {}
        for channel in ("control", "preview", "command"):
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            self.addCleanup(sock.close)
            sock.settimeout(1.0)
            sock.bind((HOST, 0))
            receivers[channel] = sock
            self.cfg["ports"][channel] = sock.getsockname()[1]
        receivers["command"].close()
        link = Link(self.cfg)
        self.addCleanup(link.close)
        packet = self.calibrated()
        link.control(packet, 567891234)
        data = json.loads(receivers["control"].recv(4096))
        self.assertEqual(data, dict(packet, v=1, seq=1, t_ms=567891234))
        receivers["control"].sendto(b"CALIBRATE", (HOST, self.cfg["ports"]["command"]))
        self.assertTrue(link.recalibrate())
        self.assertFalse(link.recalibrate())
        link.preview(draw_view(None, [sample()], self.c.side, packet, 30.0, True))
        jpg = receivers["preview"].recv(65535)
        self.assertLess(len(jpg), 60 * 1024)
        self.assertEqual(cv2.imdecode(np.frombuffer(jpg, np.uint8), 1).shape, (240, 320, 3))


if __name__ == "__main__":
    unittest.main()
````

### Skybreak/requirements.txt

````text
# OpenCV's contrib wheel includes the entire cv2 API and GUI. Use a single OpenCV wheel.
numpy==2.2.6
Pillow==13.0.0
opencv-contrib-python==4.12.0.88
mediapipe==0.10.35
````

### Skybreak/tools/setup_tracker.ps1

````powershell
# Run from Windows PowerShell or PowerShell 7. No system-wide Python installation.
param([switch]$LocalPython)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot
$envPath = Join-Path $root '.venv'
$python = Join-Path $envPath 'Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python)) {
    $base = ''
    if (-not $LocalPython -and (Get-Command py.exe -ErrorAction SilentlyContinue)) {
        try { $base = & py.exe -3.13 -c 'import sys; print(sys.executable if sys.maxsize > 2**32 else str())' 2>$null } catch { $base = '' }
        if ($LASTEXITCODE -ne 0) { $base = '' }
    }
    if (-not $base) {
        $dist = Join-Path $root '.venv/base-3.13.17'
        $base = Join-Path $dist 'tools/python.exe'
        if (-not (Test-Path -LiteralPath $base)) {
            Write-Output 'Fetching the Python Software Foundation x64 runtime for this folder.'
            $package = Join-Path $envPath 'python.3.13.17.zip'
            New-Item -ItemType Directory -Path $envPath -Force | Out-Null
            Invoke-WebRequest -Uri 'https://api.nuget.org/v3-flatcontainer/python/3.13.17/python.3.13.17.nupkg' -OutFile $package -UseBasicParsing
            if ((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ne 'DCE409744B088F94C6E37BA41F8100C384C27E029E843237364C602D30D475E5') {
                throw 'Unexpected Python runtime checksum. The package has not been executed.'
            }
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [System.IO.Compression.ZipFile]::ExtractToDirectory($package,$dist)
        }
    }
    & $base -m venv $envPath
    if ($LASTEXITCODE -ne 0) { throw 'Could not create .venv. Install 64-bit Python 3.13.' }
}
& $python -c 'import sys; sys.exit(0 if sys.version_info[:2]==(3,13) and sys.maxsize > 2**32 else 1)'
if ($LASTEXITCODE -ne 0) { throw 'This installer uses 64-bit Python 3.13. Check the Python version in .venv.' }
& $python -m pip install --disable-pip-version-check --only-binary=:all: -r (Join-Path $root 'requirements.txt')
if ($LASTEXITCODE -ne 0) { throw 'Failed to install requirements.txt. Check your connection to PyPI and retry.' }
& $python -m pip check
if ($LASTEXITCODE -ne 0) { throw 'A package dependency is missing or incompatible.' }
$model = Join-Path $root 'gesture\hand_landmarker.task'
$expected = 'fbc2a30080c3c557093b5ddfc334698132eb341044ccee322ccf8bcf3607cde1'
if (-not (Test-Path -LiteralPath $model) -or (Get-FileHash -LiteralPath $model -Algorithm SHA256).Hash -ne $expected) {
    $download = "$model.download"
    $address = 'https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/1/hand_landmarker.task'
    Invoke-WebRequest -Uri $address -OutFile $download -UseBasicParsing
    if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $expected) {
        throw 'Hand Landmarker download failed its SHA-256 check. Original file unchanged.'
    }
    Move-Item -LiteralPath $download -Destination $model -Force
}
& $python -m unittest discover -s (Join-Path $root 'gesture')
if ($LASTEXITCODE -ne 0) { throw 'Tracker checks failed. See diagnostic output above.' }
Write-Output 'Tracker ready. Run .\.venv\Scripts\python.exe gesture\server.py from the Skybreak folder.'

````

## WP2 • Client

### Skybreak/game/core/input.gd

````gdscript
extends RefCounted

# The UDP channels are independent so a delayed video frame never blocks controls.
var peer = PacketPeerUDP.new()
var video = PacketPeerUDP.new()
var command = PacketPeerUDP.new()
var packet = {}
var previous = {}
var preview
var latency = -1.0
var last_good = -1
var last_video = -10000
var last_received = -10000
var status = "offline"
var bound = false
var video_bound = false
var settings
var cfg
var pad = -1
var use_missile = false
var bindings = {}

const DEFAULT_BINDINGS = {
	"keyboard_axes": {
		"pitch": [KEY_W, KEY_S],
		"roll": [KEY_A, KEY_D],
		"yaw": [KEY_Q, KEY_E],
		"throttle": [KEY_CTRL, KEY_SHIFT]
	},
	"keyboard_actions": {
		"gun": KEY_SPACE, "missile": KEY_F, "lock": KEY_R, "flare": KEY_C,
		"boost": KEY_B, "gear": KEY_G, "prev": KEY_BRACKETLEFT, "next": KEY_BRACKETRIGHT
	},
	"pad_axes": {
		"pitch": [JOY_AXIS_LEFT_Y, -1.0],
		"roll": [JOY_AXIS_LEFT_X, 1.0],
		"yaw": [JOY_AXIS_RIGHT_X, 1.0],
		"throttle": {"positive": JOY_AXIS_TRIGGER_RIGHT, "negative": JOY_AXIS_TRIGGER_LEFT}
	},
	"pad_actions": {
		"gun": JOY_BUTTON_A, "missile": JOY_BUTTON_B, "lock": JOY_BUTTON_X, "flare": JOY_BUTTON_Y,
		"boost": JOY_BUTTON_RIGHT_SHOULDER, "gear": JOY_BUTTON_LEFT_SHOULDER,
		"prev": JOY_BUTTON_DPAD_LEFT, "next": JOY_BUTTON_DPAD_RIGHT
	},
	"system_keys": {
		"pause": KEY_P, "camera": KEY_V, "map": KEY_M, "board": KEY_TAB,
		"calibrate": KEY_J, "preview": KEY_I, "fullscreen": KEY_F11, "bomb": KEY_H, "help": KEY_F1,
		"wing_attack": KEY_F5, "wing_cover": KEY_F6
	},
	"system_pad": {
		"pause": JOY_BUTTON_START, "camera": JOY_BUTTON_BACK,
		"map": JOY_BUTTON_DPAD_UP, "board": JOY_BUTTON_DPAD_DOWN,
		"calibrate": -1, "preview": -1, "fullscreen": -1, "bomb": -1, "help": -1,
		"wing_attack": JOY_BUTTON_LEFT_STICK, "wing_cover": JOY_BUTTON_RIGHT_STICK
	}
}

func setup(options, ports):
	settings = options
	cfg = ports
	setup_bindings()
	bound = peer.bind(int(ports.port),"127.0.0.1") == OK
	video_bound = video.bind(int(ports.preview),"127.0.0.1",1048576) == OK
	command.set_dest_address("127.0.0.1",int(ports.command))
	if not bound: print("Controls port in use. Keyboard active.")

func setup_bindings():
	bindings = DEFAULT_BINDINGS.duplicate(true)
	if typeof(settings.get("bindings")) == TYPE_DICTIONARY:
		merge_bindings(settings.bindings)
	# Older settings schemas do not include a bindings field, so read just this
	# optional section until the next settings save upgrades the file.
	var file = FileAccess.open("user://settings.json", FileAccess.READ)
	if file:
		var parsed = JSON.parse_string(file.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY and typeof(parsed.get("bindings")) == TYPE_DICTIONARY:
			merge_bindings(parsed.bindings)
	settings["bindings"] = bindings

func merge_bindings(source):
	for group in DEFAULT_BINDINGS:
		var entries = source.get(group, {})
		if typeof(entries) != TYPE_DICTIONARY: continue
		for action in DEFAULT_BINDINGS[group]:
			if not entries.has(action): continue
			var value = entries[action]
			if group == "keyboard_axes":
				if typeof(value) == TYPE_ARRAY and value.size() == 2:
					var negative=integer_value(value[0],0,16777215)
					var positive=integer_value(value[1],0,16777215)
					if negative>=0 and positive>=0: bindings[group][action]=[negative,positive]
			elif group == "keyboard_actions" or group == "pad_actions" or group == "system_keys":
				var code=integer_value(value,0,16777215)
				if code>=0: bindings[group][action]=code
			elif group == "system_pad":
				var button_id=integer_value(value,-1,64)
				if button_id>=-1: bindings[group][action]=button_id
			elif group == "pad_axes":
				if typeof(value) == TYPE_ARRAY and value.size() == 2:
					var axis=integer_value(value[0],0,JOY_AXIS_MAX-1)
					var sign_value=finite_number(value[1])
					if axis>=0 and sign_value!=null: bindings[group][action]=[axis,1.0 if sign_value>=0 else -1.0]
				elif action == "throttle" and typeof(value) == TYPE_DICTIONARY:
					var positive=integer_value(value.get("positive",JOY_AXIS_TRIGGER_RIGHT),0,JOY_AXIS_MAX-1)
					var negative=integer_value(value.get("negative",JOY_AXIS_TRIGGER_LEFT),0,JOY_AXIS_MAX-1)
					if positive>=0 and negative>=0: bindings[group][action]={"positive":positive,"negative":negative}

func finite_number(value):
	if typeof(value) not in [TYPE_INT,TYPE_FLOAT]: return null
	var number=float(value)
	return number if is_finite(number) else null

func integer_value(value,minimum,maximum):
	var number=finite_number(value)
	if number==null or absf(number-roundf(number))>0.00001: return -2147483648
	var result=int(roundf(number))
	return result if result>=minimum and result<=maximum else -2147483648

func calibrate():
	command.put_packet("CALIBRATE".to_utf8_buffer())
	last_good = -1

func accept(p, epoch, now):
	if typeof(p) != TYPE_DICTIONARY or p.get("v",0) != 1: return
	for k in ["seq","t_ms","roll","pitch","yaw","throttle","cal","confidence"]:
		if typeof(p.get(k)) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(p[k]): return
	if typeof(p.get("actions")) != TYPE_ARRAY or typeof(p.get("gesture")) != TYPE_STRING: return
	if p.get("status") not in ["tracking","calibrating","missing","lost","no_camera","error"]: return
	if epoch-p.t_ms > cfg.stale_ms or p.t_ms-epoch > 80: return
	if now-last_received < cfg.stale_ms and not packet.is_empty():
		if p.t_ms < packet.t_ms or (p.t_ms == packet.t_ms and p.seq <= packet.seq): return
	packet = p
	last_received = now
	latency = maxf(0, epoch - p.t_ms)
	if p.status == "tracking" and settings.gestures: last_good = now

func pump():
	var now = Time.get_ticks_msec()
	var epoch = Time.get_unix_time_from_system()*1000.0
	if bound:
		while peer.get_available_packet_count():
			var data = peer.get_packet()
			if data.size() < 4096: accept(JSON.parse_string(data.get_string_from_utf8()),epoch,now)
	status = packet.get("status","offline") if now-last_received <= cfg.stale_ms and epoch-packet.get("t_ms",0) <= cfg.stale_ms else "offline"
	if not bound: status = "port busy"
	if not settings.gestures:
		status = "disabled"
		last_good = -1
	var jpg
	if video_bound:
		while video.get_available_packet_count(): jpg = video.get_packet()
	if jpg != null and settings.preview and settings.gestures:
		var img = Image.new()
		if img.load_jpg_from_buffer(jpg) == OK:
			if preview == null or preview.get_size() != Vector2(img.get_size()): preview = ImageTexture.create_from_image(img)
			else: preview.update(img)
			last_video = now

func button(n):
	return pad >= 0 and Input.is_joy_button_pressed(pad,n)

func shape_axis(value):
	var dead_zone = clampf(float(settings.get("dead_zone",0.16)),0.0,0.4)
	var magnitude = maxf(0.0,absf(value)-dead_zone)/(1.0-dead_zone)
	return signf(value)*pow(magnitude,clampf(float(settings.get("response_curve",1.0)),0.5,2.0))

func stick(axis):
	var x = Input.get_joy_axis(pad,axis) if pad >= 0 else 0.0
	return shape_axis(x)

func pad_axis_value(action):
	var binding = bindings.pad_axes[action]
	if typeof(binding) == TYPE_DICTIONARY:
		return stick(int(binding.positive))-stick(int(binding.negative))
	return stick(int(binding[0]))*float(binding[1])

func matches_system_action(action, event):
	if not DEFAULT_BINDINGS.system_keys.has(action): return false
	if event is InputEventKey and event.pressed and not event.echo:
		var code = int(event.physical_keycode if event.physical_keycode else event.keycode)
		if code > 0 and code == int(bindings.system_keys.get(action,0)): return true
	if event is InputEventJoypadButton and event.pressed:
		var button_id = int(bindings.system_pad.get(action,-1))
		return button_id >= 0 and event.button_index == button_id
	return false

func system_action_down(action):
	if not DEFAULT_BINDINGS.system_keys.has(action): return false
	var key = int(bindings.system_keys.get(action,0))
	var button_id = int(bindings.system_pad.get(action,-1))
	return (key > 0 and down(key)) or (button_id >= 0 and button(button_id))

func down(k):
	return Input.is_physical_key_pressed(k) or (k in [KEY_SHIFT,KEY_CTRL] and Input.is_key_pressed(k))

func poll():
	pump()
	var pads = Input.get_connected_joypads()
	pad = -1 if pads.is_empty() else pads[0]
	var live = status == "tracking"
	var c = {}
	var manual = false
	for action in ["pitch","roll","yaw","throttle"]:
		var keys = bindings.keyboard_axes[action]
		var v = float(down(keys[1]))-float(down(keys[0]))
		if v == 0: v = pad_axis_value(action)
		if v != 0: manual = true
		elif live: v = packet[action]
		if action == "pitch" and settings.get("pitch_invert",false): v = -v
		c[action] = clampf(v*float(settings.get(action,1.0)),-1,1)
	var actions = packet.actions if live else []
	for k in bindings.keyboard_actions:
		var active = down(int(bindings.keyboard_actions[k])) or button(int(bindings.pad_actions[k])) or k in actions
		c[k] = active and (k in ["gun","boost"] or not previous.get(k,false))
		previous[k] = active
	c.bomb = system_action_down("bomb")
	if c.prev or c.next: use_missile = not use_missile
	var manual_gun=down(int(bindings.keyboard_actions["gun"])) or button(int(bindings.pad_actions["gun"]))
	if use_missile and "gun" in actions and not manual_gun:
		c.gun = false
		c.missile = c.missile or not previous.get("pinched",false)
	previous.pinched = "gun" in actions
	c.assist = not manual and not live and last_good >= 0 and (Time.get_ticks_msec()-last_good >= cfg.lost_ms or status == "lost")
	return c
````

### Skybreak/game/core/input.gd.uid

````text
uid://c3xtlfhf36ihf
````

### Skybreak/game/data/tuning.json

````json
{
  "flight": {
    "gravity": 9.81,
    "thrust": 52,
    "drag": 0.00068,
    "roll_rate": 2.05,
    "pitch_rate": 0.49,
    "yaw_rate": 0.49,
    "stall_speed": 62,
    "ceiling": 7800,
    "g_limits": [
      9,
      7.5,
      6
    ],
    "boost_time": 4,
    "boost_thrust": 66,
    "fuel_seconds": 1100
  },
  "combat": {
    "gun_rate": 16,
    "gun_lifetime": 1.55,
    "gun_speed": 1060,
    "gun_damage": 13,
    "spread": 0.007,
    "missile_speed": 530,
    "missile_life": 10,
    "missile_damage": 145,
    "lock_range": 3800,
    "lock_seconds": 1.12,
    "flare_time": 3,
    "ammo": 960,
    "bombs": 8,
    "drop_radius": 135,
    "missiles": 10,
    "flares": 8
  },
  "ai": {
    "speeds": [
      118,
      143,
      165
    ],
    "reaction": [
      6.8,
      5,
      3.9
    ],
    "turn": [
      0.41,
      0.62,
      0.83
    ],
    "range": 1350
  },
  "mission": {
    "escort_time": 46,
    "defense_time": 75,
    "intercept_time": 105,
    "course_radius": 135,
    "arena_break": 6
  },
  "input": {
    "port": 5005,
    "preview": 5006,
    "command": 5007,
    "stale_ms": 240,
    "lost_ms": 1500
  },
  "world": {"day_seconds": 600},
  "defaults": {
    "quality": 2,
    "upscaler": 2,
    "antialiasing": 0,
    "time": 2,
    "weather": 0,
    "difficulty": 1,
    "scale": 0.9,
    "fps": 60,
    "shadows": true,
    "ssao": true,
    "bloom": true,
    "blur": true,
    "tonemap": true,
    "lens": true,
    "grain": true,
    "master": 0.74,
    "music": 0.47,
    "sfx": 0.84,
    "roll": 1,
    "pitch": 1,
    "yaw": 1,
    "mouse_aim": false,
    "pitch_invert": false,
    "dead_zone": 0.16,
    "response_curve": 1.0,
    "camera_fov": 63.0,
    "ui_scale": 1.0,
    "hud_mode": 0,
    "subtitles": true,
    "colorblind": 0,
    "reduce_flashing": false,
    "shake_strength": 0.8,
    "vsync": true,
    "preview": true,
    "preview_x": 1310,
    "preview_y": 578,
    "gestures": true,
    "shake": true
  }
}
````

### Skybreak/game/main.gd

````gdscript
extends Node3D

var tuning=JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
var settings=tuning.defaults.duplicate(true)
var input=preload("res://core/input.gd").new()
var flight=preload("res://core/flight.gd").new()
var fleet=preload("res://art/fleet.gd").new()
var world=preload("res://world/islands.gd").new()
var squad=preload("res://core/squad.gd").new()
var combat=preload("res://core/combat.gd").new()
var effects=preload("res://core/effects.gd").new()
var mission=preload("res://core/mission.gd").new()
var pilot=preload("res://core/profile.gd").new()
const SAVE_STORE = preload("res://core/save_store.gd")
const SETTINGS_VERSION = 2
const AIRFRAME_DAMAGE = preload("res://art/airframe_damage.gd")
var sound=preload("res://core/sound.gd").new()
var graphics=preload("res://core/graphics.gd").new()
var hud=preload("res://ui/hud.gd").new()
var panel=preload("res://ui/panel.gd").new()
var player
var camera=Camera3D.new()
var cockpit_view=preload("res://art/cockpit.gd").new()
var state="menu"
var elapsed=0.
var camera_mode=0
var orbit=Vector3(.44,.27,34.)
var controls={}
var slice=0
var death=0.
var notice=""
var notice_time=0.
var clock=0.
var testing=false
var cam_bank=0.
var closing=false
var camera_velocity=Vector3.ZERO
var camera_spring_pos=Vector3.ZERO
var camera_reset_pending=true

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree(): shutdown()

func shutdown(exit_code=0):
	if closing: return
	closing=true
	set_process(false)
	set_physics_process(false)
	for track in sound.players.values(): track.stop()
	# Let the audio mix thread release its playback references before teardown.
	await get_tree().create_timer(.18).timeout
	get_tree().quit(exit_code)

func _ready():
	get_tree().auto_accept_quit=false
	for arg in OS.get_cmdline_user_args():
		if arg=="--self-test":
			testing=true
			settings.master=0.0
			export_check.call_deferred()
		if arg.begins_with("--slice="): slice=int(arg.get_slice("=",1))
	if not testing:
		load_settings()
		pilot.load_profile()
	flight.cfg=tuning.flight
	flight.reset()
	input.setup(settings,tuning.input)
	apply_sync_settings()
	add_child(world)
	world.period=tuning.world.day_seconds
	world.setup(settings)
	camera.near=.24
	camera.far=30000
	add_child(camera)
	camera.current=true
	cockpit_view.visible=false
	add_child(cockpit_view)
	for node in [squad,effects,combat,sound]:
		add_child(node)
		node.setup(self)
	mission.setup(self)
	graphics.setup(self)
	for layer in [hud,panel]:
		add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
		layer.setup(self)
	home()
	if slice>0: start(7 if slice==3 else 6)
	print("Skybreak ready | ",Engine.get_version_info().string," | ",RenderingServer.get_video_adapter_name())

func export_check():
	# Also works in a release executable with no editor or source files nearby.
	for i in 36: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		panel.show_page("splash")
		await capture_export_image("splash")
		home()
		await capture_export_image("menu")
		panel.activate("campaign")
		await capture_export_image("campaign")
		panel.activate("brief/0")
		await capture_export_image("briefing")
		panel.show_page("loadout")
		await capture_export_image("loadout")
		panel.activate("hangar")
		await capture_export_image("hangar", 12)
		panel.show_page("settings")
		for section in 4:
			panel.section=section
			panel.control_screens.rebuild()
			var section_names=["graphics","controls","audio","accessibility"]
			await capture_export_image("settings-"+section_names[section])
		for binding_page in ["bindings_keyboard","bindings_gamepad","bindings_system"]:
			panel.show_page(binding_page)
			await capture_export_image(binding_page.replace("_","-"))
		panel.show_page("help")
		await capture_export_image("help")
		panel.show_page("loading")
		await capture_export_image("loading")
		panel.show_page("credits")
		await capture_export_image("credits")
	panel.activate("campaign")
	panel.activate("brief/0")
	panel.activate("fly")
	for i in 90: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		settings.hud_mode=0
		hud.queue_redraw()
		await capture_export_image("flight-full")
		settings.hud_mode=1
		hud.queue_redraw()
		await capture_export_image("flight-minimal")
		settings.hud_mode=2
		hud.queue_redraw()
		await capture_export_image("flight-off")
		settings.hud_mode=0
		camera_mode=1
		update_camera(0.0)
		for i in 12: await get_tree().process_frame
		await capture_export_image("cockpit")
		camera_mode=0
		update_camera(0.0)
		pause_game()
		await capture_export_image("pause")
		resume_game()
		finish(true,"Export verification")
		await capture_export_image("debrief")
		start(8)
		for i in 36: await get_tree().process_frame
		await capture_export_image("flight-school", 12)
		start(0)
		for i in 36: await get_tree().process_frame
	if state=="playing" and mission.id==0 and elapsed>0.1 and flight.pos.is_finite():
		print("Skybreak self-test PASS | ",elapsed," simulation seconds")
	else:
		push_error("Skybreak self-test failed | state=%s mission=%d elapsed=%.3f finite=%s"%[state,mission.id,elapsed,str(flight.pos.is_finite())])
	shutdown()

func capture_export_image(name: String, settle_frames: int = 3) -> void:
	for i in settle_frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image=get_viewport().get_texture().get_image()
	var size=image.get_size()
	image.save_png("user://export-"+name+"-"+str(size.x)+"x"+str(size.y)+".png")

func load_settings():
	var result = SAVE_STORE.read_json("user://settings.json",SETTINGS_VERSION)
	if not result.found:
		graphics.preset(graphics.detect_first_run_quality())
		if not SAVE_STORE.write_json("user://settings.json",settings,SETTINGS_VERSION):
			push_warning("Could not save detected graphics preset")
		return
	var disk=result.data
	for key in settings:
		var x=disk.get(key)
		if typeof(settings[key])==TYPE_BOOL:
			if typeof(x)==TYPE_BOOL: settings[key]=x
		elif typeof(settings[key])==TYPE_DICTIONARY and typeof(x)==TYPE_DICTIONARY:
			for subkey in settings[key]:
				var sub=x.get(subkey)
				if typeof(sub)==typeof(settings[key][subkey]): settings[key][subkey]=sub
		elif typeof(x) in [TYPE_INT,TYPE_FLOAT] and is_finite(x): settings[key]=x
	for key in ["quality","weather","time","difficulty","upscaler","antialiasing","hud_mode","colorblind"]:
		settings[key]=clampi(int(settings[key]),0,{"quality":3,"weather":4,"time":4,"difficulty":2,"upscaler":2,"antialiasing":2,"hud_mode":2,"colorblind":3}[key])
	settings.fps=clampi(settings.fps,30,240)
	for field in panel.SLIDERS:
		var limits=panel.SLIDERS[field]
		settings[field]=clampf(settings[field],limits[0],limits[1])
	settings.preview_x=clampf(settings.preview_x,8,1370)
	settings.preview_y=clampf(settings.preview_y,8,709)
	settings.dead_zone=clampf(float(settings.dead_zone),0.0,0.4)
	settings.response_curve=clampf(float(settings.response_curve),0.5,2.0)
	settings.camera_fov=clampf(float(settings.camera_fov),55.0,78.0)
	settings.shake_strength=clampf(float(settings.shake_strength),0.0,1.0)
	settings.ui_scale=clampf(float(settings.ui_scale),0.8,1.3)

func save_settings():
	if testing: return
	if not SAVE_STORE.write_json("user://settings.json",settings,SETTINGS_VERSION):
		push_warning("Could not save settings")

func apply_sync_settings():
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.get("vsync",true) else DisplayServer.VSYNC_DISABLED)

func calibrate():
	input.calibrate()
	notify("Hold a neutral hand steady for 3 seconds" if input.status!="offline" else "Start the camera tracker first")

func notify(message):
	notice=str(message)
	notice_time=2.35

func fit_player():
	if is_instance_valid(player): player.queue_free()
	player=fleet.make(pilot.data.selected,1)
	add_child(player)
	pilot.fit(flight)

func start(id, resume_campaign: bool = false):
	if not testing and id in [0,1,2,3,4,5] and not pilot.campaign.is_unlocked(id):
		notify("Campaign checkpoint locked")
		return
	var is_story_sortie = id in [0,1,2,3,4,5] and not testing
	var saved_stage = 0
	var resume_saved_sortie = false
	if is_story_sortie and int(pilot.campaign.state.active_mission) == int(id):
		var has_saved_progress = int(pilot.campaign.state.checkpoint_stage) > 0
		var retrying_failed_sortie = state == "result" and mission.id == id and not mission.won
		resume_saved_sortie = resume_campaign or retrying_failed_sortie or (has_saved_progress and state != "pause")
		if resume_saved_sortie:
			saved_stage = int(pilot.campaign.state.checkpoint_stage)
	state="playing"
	elapsed=0.
	death=0.
	cam_bank=0.
	camera_mode=0
	controls={}
	notice_time=0.
	input.use_missile=false
	squad.reset()
	combat.reset()
	effects.reset()
	flight.reset()
	flight.level=int(settings.difficulty)
	fit_player()
	world.set_slice(slice==1)
	mission.begin(id)
	if is_story_sortie:
		if resume_saved_sortie:
			mission.restore_checkpoint(saved_stage)
		pilot.campaign.begin_sortie(id, resume_saved_sortie)
		pilot.save()
	var initial_up=(Basis(Vector3.UP,-flight.heading)*Basis(Vector3.RIGHT,flight.pitch)).y
	camera_spring_pos=flight.pos+flight.basis.z*23.5+initial_up*6.8
	camera_velocity=Vector3.ZERO
	camera_reset_pending=true
	if slice==2: squad.spawn("Wasp",0,flight.pos+Vector3.FORWARD*730).role="drone"
	player.transform=Transform3D(flight.basis,flight.pos)
	player.reset_physics_interpolation()
	hud.reset()
	panel.show_page("")
	print("Departure ",id," / ",pilot.data.selected)

func retry_sortie() -> void:
	if mission.id in [0,1,2,3,4,5] and not mission.won and int(pilot.campaign.state.active_mission) == mission.id:
		start(mission.id, true)
	else:
		start(mission.id)

func finish(won,reason):
	if state!="playing" and not (state=="pause" and mission.id in [6,7]): return
	state="result"
	notice_time=0.
	mission.won=won
	mission.result=reason
	mission.score=combat.score
	if not testing and slice==0: pilot.reward(won,mission.id,mission.score)
	if mission.id in [0,1,2,3,4,5] and not testing:
		pilot.campaign.finish_sortie(mission.id,won)
		pilot.save()
	sound.play_event("win" if won else "fail")
	hud.reset()
	panel.show_page("result")
	print("Return ",reason," / ",mission.score)

func home():
	state="menu"
	camera_reset_pending=true
	notice_time=0.
	squad.reset()
	combat.reset()
	effects.reset()
	flight.reset()
	fit_player()
	player.reset_physics_interpolation()
	world.set_slice(false)
	camera_mode=0
	hud.reset()
	panel.show_page("home")
	update_camera(0.)

func pause_game():
	if state=="playing" and death==0:
		state="pause"
		notice_time=0.
		hud.reset()
		panel.show_page("pause")

func resume_game():
	if state=="pause":
		state="playing"
		flight.level=int(settings.difficulty)
		panel.show_page("")

func _input(event):
	# Binding capture gets first refusal so a key being assigned cannot also
	# pause the flight or trigger another global shortcut.
	if panel.binding_target:
		panel.handle(event)
		return
	if input.matches_system_action("fullscreen",event):
		var full=DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	if input.matches_system_action("help",event):
		if state=="playing": pause_game()
		panel.toggle_help()
		return
	if input.matches_system_action("calibrate",event):
		calibrate()
		return
	if input.matches_system_action("preview",event):
		settings.preview=not settings.preview
		save_settings()
		return
	if input.matches_system_action("pause",event):
		if state=="pause": resume_game()
		elif state=="playing": pause_game()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_F4 and hud.tuning_debug:
			hud.tuning_debug=false
			hud.queue_redraw()
			return
		if event.keycode==KEY_F3 and OS.is_debug_build(): hud.debug=not hud.debug
		if event.keycode==KEY_F4 and OS.is_debug_build():
			hud.tuning_debug=not hud.tuning_debug
			hud.queue_redraw()
			return
		if OS.is_debug_build() and hud.tuning_debug and event.keycode in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]:
			if event.keycode==KEY_UP: hud.tuning_cursor=posmod(hud.tuning_cursor-1,5)
			elif event.keycode==KEY_DOWN: hud.tuning_cursor=posmod(hud.tuning_cursor+1,5)
			else: hud.adjust_tuning(1 if event.keycode==KEY_RIGHT else -1)
			hud.queue_redraw()
			return
	if state!="playing":
		panel.handle(event)
		return
	if input.matches_system_action("wing_attack",event):
		notify("Wingman order: Attack" if squad.issue_wingman_order("attack") else "No wingman available")
		return
	if input.matches_system_action("wing_cover",event):
		notify("Wingman order: Cover" if squad.issue_wingman_order("cover") else "No wingman available")
		return
	if input.matches_system_action("camera",event):
		camera_mode=(camera_mode+1)%4
		notify(["Chase","Cockpit","Cinematic","Free orbit   /   Right drag + wheel"][camera_mode])
		return
	if input.matches_system_action("map",event):
		hud.map_open=not hud.map_open; hud.board_open=false
		return
	if input.matches_system_action("board",event):
		hud.board_open=not hud.board_open; hud.map_open=false
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		if hud.map_open or hud.board_open: hud.reset()
		else: pause_game()
		return
	if hud.handle(event): return
	if camera_mode==3:
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			orbit.x-=event.relative.x*.008
			orbit.y=clampf(orbit.y+event.relative.y*.008,-1.3,1.3)
		if event is InputEventMouseButton and event.pressed:
			if event.button_index==MOUSE_BUTTON_WHEEL_UP: orbit.z=maxf(12,orbit.z-3)
			if event.button_index==MOUSE_BUTTON_WHEEL_DOWN: orbit.z=minf(145,orbit.z+3)

func _physics_process(dt):
	controls=input.poll()
	if state!="playing":
		update_camera(dt)
		return
	if death>0:
		death-=dt
		effects.tick(dt)
		if death<=0: finish(false,"Aircraft lost on impact" if flight.crashed else "Airframe integrity lost")
		return
	elapsed+=dt
	if settings.get("mouse_aim",false) and input.status!="tracking": apply_mouse_aim()
	flight.step(dt,controls,world.height_at(flight.pos.x,flight.pos.z))
	player.transform=Transform3D(flight.basis,flight.pos)
	fleet.animate(player,dt,controls,flight.gear_pos,flight.throttle)
	squad.tick(dt)
	if mission.id==1 and controls.get("bomb",false): combat.drop()
	combat.tick(dt)
	AIRFRAME_DAMAGE.apply(player,flight.hp/100.0)
	effects.tick(dt)
	if flight.hp<=0 or flight.crashed:
		death=1.35
		player.visible=false
		effects.explode(flight.pos)
		return
	mission.tick(dt)
	var mission_stage = maxi(int(mission.stage), int(mission.wave))
	if not testing and mission.id in [0,1,2,3,4,5] and pilot.campaign.record_stage(mission.id,mission_stage):
		pilot.save()
	update_camera(dt)

func update_camera(dt):
	cockpit_view.visible=state=="playing" and death<=0.0 and camera_mode==1
	if state=="menu":
		# Place the featured airframe against the sunset and keep the left third clear.
		var a=clock*.23
		var center=Vector3(-650,665,1850+120*sin(a*.3))
		var view=Vector3(.12,-.165,-1).normalized()
		camera.fov=39
		camera.position=center-view*23.0
		camera_spring_pos=camera.position
		camera_velocity=Vector3.ZERO
		camera.look_at(center,Vector3.UP)
		var p=center+camera.basis.x*5.46+Vector3.UP*(.26*sin(a)-.2)
		player.transform=Transform3D(Basis(Vector3.UP,2.17+.068*sin(a))*Basis(Vector3.RIGHT,-.082)*Basis(Vector3.BACK,.37+.046*cos(a)),p)
		fleet.animate(player,dt,{},0.,.7)
		reset_camera_interpolation_if_pending()
		return
	if state!="playing" or death>0: return
	var f=flight
	var t=f.pos
	var b=f.basis
	var desired_bank=sin(f.roll)*.53
	cam_bank=lerp_angle(cam_bank,desired_bank,1.-exp(-8.*dt))
	var up=(Basis(Vector3.UP,-f.heading)*Basis(Vector3.RIGHT,f.pitch)*Basis(Vector3.BACK,-cam_bank)).y
	player.visible=camera_mode!=1
	match camera_mode:
		0:
			var desired=t+b.z*23.5+up*6.8
			var look_at=t-b.z*120.-up*1.9+b.x*clampf(f.roll*20.0,-20.0,20.0)
			if dt<=0.0:
				camera_spring_pos=desired
				camera_velocity=Vector3.ZERO
			else:
				var omega=5.5
				var offset=camera_spring_pos-desired
				var spring=camera_velocity+omega*offset
				var decay=exp(-omega*dt)
				camera_spring_pos=desired+(offset+spring*dt)*decay
				camera_velocity=(camera_velocity-omega*spring*dt)*decay
			camera.position=camera_spring_pos
			camera.look_at(look_at,up)
			camera.fov=clampf(float(settings.camera_fov)+clampf((f.speed-190.0)*0.035,0.0,9.0)+(5.0 if f.boost else 0.0),50.0,100.0)
		1:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)+15.0,60.0,105.0)
			camera.transform=Transform3D(b,t+b*player.get_meta("cockpit",Vector3.ZERO))
		2:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)-17.0,40.0,80.0)
			camera.position=t+Vector3(sin(elapsed*.31)*30.,9.,cos(elapsed*.31)*30.)
			camera.look_at(t-b.z*1.3,Vector3.UP)
		3:
			camera_velocity=Vector3.ZERO
			camera.fov=clampf(float(settings.camera_fov)-6.0,45.0,90.0)
			camera.position=t+Vector3.BACK.rotated(Vector3.RIGHT,-orbit.y).rotated(Vector3.UP,orbit.x)*orbit.z
			camera.look_at(t,Vector3.UP)
	if camera_mode!=0: camera_spring_pos=camera.position
	camera_spring_pos.y=maxf(camera_spring_pos.y,world.height_at(camera_spring_pos.x,camera_spring_pos.z)+1.5)
	var shake=1.0 if settings.shake else 0.0
	shake*=float(settings.get("shake_strength",0.8))
	camera.position=camera_spring_pos+b*Vector3(sin(clock*109),cos(clock*87),0)*shake*(.16*combat.shake+float(f.boost)*.039)
	if cockpit_view.visible:
		cockpit_view.global_transform=camera.global_transform
		cockpit_view.update_instruments(f.speed,f.pos.y,f.heading,f.throttle)
	reset_camera_interpolation_if_pending()

func reset_camera_interpolation_if_pending() -> void:
	if not camera_reset_pending: return
	camera.reset_physics_interpolation()
	camera_reset_pending=false

# The optional position lets headless tests exercise the live cursor mapping.
func apply_mouse_aim(mouse_position=null):
	if state!="playing": return
	var size=get_viewport().get_visible_rect().size
	if size.x<1.0 or size.y<1.0: return
	var pointer=get_viewport().get_mouse_position() if mouse_position==null else Vector2(mouse_position)
	if pointer.x<0.0 or pointer.y<0.0 or pointer.x>=size.x or pointer.y>=size.y: return
	var offset=(pointer-size*.5)/(size*.5)
	var target_roll=clampf(offset.x*float(settings.roll),-1.0,1.0)
	var pitch_direction=-1.0 if settings.get("pitch_invert",false) else 1.0
	var target_pitch=clampf(-offset.y*float(settings.pitch)*pitch_direction,-1.0,1.0)
	if absf(controls.get("roll",0.0))<0.001: controls.roll=target_roll
	if absf(controls.get("pitch",0.0))<0.001: controls.pitch=target_pitch

func _process(dt):
	clock+=dt
	notice_time-=dt
	world.tick(dt,camera)
	graphics.tick(dt)
	sound.tick(dt)
	hud.refresh()
	panel.refresh()
````

### Skybreak/game/main.gd.uid

````text
uid://dcyqud6oj4mph
````

### Skybreak/game/main.tscn

````ini
[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://main.gd" id="1"]

[node name="Skybreak" type="Node3D"]
script = ExtResource("1")
````

### Skybreak/game/project.godot

````ini
config_version=5

[application]
config/name="Skybreak"
config/version="1.2.1"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.8", "Forward Plus")
config/icon="res://icon.svg"

[audio]
general/text_to_speech=true

[display]
window/size/viewport_width=1600
window/size/viewport_height=900
window/size/window_width_override=1280
window/size/window_height_override=720
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"
window/vsync/vsync_mode=1

[debug]
file_logging/enable_file_logging=true
file_logging/log_path="user://logs/skybreak.log"
file_logging/max_log_files=4

[physics]
common/physics_ticks_per_second=60
common/physics_interpolation=true

[rendering]
renderer/rendering_method="forward_plus"
rendering_device/driver.windows="vulkan"
textures/default_filters/anisotropic_filtering_level=2
lights_and_shadows/directional_shadow/size=2048
anti_aliasing/quality/screen_space_aa=1
````

## WP3 • Flight

### Skybreak/game/core/flight.gd

````gdscript
extends RefCounted

# Reduced-order flight dynamics. Pitch of the airframe and the flight path
# are integrated separately, so angle of attack also affects speed and lift.
var cfg
var pos: Vector3
var vel: Vector3
var basis: Basis
var speed: float
var pitch: float
var roll: float
var heading: float
var path_pitch: float
var aoa: float
var g: float
var throttle: float
var fuel: float
var hp: float
var engine: float
var wing: float
var armor: float
var gear: bool
var gear_pos: float
var stall: bool
var crashed: bool
var boost: bool
var reserve: float
var grounded: bool
var level = 1
var power = 1.0
var agility = 1.0
var held_alt = -1.0
var rates = Vector3.ZERO

func reset():
	pos = Vector3(0,420,1350)
	speed = 190.0
	vel = Vector3.FORWARD*speed
	basis = Basis.IDENTITY
	pitch = 0
	roll = 0
	heading = 0
	path_pitch = 0
	aoa = 0
	g = 1
	throttle = 0.48
	fuel = 1
	hp = 100
	engine = 1
	wing = 1
	armor = 1
	gear = false
	gear_pos = 0
	stall = false
	crashed = false
	boost = false
	reserve = 1
	grounded = false
	held_alt = -1
	rates = Vector3.ZERO

func step(dt,c,ground):
	if crashed: return
	if c.get("gear",false) and not grounded: gear = not gear
	gear_pos = move_toward(gear_pos,float(gear),dt*0.82)
	var a = Vector3(c.get("pitch",0),c.get("roll",0),c.get("yaw",0))
	var lever = c.get("throttle",0)
	if c.get("assist",false):
		if held_alt < 0: held_alt = pos.y
		var goal = clampf((maxf(held_alt,ground+160)-pos.y)*0.004,-0.18,0.25)
		a = Vector3(clampf((goal-pitch)*5,-1,1),clampf(-roll*2,-1,1),0)
		lever = clampf((0.54-throttle)*6,-1,1)
	else: held_alt = -1
	throttle = clampf(throttle+lever*dt*0.46,0,1)
	boost = c.get("boost",false) and reserve>0 and fuel>0 and not grounded
	reserve = clampf(reserve + dt*(-1.0/cfg.boost_time if boost else (0 if c.get("boost",false) else 0.105)),0,1)
	fuel = maxf(0,fuel-dt*(0.3+throttle+float(boost)*1.5)/cfg.fuel_seconds)
	rates = rates.lerp(a,1-exp(-dt*10.5))
	var grav = cfg.gravity
	var density = exp(-maxf(pos.y,0)/14000.0)
	var q = speed*speed*density/(cfg.stall_speed*cfg.stall_speed)
	var authority = clampf(q,0.15,1.0)*wing*agility
	var limit = cfg.g_limits[level]
	var rate_limit = (limit-1.0)*grav/maxf(30,speed)
	var rate = minf(cfg.pitch_rate*authority,rate_limit)
	roll = wrapf(roll+rates.y*cfg.roll_rate*authority*dt,-PI,PI)
	# Keep the bank while pitching through a turn. Arcade recenters after the
	# player releases both axes. Normal only recenters a shallow bank, which
	# leaves larger banks stable when the player releases the controls.
	if absf(a.y)<0.025 and absf(a.x)<0.025 and level<2:
		var bank_angle = absf(wrapf(roll,-PI,PI))
		if level == 0 or bank_angle < deg_to_rad(25.0):
			roll = lerp_angle(roll,0,dt*[1.6,0.58][level])
	var bank = sin(roll)
	var turn = bank*grav*[5.8,4.4,2.7][level]/maxf(65,speed)
	heading = wrapf(heading+(turn+rates.z*minf(cfg.yaw_rate*authority,rate_limit)+rates.x*bank*rate)*dt,-PI,PI)
	pitch += rates.x*cos(roll)*rate*dt
	if level<2 and absf(a.x)<0.02: pitch = lerpf(pitch,0,dt*[0.5,0.22][level])
	if pos.y > cfg.ceiling: pitch = move_toward(pitch,-0.12,dt*0.38)
	pitch = clampf(pitch,-1.39,1.39)
	aoa = pitch-path_pitch
	stall = not grounded and (q<1 or absf(aoa)>0.4)
	var attached = clampf(1.0-maxf(absf(aoa)-0.24,0)*2.8,0.15,1)
	var trim = clampf(q*wing,0,1)*cos(path_pitch)
	var lift = (trim+aoa*minf(q*2.5,38)*wing)*attached
	lift -= (1-cos(roll))*[0.03,0.22,0.8][level]
	g = clampf(lift,-limit*0.64,limit)
	var climb = (g-cos(path_pitch))*grav/maxf(speed,25)
	path_pitch = clampf(path_pitch+climb*dt,-1.49,1.49)
	if stall: pitch = move_toward(pitch,-0.42,0.34*dt)
	var thrust = engine*power*(throttle*cfg.thrust+float(boost)*cfg.boost_thrust)*sqrt(density) if fuel>0 else 0.0
	var drag = cfg.drag*density*speed*speed*(1+gear_pos*0.6+absf(aoa)*1.25+absf(bank)*0.12)
	if lever<0 and throttle<0.05: drag += 13.0
	speed = clampf(speed+dt*(thrust-drag-grav*sin(path_pitch)),0 if grounded else 21,415)
	basis = Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-roll)
	vel = Vector3(sin(heading)*cos(path_pitch),sin(path_pitch),-cos(heading)*cos(path_pitch))*speed
	pos += vel*dt
	if pos.y<=ground+1.705:
		var runway = absf(pos.x)<39 and absf(pos.z)<830
		if not grounded and (not runway or gear_pos<0.96 or vel.y < -9 or absf(roll)>0.24 or speed>138):
			crashed = true
			hp = 0
			return
		grounded = true
		pos.y = ground+1.7
		path_pitch = 0
		pitch = clampf(pitch,0,0.18)
		roll = 0
		if not runway: crashed = true
		if speed>78 and pitch>0.055:
			grounded = false
			path_pitch = pitch
			pos.y += 0.25
	else: grounded = false
````

### Skybreak/game/core/flight.gd.uid

````text
uid://cequqy51j0oqi
````

### Skybreak/game/tests/flight_test.gd

````gdscript
extends SceneTree

var checks = 0
var failures = 0
func check(test,label):
	checks += 1
	if not test:
		failures += 1
		printerr("FAIL ",label)

func make_flight(level):
	var f = preload("res://core/flight.gd").new()
	f.cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json")).flight
	f.level = level
	f.reset()
	return f

func bank_for(f,dt,frames):
	for i in range(frames): f.step(dt,{"roll":1.0},0)

func _initialize():
	var dt = 1.0/60.0
	for level in range(3):
		var f = make_flight(level)
		for i in range(600): f.step(dt,{},0)
		check(absf(f.pos.y-420)<0.1 and f.pos.z<0,"trim level="+str(level))
		for i in range(60): f.step(dt,{"roll":0.3,"pitch":1,"yaw":0.6},0)
		check(f.pos.y>420 and f.roll>0 and f.heading>0 and f.vel.x>0,"direction level="+str(level))
		check(f.g<=f.cfg.g_limits[level],"g clamp level="+str(level))
		for i in range(600): f.step(dt,{"assist":true},0)
		check(absf(f.roll)<0.03 and absf(f.pitch)<0.1,"assist level="+str(level))
		f.reset()
		f.speed = 50
		for i in range(12): f.step(dt,{},0)
		check(f.stall and f.vel.y<0,"stall entry level="+str(level))
		for i in range(180): f.step(dt,{"throttle":1},0)
		check(not f.stall and f.speed>f.cfg.stall_speed and f.speed<415,"stall recovery speed="+str(snappedf(f.speed,0.1))+" level="+str(level))
		f.reset()
		f.pos = Vector3(0,19.7,0)
		f.speed = 90
		f.gear = true
		f.gear_pos = 1
		f.step(dt,{},18)
		check(f.grounded and not f.crashed and absf(f.pos.y-19.7)<0.01,"safe landing level="+str(level))
		f.reset()
		f.step(dt,{},421)
		check(f.crashed,"terrain collision level="+str(level))

	# Pulling through a bank must not invoke roll auto-leveling.
	for level in [0,1]:
		var f = make_flight(level)
		bank_for(f,dt,25)
		# Let the filtered roll command settle while pitch remains engaged so
		# this assertion isolates auto-leveling from ordinary input momentum.
		for i in range(60): f.step(dt,{"pitch":0.1},0)
		var bank_before_pull = f.roll
		check(bank_before_pull>0.50 and bank_before_pull<0.90,"entry bank radians="+str(snappedf(bank_before_pull,0.01))+" level="+str(level))
		for i in range(60): f.step(dt,{"pitch":0.8},0)
		check(absf(f.roll-bank_before_pull)<0.06 and f.pitch>0.12,"bank preserved while pulling level="+str(level))

	# Normal holds a large bank after release, while a small bank eases to level.
	var normal = make_flight(1)
	bank_for(normal,dt,25)
	for i in range(60): normal.step(dt,{"pitch":0.1},0)
	var large_bank = normal.roll
	for i in range(120): normal.step(dt,{},0)
	check(absf(normal.roll)>deg_to_rad(25.0) and absf(normal.roll-large_bank)<0.10,"large Normal bank held radians="+str(snappedf(normal.roll,0.01)))
	var small = make_flight(1)
	bank_for(small,dt,12)
	var small_bank = absf(small.roll)
	for i in range(120): small.step(dt,{},0)
	check(small_bank>deg_to_rad(5.0) and small_bank<deg_to_rad(25.0),"small Normal bank starts in shallow range radians="+str(snappedf(small_bank,0.01)))
	check(absf(small.roll)<small_bank*0.65 and absf(small.roll)>deg_to_rad(1.0),"small Normal bank eases gradually start="+str(snappedf(small_bank,0.01))+" end="+str(snappedf(absf(small.roll),0.01)))

	# A steady Normal bank produces a stable quarter-turn in the measured window.
	var turn = make_flight(1)
	bank_for(turn,dt,25)
	for i in range(60): turn.step(dt,{"pitch":0.1},0)
	for i in range(480): turn.step(dt,{},0)
	var quarter_turn = absf(rad_to_deg(wrapf(turn.heading,-PI,PI)))
	check(quarter_turn>=80.0 and quarter_turn<=100.0,"90-degree turn measured="+str(snappedf(quarter_turn,0.1))+" degrees in 8.0 s")

	# Both assisted difficulties gently return pitch toward neutral after release.
	for level in [0,1]:
		var centered = make_flight(level)
		centered.pitch = 0.30
		var pitch_start = absf(centered.pitch)
		for i in range(120): centered.step(dt,{},0)
		check(absf(centered.pitch)<pitch_start*0.75,"pitch centering start="+str(snappedf(pitch_start,0.01))+" end="+str(snappedf(absf(centered.pitch),0.01))+" level="+str(level))

	# A deterministic 45-degree bank stays within five degrees while pulling for two seconds.
	var pull_bank = make_flight(1)
	pull_bank.roll = deg_to_rad(45.0)
	for i in range(120): pull_bank.step(dt,{"pitch":0.8},0)
	var pull_bank_error = absf(rad_to_deg(wrapf(pull_bank.roll-deg_to_rad(45.0),-PI,PI)))
	check(pull_bank_error<=5.0,"45-degree bank while pulling 2 seconds, drift="+str(snappedf(pull_bank_error,0.01))+" degrees")

	# On Normal, a released 45-degree bank holds within five degrees for three seconds.
	var held_bank = make_flight(1)
	held_bank.roll = deg_to_rad(45.0)
	for i in range(180): held_bank.step(dt,{},0)
	var held_bank_error = absf(rad_to_deg(wrapf(held_bank.roll-deg_to_rad(45.0),-PI,PI)))
	check(held_bank_error<=5.0,"Normal 45-degree released bank 3 seconds, drift="+str(snappedf(held_bank_error,0.01))+" degrees")

	# A released shallow 10-degree bank settles to within three degrees in five seconds.
	var settle_bank = make_flight(1)
	settle_bank.roll = deg_to_rad(10.0)
	for i in 300: settle_bank.step(dt,{},0)
	var settle_error = absf(rad_to_deg(settle_bank.roll))
	check(settle_error<=3.0,"Normal 10-degree released bank after 5 seconds="+str(snappedf(settle_error,0.01))+" degrees")

	# Pin the measured speed and bank to isolate each difficulty's turn response.
	var turn_ranges = [[6.0,10.0],[8.0,13.0],[13.0,20.0]]
	for level in 3:
		var measured_turn = make_flight(level)
		measured_turn.speed = 190.0
		measured_turn.roll = deg_to_rad(45.0)
		var turn_seconds = 0.0
		while absf(measured_turn.heading)<PI*0.5 and turn_seconds<21.0:
			measured_turn.step(dt,{"pitch":0.03} if level==0 else {},0)
			turn_seconds += dt
			measured_turn.speed = 190.0
			measured_turn.roll = deg_to_rad(45.0)
			measured_turn.pitch = 0.0
			measured_turn.path_pitch = 0.0
		var accepted = turn_seconds>=turn_ranges[level][0] and turn_seconds<=turn_ranges[level][1]
		check(accepted,"45-degree bank 90-degree turn difficulty="+str(level)+" measured="+str(snappedf(turn_seconds,0.01))+" seconds range="+str(turn_ranges[level]))

	# A deliberate pull-up raises pitch and flight path before stall recovery.
	var pullup = make_flight(1)
	for i in range(90): pullup.step(dt,{"pitch":1.0},0)
	check(pullup.pitch>0.20 and pullup.path_pitch>0.05 and pullup.pos.y>420.0 and pullup.pitch<0.65,"90-frame pull-up pitch="+str(snappedf(pullup.pitch,0.01))+" rad, path="+str(snappedf(pullup.path_pitch,0.01))+" rad, height="+str(snappedf(pullup.pos.y,0.1))+" m")

	# Begin on the runway, accelerate, rotate, and verify a clean liftoff.
	var takeoff = make_flight(1)
	takeoff.pos = Vector3(0,19.7,0)
	takeoff.speed = 70.0
	takeoff.throttle = 1.0
	takeoff.gear = true
	takeoff.gear_pos = 1.0
	takeoff.grounded = true
	for i in range(60): takeoff.step(dt,{"pitch":1.0,"throttle":1.0},18.0)
	check(not takeoff.crashed and not takeoff.grounded and takeoff.speed>78.0 and takeoff.pos.y>21.0,"60-frame takeoff speed="+str(snappedf(takeoff.speed,0.1))+" m/s, height="+str(snappedf(takeoff.pos.y,0.1))+" m")

	print("Flight checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
````

### Skybreak/game/tests/flight_test.gd.uid

````text
uid://cdxll4b34mq6e
````

## WP4 • Aircraft

### Skybreak/game/art/airframe_damage.gd

````gdscript
extends RefCounted
## Per-aircraft damage uniforms retain shared mesh and material resources.

static func apply(model: Node3D, health_fraction: float) -> void:
	var damage = 1.0 - clampf(health_fraction, 0.0, 1.0)
	if is_equal_approx(float(model.get_meta("airframe_damage", -1.0)), damage):
		return
	model.set_meta("airframe_damage", damage)
	for part in model.get_children():
		if part is MeshInstance3D and not part.name.begins_with("Plume") and not part.name.begins_with("HeatHaze"):
			part.set_instance_shader_parameter("damage_amount", damage)
````

### Skybreak/game/art/airframe_damage.gd.uid

````text
uid://cvgsfyuslhw1n
````

### Skybreak/game/art/cockpit.gd

````gdscript
extends Node3D
## Static single-seat interior. Its local origin is the pilot eye point, facing -Z.
## Attach this node independently of the external aircraft mesh and place its
## transform at player.position + player.basis * player.get_meta("cockpit").
## All coordinates below are metres relative to that eye point.

@export var eye_origin := Vector3.ZERO

var speed_needle: MeshInstance3D
var altitude_needle: MeshInstance3D
var heading_needle: MeshInstance3D
var power_bar: MeshInstance3D
var instruments: Node3D

var hull_material: StandardMaterial3D
var trim_material: StandardMaterial3D
var cyan_material: StandardMaterial3D
var gold_material: StandardMaterial3D
var screen_material: StandardMaterial3D
var glass_material: StandardMaterial3D

func _ready() -> void:
	_build_materials()
	_build_canopy_frame()
	_build_dashboard()
	_build_controls()
	_build_hud_glass()

func camera_origin() -> Vector3:
	return eye_origin

func update_instruments(speed_mps: float, altitude_m: float, heading_rad: float, power: float) -> void:
	if not is_instance_valid(speed_needle):
		return
	var speed_ratio := clampf(speed_mps / 500.0, 0.0, 1.0)
	var altitude_ratio := clampf(altitude_m / 10000.0, 0.0, 1.0)
	speed_needle.rotation.y = deg_to_rad(-135.0 + speed_ratio * 270.0)
	altitude_needle.rotation.y = deg_to_rad(-135.0 + altitude_ratio * 270.0)
	heading_needle.rotation.y = -wrapf(heading_rad, -PI, PI)
	var power_ratio := clampf(power, 0.0, 1.0)
	power_bar.scale.x = power_ratio
	power_bar.position.x = -0.245 + 0.125 * power_ratio

func _build_materials() -> void:
	hull_material = _material(Color("0b1825"), 0.65, 0.48)
	trim_material = _material(Color("26394b"), 0.72, 0.38)
	cyan_material = _material(Color("79eede"), 0.24, 0.3, Color("79eede"), 0.18)
	gold_material = _material(Color("ffb338"), 0.24, 0.38, Color("ffb338"), 0.11)
	screen_material = _material(Color("102b39"), 0.3, 0.28, Color("2b8e84"), 0.22)
	glass_material = _material(Color(0.13, 0.63, 0.67, 0.2), 0.0, 0.12, Color(0.13, 0.5, 0.54), 0.05)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	glass_material.cull_mode = BaseMaterial3D.CULL_DISABLED

func _material(color: Color, metallic: float, roughness: float, emission := Color.BLACK, energy := 0.0) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.metallic = metallic
	result.roughness = roughness
	if energy > 0.0:
		result.emission_enabled = true
		result.emission = emission
		result.emission_energy_multiplier = energy
	return result

func _box(parent: Node3D, label: String, size: Vector3, at: Vector3, material: Material, euler := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	instance.rotation = euler
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance

func _beam(parent: Node3D, label: String, start: Vector3, finish: Vector3, width: float, depth: float, material: Material) -> void:
	var direction := finish - start
	if direction.length_squared() < 0.0001:
		return
	var angle := atan2(direction.z, direction.y)
	_box(parent, label, Vector3(width, direction.length(), depth), (start + finish) * 0.5, material, Vector3(angle, 0.0, 0.0))

func _build_canopy_frame() -> void:
	var frame := Node3D.new()
	frame.name = "CanopyFrame"
	add_child(frame)
	for side in [-1.0, 1.0]:
		var lower := Vector3(side * 0.68, -0.50, -0.16)
		var upper := Vector3(side * 0.51, 0.31, -1.56)
		_beam(frame, "CanopySide", lower, upper, 0.060, 0.060, hull_material)
		_beam(frame, "CanopyInnerTrim", lower + Vector3(-side * 0.034, 0.0, 0.0), upper + Vector3(-side * 0.026, 0.0, 0.0), 0.018, 0.024, gold_material)
		_box(frame, "SideSill", Vector3(0.17, 0.105, 0.82), Vector3(side * 0.62, -0.51, -0.27), trim_material, Vector3(0.12, 0.0, side * -0.08))
		_box(frame, "CanopyLatch", Vector3(0.055, 0.08, 0.06), Vector3(side * 0.59, -0.40, -0.33), gold_material)
	_box(frame, "UpperBrow", Vector3(1.10, 0.058, 0.074), Vector3(0.0, 0.34, -1.58), hull_material)
	_box(frame, "BrowHighlight", Vector3(0.86, 0.014, 0.018), Vector3(0.0, 0.306, -1.535), trim_material)
	_box(frame, "LowerCrossmember", Vector3(1.22, 0.105, 0.12), Vector3(0.0, -0.91, -0.18), hull_material)

func _build_dashboard() -> void:
	instruments = Node3D.new()
	instruments.name = "FlightInstruments"
	instruments.position = Vector3(0.0, -0.42, -1.02)
	instruments.rotation.x = 0.34
	add_child(instruments)
	_box(instruments, "InstrumentPanel", Vector3(1.46, 0.18, 0.62), Vector3.ZERO, hull_material)
	_box(instruments, "PanelFrontLip", Vector3(1.35, 0.035, 0.06), Vector3(0.0, 0.095, -0.28), trim_material)
	_box(instruments, "PanelGoldEdge", Vector3(1.16, 0.013, 0.014), Vector3(0.0, 0.108, -0.245), gold_material)

	# Two physical dials provide moving speed and altitude needles.
	var dial_x := [-0.49, 0.49]
	for index in 2:
		var center_x: float = dial_x[index]
		var face := MeshInstance3D.new()
		face.name = "SpeedDial" if index == 0 else "AltitudeDial"
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.091
		cylinder.bottom_radius = 0.091
		cylinder.height = 0.018
		cylinder.radial_segments = 20
		face.mesh = cylinder
		face.material_override = trim_material
		face.position = Vector3(center_x, 0.107, 0.105)
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instruments.add_child(face)
		for tick in 9:
			var angle := lerpf(-2.35, 2.35, float(tick) / 8.0)
			var marker := Vector3(sin(angle) * 0.073, 0.124, 0.105 + cos(angle) * 0.073)
			_box(instruments, "DialTick", Vector3(0.012, 0.009, 0.024), Vector3(center_x + marker.x, marker.y, marker.z), cyan_material if tick % 2 == 0 else gold_material, Vector3(0.0, angle, 0.0))
		var needle := _box(instruments, "SpeedNeedle" if index == 0 else "AltitudeNeedle", Vector3(0.012, 0.012, 0.126), Vector3(center_x, 0.139, 0.105), gold_material if index == 0 else cyan_material)
		if index == 0:
			speed_needle = needle
		else:
			altitude_needle = needle

	# Heading and power readouts use compact illuminated plates below the dials.
	_box(instruments, "HeadingPlate", Vector3(0.37, 0.022, 0.105), Vector3(0.0, 0.112, -0.142), screen_material)
	var heading_mark := _box(instruments, "HeadingMarker", Vector3(0.018, 0.012, 0.065), Vector3(0.0, 0.132, -0.142), cyan_material)
	heading_needle = heading_mark
	_box(instruments, "PowerPlate", Vector3(0.29, 0.022, 0.065), Vector3(0.0, 0.112, 0.235), trim_material)
	power_bar = _box(instruments, "PowerBar", Vector3(0.25, 0.012, 0.025), Vector3(-0.12, 0.132, 0.235), gold_material)

	for side in [-1.0, 1.0]:
		var console := _box(instruments, "SideConsole", Vector3(0.19, 0.065, 0.29), Vector3(side * 0.68, 0.075, 0.02), trim_material)
		console.rotation.z = side * -0.13
		for key in 3:
			_box(instruments, "ConsoleSwitch", Vector3(0.025, 0.026, 0.045), Vector3(side * (0.62 + 0.055 * key), 0.123, 0.02), gold_material if key == 0 else cyan_material)

func _build_controls() -> void:
	var controls := Node3D.new()
	controls.name = "PilotControls"
	add_child(controls)
	# Short centre stick and side throttle stay below the forward sightline.
	_box(controls, "StickBoot", Vector3(0.16, 0.045, 0.18), Vector3(0.29, -1.07, 0.13), trim_material)
	_box(controls, "ControlStick", Vector3(0.038, 0.28, 0.040), Vector3(0.29, -0.90, 0.13), hull_material, Vector3(0.12, 0.0, -0.08))
	_box(controls, "StickGrip", Vector3(0.105, 0.068, 0.078), Vector3(0.28, -0.75, 0.11), trim_material)
	_box(controls, "StickButton", Vector3(0.028, 0.02, 0.025), Vector3(0.28, -0.712, 0.092), gold_material)
	_box(controls, "ThrottleBase", Vector3(0.12, 0.08, 0.30), Vector3(-0.56, -0.91, 0.08), hull_material)
	_box(controls, "ThrottleLever", Vector3(0.065, 0.22, 0.075), Vector3(-0.56, -0.77, 0.08), trim_material, Vector3(-0.16, 0.0, 0.0))
	_box(controls, "ThrottleGrip", Vector3(0.14, 0.072, 0.09), Vector3(-0.56, -0.65, 0.07), gold_material)
	for side in [-1.0, 1.0]:
		_box(controls, "Footwell", Vector3(0.31, 0.11, 0.30), Vector3(side * 0.43, -1.21, -0.12), hull_material)
		_box(controls, "RudderPedal", Vector3(0.22, 0.055, 0.08), Vector3(side * 0.43, -1.25, -0.22), trim_material)

func _build_hud_glass() -> void:
	# The combiner is small and low in the view so it never masks the horizon.
	_box(self, "HudCombiner", Vector3(0.37, 0.32, 0.012), Vector3(0.0, -0.24, -1.15), glass_material, Vector3(0.18, 0.0, 0.0))
	_box(self, "HudHorizon", Vector3(0.24, 0.009, 0.008), Vector3(0.0, -0.24, -1.158), cyan_material, Vector3(0.18, 0.0, 0.0))
	_box(self, "HudCenterMark", Vector3(0.025, 0.009, 0.008), Vector3(0.0, -0.28, -1.158), gold_material, Vector3(0.18, 0.0, 0.0))
	for side in [-1.0, 1.0]:
		_box(self, "HudWingMark", Vector3(0.055, 0.009, 0.008), Vector3(side * 0.13, -0.22, -1.158), cyan_material, Vector3(0.18, 0.0, 0.0))
````

### Skybreak/game/art/cockpit.gd.uid

````text
uid://4h3fjsr6jee4
````

### Skybreak/game/art/fleet.gd

````gdscript
extends RefCounted
## Skybreak's original fleet. A list of immutable meshes per livery is shared by all
## instances. Only the transforms of hinged pieces and plume lengths are animated.

const SKIN = preload("res://art/skin.gdshader")
const JET = preload("res://art/jet.gdshader")
const HEAT_HAZE = preload("res://art/heat_haze.gdshader")
const TYPES = ["Kestrel", "Wasp", "Vector", "Talon", "Atlas", "Manta", "Courier", "Spire", "Leviathan"]
const METAL = Color(0.58,0.61,0.65,0.5)
const STEEL = Color(0.27,0.30,0.34,0.5)
const VOID = Color(0.060,0.074,0.092,0.6)
const GLASS = Color(0.068,0.155,0.227,0.2)
const IVORY = Color(0.925,0.923,0.879,0.1)
const SEAM = Color(0.213,0.259,0.309,0.1)
const HOT = Color(1.0,0.40,0.09,0.3)
const WARM = Color(1.0,0.41,0.12,0.4)
const RED = Color(1.0,0.08,0.04,0.3)
const GREEN = Color(0.1,1.0,0.78,0.3)
const LED = Color(0.50,0.86,1.0,0.3)
const X = Vector3.RIGHT
const Y = Vector3.UP
const Z = Vector3.BACK
var cache = {}
var paint: Color
var trim: Color
var accent: Color
var skin: ShaderMaterial
var jet: ShaderMaterial
var heat_haze: ShaderMaterial
var heat_haze_mesh: ArrayMesh
var recipe: Dictionary
var batch: Batch
var simple = false

# Wind triangles clockwise, keeping smooth normals where neighboring skin panels meet.
class Batch:
	var vertex = PackedVector3Array()
	var normal = PackedVector3Array()
	var color = PackedColorArray()
	var origin: Vector3

	func _init(p = Vector3.ZERO):
		origin = p

	func tri(a: Vector3,b: Vector3,c: Vector3,col: Color,na: Vector3,nb: Vector3,nc: Vector3):
		var flip = (b-a).cross(c-a).dot(na+nb+nc)>0.0
		vertex.append(a-origin)
		vertex.append((c if flip else b)-origin)
		vertex.append((b if flip else c)-origin)
		normal.append(na)
		normal.append(nc if flip else nb)
		normal.append(nb if flip else nc)
		color.append(col)
		color.append(col)
		color.append(col)

	func face(a: Vector3,b: Vector3,c: Vector3,d: Vector3,col: Color,n: Vector3):
		var norm = (b-a).cross(d-a).normalized()
		if norm.length_squared()<0.1:
			norm = (c-b).cross(a-b).normalized()
		if norm.dot(n)<0.0:
			norm = -norm
		tri(a,b,c,col,norm,norm,norm)
		tri(a,c,d,col,norm,norm,norm)

	func mesh(material):
		var arrays = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertex
		arrays[Mesh.ARRAY_NORMAL] = normal
		arrays[Mesh.ARRAY_COLOR] = color
		var result = ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		result.surface_set_material(0,material)
		return result

func _init():
	skin = ShaderMaterial.new()
	skin.shader = SKIN
	jet = ShaderMaterial.new()
	jet.shader = JET
	heat_haze = ShaderMaterial.new()
	heat_haze.shader = HEAT_HAZE
	heat_haze_mesh = _make_heat_haze_mesh()
	# Tileable brushed alloy normal map with inset panel grooves and paired fasteners.
	var tex = Image.create(256,256,false,Image.FORMAT_RGBA8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 83251
	for v in 256:
		for u in 256:
			var dx = mini(u,256-u)
			var dy = mini(v,256-v)
			var seam = mini(dx,dy)
			var stud = (dx==4 and v%16<2) or (dy==4 and u%16<2)
			var groove = 0.33 if seam==0 else (0.58 if stud else rng.randf_range(0.947,1.0))
			var nx = (0.8 if u==1 else 0.2) if dx==1 else rng.randf_range(0.472,0.528)
			var ny = (0.8 if v==1 else 0.2) if dy==1 else rng.randf_range(0.472,0.528)
			tex.set_pixel(u,v,Color(nx,ny,1.0,groove))
	tex.generate_mipmaps()
	skin.set_shader_parameter("alloy",ImageTexture.create_from_image(tex))

func make(kind: String, team: int) -> Node3D:
	if not kind in TYPES:
		kind = "Scout"
	var key = kind+str(team)
	if not cache.has(key):
		_build(kind,team)
		cache[key] = recipe
	var data = cache[key]
	var model = Node3D.new()
	model.name = kind
	for field in ["exhausts","wingtips","cockpit"]:
		model.set_meta(field,data[field])
	var moving = []
	for part in data.parts:
		var node = MeshInstance3D.new()
		node.mesh = part.mesh
		node.name = part.name
		node.position = part.pos
		model.add_child(node)
		if part.name=="Distant":
			node.visibility_range_begin = data.range
			node.visibility_range_end = 9700.0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			node.visibility_range_end = data.range
			if part.name!="Body":
				moving.append([part.name,node])
			if part.name.begins_with("Plume") or part.name.begins_with("HeatHaze"):
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.set_meta("moving",moving)
	model.set_meta("cycle",0.0)
	animate(model,0.0,{},0.0,0.0)
	return model

func animate(model: Node3D, dt: float, controls: Dictionary, gear: float, power: float):
	var t = fmod(model.get_meta("cycle",0.0) + dt, TAU)
	model.set_meta("cycle",t)
	var powerup = bool(controls.get("boost",false))
	for item in model.get_meta("moving",[]):
		var node = item[1]
		match item[0]:
			"Left": node.rotation.x = float(controls.get("roll",0.0))*0.36
			"Right": node.rotation.x = -float(controls.get("roll",0.0))*0.36
			"Elevator": node.rotation.x = -float(controls.get("pitch",0.0))*0.38
			"Rudder": node.rotation.y = float(controls.get("yaw",0.0))*0.33
			"Gear":
				node.visible = gear>0.01
				node.rotation.x = (1.0-gear)*1.68
			"Rotor": node.rotation.y = t*29.0
			"Beacon": node.rotation.y = t*2.0
			"Prop": node.rotation.z = t*37.0
			"TailRotor": node.rotation.x = t*47.0
			"Nozzle":
				var size = 0.91+0.09*power+(0.045 if powerup else 0.0)
				node.scale = Vector3(size,size,1.0)
			"Plume":
				node.visible = power>0.16 or powerup
				node.scale.z = (6.7 if powerup else 0.13+pow(power,3.0)*3.0)*(1.0+0.055*sin(71.0*t))
			_:
				if item[0].begins_with("HeatHaze"):
					var strength = clampf((power-0.30)/0.70,0.0,0.72)
					if powerup:
						strength = 1.0
					node.visible = strength>0.0
					node.set_instance_shader_parameter("effect_strength",strength)
					var width = 0.88+0.12*strength
					node.scale = Vector3(width,width,1.12*(0.72+0.28*strength))

func _save(name: String):
	var material = heat_haze if name.begins_with("HeatHaze") else (jet if name=="Plume" else skin)
	recipe.parts.append({"name":name, "pos":batch.origin, "mesh":batch.mesh(material)})

func _make_heat_haze_mesh() -> ArrayMesh:
	# A normalized, low-segment envelope keeps the shader local to the exhaust.
	var rings = [Vector2(0.0,0.48),Vector2(0.26,0.73),Vector2(0.68,0.61),Vector2(1.18,0.28),Vector2(1.38,0.035)]
	var segments = 10
	var vertices = PackedVector3Array()
	var normals = PackedVector3Array()
	for ring_index in rings.size()-1:
		var a = rings[ring_index]
		var b = rings[ring_index+1]
		for segment in segments:
			var angle_a = TAU*segment/segments
			var angle_b = TAU*(segment+1)/segments
			var p0 = Vector3(cos(angle_a)*a.y,sin(angle_a)*a.y,a.x)
			var p1 = Vector3(cos(angle_b)*a.y,sin(angle_b)*a.y,a.x)
			var p2 = Vector3(cos(angle_b)*b.y,sin(angle_b)*b.y,b.x)
			var p3 = Vector3(cos(angle_a)*b.y,sin(angle_a)*b.y,b.x)
			for point in [p0,p1,p2,p0,p2,p3]:
				vertices.append(point)
				normals.append(Vector3(point.x,point.y,0.12).normalized())
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,heat_haze)
	return mesh

func _build(kind,team):
	paint = Color("eae8da") if team==1 else Color("8d9cab")
	trim = Color("28394c") if team==1 else Color("353b48")
	accent = Color("ff8318") if team==1 else Color("f0452b")
	if team==2:
		accent = Color("ffd224")
	if kind=="Wasp":
		paint = Color("b2aa89") if team==0 else Color("8fb6c9")
	elif kind=="Vector":
		paint = Color("616981") if team==0 else Color("748fa4")
	elif kind=="Talon":
		paint = Color("ccd0cc")
	elif kind=="Leviathan":
		paint = Color("636f7c")
	paint.a = 0.1
	trim.a = 0.1
	accent.a = 0.1
	recipe = {"parts":[],"range":245.0,"exhausts":PackedVector3Array(),"wingtips":PackedVector3Array(),"cockpit":Vector3(0,1.16,-3.45)}
	for distant in [false,true]:
		simple = distant
		batch = Batch.new()
		match kind:
			"Manta": _helicopter()
			"Spire": _spire()
			"Courier","Atlas","Leviathan": _heavy(kind)
			"Scout": _fallback()
			_: _fighter(kind)
		_save("Distant" if simple else "Body")

# Longitudinal sections use [z, half width, half height, y centre, optional colour].
# Curvature is estimated across adjacent sections for a smooth uninterrupted skin.
func _loft(sections, base: Color, offset=Vector3.ZERO, count=20, exponent=1.0):
	if simple:
		count = 7
	var rings = []
	var normals = []
	for j in sections.size():
		var s = sections[j]
		var row = PackedVector3Array()
		var ns = PackedVector3Array()
		var before = sections[maxi(j-1,0)]
		var after = sections[mini(j+1,sections.size()-1)]
		for i in count:
			var a = i*TAU/count
			var cx = signf(cos(a))*pow(absf(cos(a)),exponent)
			var cy = signf(sin(a))*pow(absf(sin(a)),exponent)
			var pt = Vector3(cx*s[1],cy*s[2]+s[3],s[0]) + offset
			var tangent = Vector3(cx*(after[1]-before[1]), cy*(after[2]-before[2])+after[3]-before[3], after[0]-before[0])
			var n = Vector3(signf(cx)*pow(absf(cx),2.0/exponent-1.0)/s[1], signf(cy)*pow(absf(cy),2.0/exponent-1.0)/s[2],0.0)
			n.z = -tangent.dot(n)/maxf(0.0001,tangent.z)
			row.append(pt)
			ns.append(n.normalized())
		rings.append(row)
		normals.append(ns)
		for i in count:
			var k = (i+1)%count
			if j==0 or j==sections.size()-1:
				var d = -Z if j==0 else Z
				batch.tri(offset+Vector3(0,s[3],s[0]),row[i],row[k],s[4] if s.size()>4 else base,d,d,d)
			if j==0:
				continue
			var col = before[4] if before.size()>4 else base
			var last = rings[j-1]
			var ln = normals[j-1]
			batch.tri(last[i],row[i],row[k],col,ln[i],ns[i],ns[k])
			batch.tri(row[k],last[k],last[i],col,ns[k],ln[k],ln[i])

# Add thin, circumferential access-panel breaks while retaining the lofted
# fuselage contour. The simplified LOD keeps its original lower section count.
func _panel_seams(sections: Array, stations: Array, half_width: float) -> Array:
	if simple:
		return sections
	var result: Array = []
	for i in sections.size():
		var section = sections[i]
		if not stations.has(float(section[0])) or i == 0 or i == sections.size()-1:
			result.append(section)
			continue
		var previous = sections[i-1]
		var following = sections[i+1]
		var before_t = (float(section[0])-half_width-float(previous[0])) / maxf(0.0001,float(section[0])-float(previous[0]))
		var after_t = (float(section[0])+half_width-float(section[0])) / maxf(0.0001,float(following[0])-float(section[0]))
		var before = [float(section[0])-half_width,
			lerpf(float(previous[1]),float(section[1]),before_t),
			lerpf(float(previous[2]),float(section[2]),before_t),
			lerpf(float(previous[3]),float(section[3]),before_t),SEAM]
		var after = [float(section[0])+half_width,
			lerpf(float(section[1]),float(following[1]),after_t),
			lerpf(float(section[2]),float(following[2]),after_t),
			lerpf(float(section[3]),float(following[3]),after_t)]
		if section.size()>4:
			after.append(section[4])
		result.append(before)
		result.append(after)
	return result

# A tapered barrel of arbitrary orientation, used for the wheel hubs and moving parts.
func _tube(a: Vector3,b: Vector3,r: float,r2: float,col: Color,n=10):
	var d = a.direction_to(b)
	var u = d.cross(Y if absf(d.y)<0.98 else X).normalized()
	var v = d.cross(u)
	for i in n:
		var f = TAU*i/n
		var g = TAU*(i+1)/n
		var p = u*cos(f)+v*sin(f)
		var q = u*cos(g)+v*sin(g)
		batch.face(a+p*r,a+q*r,b+q*r2,b+p*r2,col,p+q)
		batch.tri(a,a+p*r,a+q*r,col,-d,-d,-d)
		batch.tri(b,b+p*r2,b+q*r2,col,d,d,d)

func _block(c: Vector3,size: Vector3,col: Color):
	var a = X*size.x*0.5
	var b = Y*size.y*0.5
	var d = Z*size.z*0.5
	for k in [-1.0,1.0]:
		batch.face(c+k*a-b-d,c+k*a+b-d,c+k*a+b+d,c+k*a-b+d,col,k*X)
		batch.face(c+k*b-a-d,c+k*b+a-d,c+k*b+a+d,c+k*b-a+d,col,k*Y)
		batch.face(c+k*d-a-b,c+k*d+a-b,c+k*d+a+b,c+k*d-a+b,col,k*Z)


# Planform corners, skin normal and taper of a structural panel. A ruled surface
# lets the painted stripes share edges exactly with the metal beneath them.
func _panel(a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3,h: float,col: Color,bands=[]):
	var lo = -n*h
	var hi = n*h
	var tip = 0.39
	var stops = [[0.0,col]]
	if not simple:
		stops.append_array(bands)
	stops.append([1.0,col])
	for k in range(1,stops.size()):
		var p = stops[k-1][0]
		var q = stops[k][0]
		var shade = stops[k-1][1]
		for side in [-1.0,1.0]:
			var top = hi*side
			batch.face((a+top).lerp(b+top*tip,p),(a+top).lerp(b+top*tip,q),(d+top).lerp(c+top*tip,q),(d+top).lerp(c+top*tip,p),shade,n*side)
		batch.face((a+lo).lerp(b+lo*tip,p),(a+lo).lerp(b+lo*tip,q),(a+hi).lerp(b+hi*tip,q),(a+hi).lerp(b+hi*tip,p),shade,-Z)
		batch.face((d+lo).lerp(c+lo*tip,p),(d+lo).lerp(c+lo*tip,q),(d+hi).lerp(c+hi*tip,q),(d+hi).lerp(c+hi*tip,p),shade,Z)
	batch.face(b+lo*tip,c+lo*tip,c+hi*tip,b+hi*tip,col,b-a)
	batch.face(a+lo,d+lo,d+hi,a+hi,col,a-b)

func _stripe(a,b,c,d,shade,normal):
	if not simple:
		batch.face(a,b,c,d,shade,normal)

# Twin swept chevrons on tail and wings. Coordinates are local to each panel.
func _crest(o,x,y,n,col):
	for side in [-1.0,1.0]:
		var leg = x*side
		batch.face(o+y*0.55,o+leg*0.77-y*0.17,o+leg*0.74-y*0.46,o+y*0.22,col,n)
		batch.face(o+y*0.03,o+leg*0.50-y*0.46,o+leg*0.36-y*0.55,o-y*0.19,col,n)

func _wing(s,root,span,leading,tip,edge,back,level,thick,dihedral,colors=true):
	var a = Vector3(root*s,level,leading)
	var b = Vector3(span*s,level+dihedral,tip)
	var c = Vector3(span*s,level+dihedral,edge)
	var d = Vector3(root*s,level,back)
	var band = [[0.055,paint],[0.71,trim],[0.77,accent],[0.88,IVORY],[0.91,trim]] if colors else [[0.836,trim],[0.9,accent]]
	var cut = a.lerp(d,0.80)
	var cut2 = b.lerp(c,0.80)
	_panel(a,b,cut2,cut,Y,thick,trim if colors else paint,band)
	var save = batch
	if not simple:
		var av = a+Y*(thick+0.006)
		var bv = b+Y*(thick*0.39+0.006)
		var cv = c+Y*(thick*0.39+0.006)
		var dv = d+Y*(thick+0.006)
		_stripe(av,bv,bv.lerp(cv,0.065),av.lerp(dv,0.056),trim,Y)
		_stripe(av.lerp(dv,0.06),bv.lerp(cv,0.065),bv.lerp(cv,0.09),av.lerp(dv,0.075),accent,Y)
		for seg in [0.17,0.27,0.70]:
			var l = av.lerp(bv,seg)
			var r = dv.lerp(cv,seg)
			_stripe(l.lerp(r,0.1),l.lerp(r,0.78),l.lerp(r,0.78)+X*0.014,l.lerp(r,0.1)+X*0.014,SEAM,Y)
		# Two shallow access plates add readable scale cues on the near wing
		# without changing its silhouette or distant mesh.
		for station in [0.23,0.52]:
			var front0=av.lerp(bv,station)
			var front1=av.lerp(bv,station+0.075)
			var back0=dv.lerp(cv,station)
			var back1=dv.lerp(cv,station+0.075)
			var hatch_a=front0.lerp(back0,0.18)+Y*0.002
			var hatch_b=front1.lerp(back1,0.18)+Y*0.002
			var hatch_c=front1.lerp(back1,0.43)+Y*0.002
			var hatch_d=front0.lerp(back0,0.43)+Y*0.002
			batch.face(hatch_a,hatch_b,hatch_c,hatch_d,trim,Y)
			var inset_a=front0.lerp(back0,0.20)+Y*0.004
			var inset_b=front1.lerp(back1,0.20)+Y*0.004
			var inset_c=front1.lerp(back1,0.41)+Y*0.004
			var inset_d=front0.lerp(back0,0.41)+Y*0.004
			batch.face(inset_a,inset_b,inset_c,inset_d,paint.lerp(trim,0.28),Y)
		if colors:
			var center = av.lerp(bv,0.51).lerp(dv.lerp(cv,0.51),0.39)
			_crest(center,(bv-av)*0.135-Z*(tip-leading)*0.135,-Z*(edge-tip+back-leading)*0.087,Y,trim)
		_tube(b+Z*0.02,b+Z*0.19,thick*0.50,thick*0.50,GREEN if s>0 else RED,7)
		_tube(c-Z*0.16,c+Z*0.07,thick*0.43,thick*0.38,LED,7)
		batch = Batch.new((cut+cut2)*0.5)
	_panel(cut+Z*0.027,cut2+Z*0.027,c,d,Y,thick*0.86,paint,[[0.15,trim],[0.17,paint],[0.70,trim],[0.91,accent]])
	if not simple:
		_save("Left" if s<0 else "Right")
		batch = save

func _fin(s,base: Vector3,height: float,length: float,sweep: float,cant: float):
	var a = base
	var b = a+Vector3(cant*s,height,sweep)
	var d = a+Z*length
	var c = b+Z*length*0.36
	var n = Vector3(s,-cant/height,0.0).normalized()
	var hinge = a.lerp(d,0.75)
	var end = b.lerp(c,0.75)
	var thick = height*0.036
	_panel(a,b,end,hinge,n,thick,paint,[[0.21,trim],[0.76,IVORY],[0.80,accent],[0.95,trim]])
	var save = batch
	if not simple:
		var h = a.lerp(b,0.49).lerp(d.lerp(c,0.49),0.415)
		for side in [-1.0,1.0]:
			var u = (b-a-Z*sweep-n*side*thick*0.61)*0.34
			_crest(h+n*side*(thick*0.701+0.011),Z*length*0.186,u,n*side,IVORY)
		_tube(b,c,thick*0.42,thick*0.40,trim)
		_tube(c-Z*0.1,c+Z*0.025,thick*0.41,thick*0.38,LED)
		batch = Batch.new((hinge+end)*0.5)
	_panel(hinge+Z*0.026,end+Z*0.026,c,d,n,thick*0.76,trim,[[0.18,paint],[0.75,trim],[0.81,accent]])
	if not simple:
		_save("Rudder")
		batch = save

func _elevator(s,root,tip,base,reach,level,rise):
	var a = Vector3(s*root,level,base)
	var b = Vector3(s*tip,level+rise,base+reach*0.64)
	var c = Vector3(s*tip,level+rise,base+reach*0.97)
	var d = Vector3(s*(root+reach*0.18),level,base+reach)
	var save = batch
	if not simple:
		batch = Batch.new((a+b+c+d)*0.25)
	_panel(a,b,c,d,Y,reach*0.022,paint,[[0.63,trim],[0.7,accent],[0.78,trim]])
	if not simple:
		_save("Elevator")
		batch = save

func _landing(stride,front,rear,level,h):
	if simple:
		return
	var save = batch
	for side in [-1.0,0.0,1.0]:
		var p = Vector3(side*stride,level,front if side==0 else rear)
		batch = Batch.new(p)
		var foot = p-Y*h+Z*h*0.14
		_tube(p,foot,h*0.061,h*0.043,METAL)
		_tube(p+Z*h*0.5,p.lerp(foot,0.59),h*0.042,h*0.038,STEEL)
		var r = h*(0.23 if side==0 else 0.237)
		_tube(foot-X*r*0.35,foot+X*r*0.35,r,r,VOID,18)
		_tube(foot-X*r*0.38,foot+X*r*0.38,r*0.63,r*0.63,METAL,14)
		_tube(foot-X*r*0.43,foot+X*r*0.43,r*0.30,r*0.30,STEEL)
		_block(p-Y*h*0.21+X*side*h*0.1,Vector3(0.055,h*0.66,h*0.44),paint)
		_save("Gear")
	batch = save

func _outlet(p: Vector3,r: float):
	if simple:
		_tube(p-Z*r*0.85,p,r*1.10,r*0.94,STEEL,7)
		return
	var save = batch
	batch = Batch.new(p)
	for i in 18:
		var a = TAU*i/18.0
		var b = TAU*(i+1.0)/18.0
		var u = Vector3(cos(a),sin(a),0.0)*r
		var v = Vector3(cos(b),sin(b),0.0)*r
		var color = METAL if i%2==0 else STEEL
		batch.face(p+u*1.16-Z*r*0.91,p+v*1.16-Z*r*0.91,p+v,p+u,color,u+v)
		batch.face(p+u,p+v,p+v*0.9,p+u*0.9,METAL,Z)
		batch.face(p+u*0.9,p+v*0.9,p+v*0.83-Z*r*0.51,p+u*0.83-Z*r*0.51,VOID,-u-v)
	_tube(p-Z*r*0.6,p-Z*r*0.35,r*0.88,r*0.88,WARM,24)
	_tube(p-Z*r*0.31,p-Z*r*0.25,r*0.73,r*0.73,HOT,24)
	_tube(p-Z*r*0.20,p-Z*r*0.15,r*0.51,r*0.51,LED,24)
	_save("Nozzle")
	batch = Batch.new(p)
	_loft([[-0.18,r*0.8,r*0.8,0.0],[0.22,r*0.66,r*0.66,0.0],[0.68,r*0.49,r*0.49,0.0],[1.0,0.006,0.006,0.0]],HOT,p,14)
	_save("Plume")
	batch = save
	recipe.parts.append({"name":"HeatHaze"+str(recipe.exhausts.size()),"pos":p,"mesh":heat_haze_mesh})
	recipe.exhausts.append(p)

func _cockpit(length=1.0):
	var frame = [
		[-5.82,0.046,0.06,0.28],[-5.4,0.30,0.19,0.425],[-4.92,0.434,0.327,0.552],
		[-4.52,0.51,0.435,0.649],[-4.41,0.519,0.45,0.671,trim],[-4.32,0.532,0.47,0.684],
		[-3.81,0.57,0.515,0.729],[-3.33,0.573,0.522,0.742],[-2.85,0.547,0.495,0.721],
		[-2.35,0.443,0.425,0.697],[-2.19,0.403,0.397,0.68,trim],[-1.96,0.34,0.336,0.656,paint],[-1.29,0.156,0.224,0.595,paint]]
	for k in frame:
		k[0] *= length
	_loft(frame,GLASS,Vector3.ZERO,28)
	if simple:
		return
	for s in [-1.0,1.0]:
		for i in range(2,frame.size()-1):
			var p = frame[i]
			var q = frame[i+1]
			var u = Vector3(p[1]*s,p[3],p[0])
			var v = Vector3(q[1]*s,q[3],q[0])
			_tube(u,v,0.045,0.045,trim,6)
			_tube(u-Y*0.043,v-Y*0.043,0.033,0.033,accent,6)


func _fighter(kind):
	var compact = kind=="Wasp"
	var delta = kind=="Vector"
	var fork = kind=="Talon"
	var length = 0.86 if compact else (1.1 if fork else 1.0)
	recipe.cockpit = Vector3(0,1.16,-3.45*length)
	var width = 0.91 if compact else 1.0
	var body = [
		[-8.0,0.018,0.019,-0.26,trim],[-7.62,0.133,0.111,-0.202,trim],[-7.12,0.259,0.237,-0.15,trim],
		[-6.30,0.42,0.376,-0.083,accent],[-6.15,0.441,0.396,-0.063],[-5.41,0.509,0.49,-0.029],
		[-4.46,0.625,0.584,0.029],[-3.56,0.672,0.638,0.068],[-2.51,0.741,0.686,0.071],
		[-1.91,0.894,0.704,0.071],[-0.85,1.08,0.712,0.067],[0.76,1.196,0.675,0.054],
		[2.2,1.24,0.595,0.03],[3.91,1.184,0.53,0.016],[5.21,0.97,0.452,-0.016],
		[5.87,0.78,0.337,-0.026,trim],[6.25,0.511,0.23,-0.073,trim],[6.95,0.152,0.16,-0.1,STEEL]]
	# Narrow dark breaks around service access zones add a readable panel scale
	# to the otherwise broad fuselage while preserving its smooth lofted contour.
	body = _panel_seams(body,[-4.46,-0.85,3.91],0.028)
	for p in body:
		p[0] *= length
		p[1] *= width
	_loft(body,paint,Vector3.ZERO,30,0.84)
	_cockpit(length)
	_loft([[-1.98*length,0.22,0.19,0.746],[-1.62*length,0.352,0.248,0.692],[-0.44,0.368,0.22,0.628],[2.1,0.298,0.206,0.544],[4.77,0.18,0.15,0.359],[5.38,0.031,0.041,0.38]],trim,Vector3.ZERO,16)
	if not simple:
		_tube(Vector3(0,0.87,-0.8),Vector3(0,0.596,3.74),0.05,0.023,accent,8)
		for j in 3:
			_block(Vector3(0,0.833-j*0.019,-0.20+j*0.36),Vector3(0.4,0.025,0.103),accent)
	var span = 5.05 if compact else (6.6 if delta else (6.27 if fork else 5.9))
	var end = 3.04 if compact else (5.15 if delta else (2.02 if fork else 3.35))
	for s in [-1.0,1.0]:
		var pod = Vector3(s*(0.633 if compact else 0.94),-0.129,0.0)
		var front = -2.25*length
		var rear = 6.68*length
		var size = (0.56 if compact else 0.691)
		_loft([[front,0.465,0.465,0.009,trim],[front+0.17,0.504,0.499,0.02,accent],[front+0.25,0.514,0.51,0.032],[-0.59,size*0.98,0.591,0.059],[0.97,size*1.1,0.667,0.045],[3.27,size*1.04,0.685,0.022],[4.78*length,size*0.992,0.652,0.028],[5.35*length,size*0.98,0.64,0.014,trim],[5.58*length,size*0.983,0.643,0.015,STEEL],[rear-0.39,size*0.969,size*0.969,0.0,STEEL]],paint,pod,22,0.81)
		if not simple:
			_loft([[front-0.024,0.39,0.39,0.017],[front+0.01,0.397,0.397,0.019]],VOID,pod,18,0.76)
			for j in 7:
				var k = 1.78+0.121*j
				_tube(pod+Vector3(-0.19,0.696,k),pod+Vector3(0.19,0.696,k),0.036,0.036,trim,5)
			for j in 3:
				var k = 4.74+0.174*j
				_tube(pod+Vector3(-0.21,0.67,k),pod+Vector3(0.21,0.67,k),0.045,0.045,accent,5)
		_outlet(pod+Z*rear,size*0.848)
		# Broad shoulder fairing flows into swept main wing and rear spine.
		_panel(Vector3(s*0.43,0.111,-4.92*length),Vector3(s*1.91,0.24,-0.34),Vector3(s*1.91,0.155,3.75),Vector3(s*0.54,0.126,5.81*length),Y,0.121,paint,[[0.72,trim],[0.815,accent],[0.886,paint]])
		if delta:
			_wing(s,0.996,span,-2.08,3.79,end,5.28,0.137,0.18,-0.08)
			_elevator(s,0.88,2.49,-2.18,1.91,0.26,0.125)
		elif compact:
			_wing(s,0.84,span,-1.24,1.39,end,3.60,0.167,0.113,0.093)
			_elevator(s,0.69,3.28,3.44,2.82,0.094,-0.223)
		elif fork:
			_wing(s,0.87,span,0.597,-0.09,end,4.51,0.159,0.153,-0.08)
			_elevator(s,1.09,4.39,4.45,3.36,0.13,0.21)
		else:
			_wing(s,1.0,span,-1.716,1.93,end,4.14,0.165,0.145,-0.162)
			_elevator(s,1.03,3.85,4.072,3.4,0.14,-0.208)
		if not simple:
			recipe.wingtips.append(Vector3(s*span,0.0,end))
			# Narrow livery stripe under the glass follows the fuselage cross sections.
			for k in range(4,10):
				var p = body[k]
				var q = body[k+1]
				var u = Vector3((p[1]+0.008)*s,p[3],p[0])
				var v = Vector3((q[1]+0.008)*s,q[3],q[0])
				_stripe(u+Y*0.129,v+Y*0.14,v-Y*0.09,u-Y*0.09,trim,s*X)
				_stripe(u-Y*0.09,v-Y*0.09,v-Y*0.145,u-Y*0.145,accent,s*X)
			for j in 5:
				var r = Vector3(s*0.652*width,0.21,(-3.84+j*0.091)*length)
				_block(r,Vector3(0.049,0.15,0.036),trim)
		if not compact:
			_fin(s,Vector3(s*1.1,0.249,2.76*length),1.93 if delta else 2.44,3.77*length,2.08*length,1.41 if delta else 0.885)
	if compact:
		_fin(1.0,Vector3(0,0.40,2.38),2.54,3.70,1.99,0.0)
	_landing(1.07,-3.32,1.72,-0.44,1.022)


func _propeller(p: Vector3,r: float):
	var save = batch
	batch = Batch.new(p)
	_tube(p-Z*r*0.23,p+Z*r*0.09,r*0.05,r*0.18,trim,14)
	for i in 5:
		var d = X.rotated(Z,i*TAU/5.0)
		var q = d.cross(Z)
		_panel(p,p+d*r+q*r*0.074,p+d*r+q*r*0.149,p+q*r*0.125,Z,r*0.019,trim,[[0.86,accent]])
	_save("Prop")
	batch = save

func _heavy(kind):
	var boss = kind=="Leviathan"
	var cargo = kind=="Courier"
	var m = 2.6 if boss else (0.81 if cargo else 1.0)
	var w = 1.14 if cargo else (1.21 if boss else 0.79)
	var span = (19.3 if boss else (15.0 if cargo else 17.5))*m
	recipe.range = 425.0*m
	var forms = [[-13.8,0.095,0.108,0.0,trim],[-13.42,0.88,0.68,-0.04,trim],[-12.53,1.42,1.03,-0.071],[-11.13,1.78,1.59,0.12],[-9.6,1.85,1.83,0.16],[-6.4,1.94,1.91,0.13],[-5.8,1.94,1.91,0.13,accent],[-5.25,1.94,1.91,0.13],[3.62,1.9,1.86,0.15],[6.67,1.79,1.52,0.31,trim],[7.55,1.64,1.41,0.46],[10.42,0.912,0.912,0.85],[13.72,0.21,0.31,1.07,trim]]
	for p in forms:
		p[0] *= m
		p[1] *= m*w
		p[2] *= m
		p[3] *= m
	_loft(forms,paint,Vector3.ZERO,20,0.74)
	var glass = [[-12.48,0.69,0.25,0.77],[-11.65,1.36,0.54,1.02],[-10.64,1.53,0.66,1.25,trim],[-10.07,1.54,0.66,1.23],[-8.27,1.46,0.47,1.28]]
	for p in glass:
		p[0] *= m
		p[1] *= m*w
		p[2] *= m
		p[3] *= m
	_loft(glass,GLASS,Vector3.ZERO,18,0.69)
	for s in [-1.0,1.0]:
		var top = 1.17 if cargo else 0.15
		var end = 3.93 if cargo else (7.28 if boss else 9.68)
		_wing(s,m,span,(-3.61 if cargo else -6.97)*m,(end-2.57)*m,end*m,4.19*m,top*m,0.42*m,0.37*m)
		if not simple:
			recipe.wingtips.append(Vector3(span*s,top*m,end*m))
			for j in 13:
				var p = Vector3(s*1.86*w,0.53,-7.76+0.88*j)*m
				_block(p,Vector3(0.33,0.42,0.42)*m,trim)
				_block(p+X*s*0.043*m,Vector3(0.33,0.26,0.26)*m,LED if boss else GLASS)
		if boss:
			var p = Vector3(5.35*s,0.38,0.54)*m
			_loft([[-6.31*m,0.31*m,0.35*m,0.0,trim],[-3.22*m,1.27*m,0.93*m,0.0],[4.2*m,1.39*m,1.14*m,0.0,accent],[4.8*m,1.35*m,1.12*m,0.0],[8.66*m,1.12*m,0.99*m,0.0],[11.76*m,0.65*m,0.7*m,0.3*m]],paint,p,14,0.52)
			_fin(s,Vector3(s*5.35,0.94,6.32)*m,4.62*m,5.32*m,3.11*m,1.34*m)
			_elevator(s,1.2*m,8.44*m,7.51*m,5.52*m,1.0*m,0.42*m)
			_panel(Vector3(s*1.61,0.44,-9.8)*m,Vector3(s*7.31,0.38,-3.45)*m,Vector3(s*7.31,0.38,-2.32)*m,Vector3(s*1.61,0.44,-5.3)*m,Y,0.18*m,trim,[[0.74,accent]])
		else:
			_elevator(s,0.17*m,6.27*m,7.38*m,5.49*m,(5.09 if cargo else 1.37)*m,0.24*m)
		for j in (3 if boss else 2):
			var x = (8.0+3.05*j if boss else 4.33+3.81*j)*m
			var z = (-1.82+1.34*j if cargo else (-0.23+1.56*j if boss else -0.56+3.19*j))*m
			var p = Vector3(x*s,(top-0.74)*m,z)
			_loft([[-2.54*m,0.69*m,0.69*m,0.0,trim],[-2.31*m,0.78*m,0.78*m,0.0,accent],[-1.98*m,0.8*m,0.8*m,0.0],[1.35*m,0.77*m,0.77*m,0.0,trim],[2.32*m,0.61*m,0.61*m,0.0,STEEL]],paint,p,16)
			if cargo and not simple:
				_propeller(p-2.68*m*Z,1.79*m)
			elif not cargo:
				_outlet(p+2.79*m*Z,0.58*m)
	if not boss:
		_fin(1.0,Vector3(0,0.97,6.25)*m,4.44*m,6.29*m,3.16*m,0.0)
	_landing(1.45*m,-8.81*m,3.05*m,-1.14*m,2.15*m)

func _helicopter():
	_loft([[-5.12,0.047,0.063,-0.54,trim],[-4.79,0.64,0.56,-0.39],[-4.22,1.024,1.09,-0.15],[-2.48,1.25,1.29,-0.018],[-0.22,1.297,1.37,0.09],[1.37,1.26,1.28,0.15],[2.86,0.74,0.77,0.43,trim],[4.44,0.38,0.47,0.57],[7.63,0.221,0.27,0.88,accent],[8.4,0.17,0.22,0.97]],paint,Vector3.ZERO,16,0.83)
	_loft([[-4.96,0.26,0.21,-0.084],[-4.34,1.037,0.8,0.21],[-3.56,1.19,1.02,0.269],[-2.43,1.265,0.902,0.48,trim],[-1.97,1.23,0.83,0.46]],GLASS,Vector3.ZERO,16,0.67)
	for s in [-1.0,1.0]:
		_panel(Vector3(s,0,0),Vector3(3.49*s,-0.48,0.64),Vector3(3.49*s,-0.48,1.23),Vector3(s,0,1.58),Y,0.12,trim,[[0.67,accent]])
		_loft([[-1.57,0.39,0.36,0.0,trim],[-1.44,0.47,0.49,0.0],[0.77,0.521,0.459,0.0],[2.41,0.28,0.31,0.0,trim]],paint,Vector3(0.67*s,1.16,0),14)
		if not simple:
			for j in 3:
				_block(Vector3(s*1.23,0.49,-1.64+j*0.95),Vector3(0.175,0.74,0.80),GLASS)
			_tube(Vector3(s*0.53,-0.052,-4.93),Vector3(s*1.08,-0.063,-4.185),0.058,0.059,trim)
			_tube(Vector3(s*1.08,-0.063,-4.185),Vector3(s*1.272,0.032,-2.43),0.059,0.059,trim)
			_tube(Vector3(s*1.135,-0.071,-3.91),Vector3(s*0.76,1.16,-3.09),0.056,0.061,trim)
			_tube(Vector3(s*1.03,-1.1,-1.51),Vector3(s*1.31,-1.86,-1.51),0.073,0.067,STEEL)
			_tube(Vector3(s*1.03,-1.1,1.04),Vector3(s*1.31,-1.86,1.04),0.073,0.067,STEEL)
			_tube(Vector3(s*1.31,-1.86,-2.52),Vector3(s*1.31,-1.86,2.18),0.101,0.095,STEEL)
	_fin(1.0,Vector3(0,0.69,6.24),2.23,2.34,1.22,0.0)
	_tube(Y,Y*2.34,0.21,0.13,METAL)
	for tail in [true,false]:
		var save = batch
		var pivot = Vector3(0.33,1.67,7.83) if tail else Y*2.33
		var axis = X if tail else Y
		if not simple:
			batch = Batch.new(pivot)
		var r = 1.31 if tail else 7.65
		_tube(pivot-axis*0.23,pivot+axis*0.11,0.17,0.16,trim)
		for j in 4:
			var d = Z.rotated(axis,j*PI/2.0)
			var q = d.cross(axis)
			_panel(pivot,pivot+d*r,pivot+d*r+q*r*0.052,pivot+q*r*0.049,axis,0.033,trim,[[0.86,accent],[0.94,IVORY]])
		if not simple:
			_save("TailRotor" if tail else "Rotor")
			batch = save

func _spire():
	# Faceted shield tower, four-sided foundation and rotating beacon crown.
	_tube(Vector3.ZERO,Y*0.83,5.45,4.78,STEEL,8)
	_tube(Y*0.83,Y*3.29,3.81,2.68,paint,8)
	_tube(Y*3.29,Y*3.77,2.74,2.82,accent,8)
	_tube(Y*3.77,Y*4.43,2.82,2.43,trim,8)
	_tube(Y*4.43,Y*5.85,1.09,0.44,METAL,8)
	for i in 4:
		var u = X.rotated(Y,i*PI*0.5)
		_tube(u*4.54+Y*0.63,u*4.54+Y*2.53,0.61,0.45,trim,6)
		_tube(u*4.54+Y*2.53,u*4.54+Y*2.75,0.45,0.44,RED,6)
	var save = batch
	if not simple:
		batch = Batch.new(Y*5.82)
	_block(Y*6.34,Vector3(5.61,1.57,0.46),trim)
	_block(Y*6.34-Z*0.24,Vector3(5.17,1.14,0.047),accent)
	if not simple:
		for j in 11:
			_block(Y*6.34-Z*0.28+X*(j-5)*0.44,Vector3(0.12,1.01,0.08),HOT)
		_save("Beacon")
		batch = save

func _fallback():
	_loft([[-6.13,0.02,0.05,-0.14,trim],[-1.98,0.76,0.81,0],[2.37,0.87,0.72,0],[5.05,0.41,0.43,0]],paint,Vector3.ZERO,8)
	for s in [-1.0,1.0]:
		_panel(Vector3(0,0,-2.93),Vector3(4.9*s,0,2.42),Vector3(4.9*s,0,3.21),Vector3(0,0,3.79),Y,0.19,paint,[[0.73,accent]])
	_fin(1.0,Vector3(0,0.21,2.04),2.2,2.73,1.5,0.0)
````

### Skybreak/game/art/fleet.gd.uid

````text
uid://8da6cf3jtj1x
````

### Skybreak/game/art/fleet_test.gd

````gdscript
extends SceneTree
## Headless asset validation. Optional -- --photo requests a rendered study in user://.

const Fleet = preload("res://art/fleet.gd")

func _initialize():
	_check.call_deferred()

func _check():
	var fleet = Fleet.new()
	for kind in Fleet.TYPES+["Unknown"]:
		var model = fleet.make(kind,1)
		var near_count = 0
		var far_count = 0
		var heat_hazes: Array = []
		for child in model.get_children():
			var triangles = child.mesh.surface_get_array_len(0)/3
			if child.name=="Distant":
				far_count += triangles
			else:
				near_count += triangles
			assert(child.mesh.get_aabb().size.is_finite())
			if child.name.begins_with("HeatHaze"):
				heat_hazes.append(child)
		assert(heat_hazes.size()==model.get_meta("exhausts").size(),kind+" has one heat-haze envelope per exhaust")
		for haze in heat_hazes:
			assert(not haze.visible,kind+" heat haze is hidden at idle")
			assert(is_zero_approx(float(haze.get_instance_shader_parameter("effect_strength"))),kind+" idle strength is zero")
			assert(haze.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,kind+" heat haze does not cast shadows")
			assert(haze.mesh.surface_get_material(0).shader==Fleet.HEAT_HAZE,kind+" heat haze uses its dedicated shader")
		assert(far_count>0 and far_count<near_count)
		fleet.animate(model,0.016,{"yaw":1.0,"pitch":1.0,"roll":1.0,"boost":true},1.0,1.0)
		for haze in heat_hazes:
			assert(haze.visible,kind+" heat haze is enabled during boost")
			assert(is_equal_approx(float(haze.get_instance_shader_parameter("effect_strength")),1.0),kind+" boost uses full heat-haze strength")
			assert(haze.scale.x<=1.001 and haze.scale.z<=1.121,kind+" heat haze remains bounded around exhaust")
		fleet.animate(model,0.0,{},0.0,0.65)
		for haze in heat_hazes:
			assert(haze.visible,kind+" heat haze is enabled at high throttle")
			assert(is_equal_approx(float(haze.get_instance_shader_parameter("effect_strength")),0.5),kind+" heat haze strength follows throttle")
		fleet.animate(model,0.0,{},0.0,0.30)
		for haze in heat_hazes:
			assert(not haze.visible,kind+" heat haze stays off below threshold")
			assert(is_zero_approx(float(haze.get_instance_shader_parameter("effect_strength"))),kind+" below-threshold strength is zero")
		fleet.animate(model,0.016,{"yaw":1.0,"pitch":1.0,"roll":1.0,"boost":true},1.0,1.0)
		if kind in ["Kestrel","Wasp","Vector","Talon"]:
			var body_colors: PackedColorArray = model.get_node("Body").mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
			var panel_seam_vertices = 0
			for color in body_colors:
				if absf(color.r-Fleet.SEAM.r)<0.01 and absf(color.g-Fleet.SEAM.g)<0.01 and absf(color.b-Fleet.SEAM.b)<0.01:
					panel_seam_vertices += 1
			assert(panel_seam_vertices >= 500, kind+" full-detail fuselage has three access-panel seams")
		if kind=="Kestrel":
			assert(model.get_node("Left").rotation.x>0 and model.get_node("Right").rotation.x<0)
			assert(abs(model.get_node("Rudder").rotation.y)>0.1)
			assert(model.get_node("Gear").visible and model.get_node("Plume").scale.z>3.0)
			assert(model.get_meta("wingtips").size()==2 and model.get_meta("exhausts").size()==2)
			var other = fleet.make(kind,1)
			assert(other.get_node("Body").mesh==model.get_node("Body").mesh)
			assert(not other.get_node("Gear").visible)
			fleet.animate(model,0.0,{"boost":true},0.0,0.0)
			assert(model.get_node("HeatHaze0").visible and not other.get_node("HeatHaze0").visible)
			assert(is_equal_approx(float(model.get_node("HeatHaze0").get_instance_shader_parameter("effect_strength")),1.0))
			assert(is_zero_approx(float(other.get_node("HeatHaze0").get_instance_shader_parameter("effect_strength"))))
			other.free()
		elif kind=="Manta":
			assert(abs(model.get_node("Rotor").rotation.y)>0.1)
		elif kind=="Courier":
			assert(abs(model.get_node("Prop").rotation.z)>0.1)
		print(model.name, "   near / far triangles   ",near_count," / ",far_count)
		model.free()
	if "--photo" in OS.get_cmdline_user_args():
		await _photo(fleet)
	print("Fleet checks passed")
	quit(0)

func _photo(fleet):
	var camera = Camera3D.new()
	root.add_child(camera)
	camera.fov = 37
	var world = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	world.environment = env
	root.add_child(world)
	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55,150,0)
	sun.light_energy = 1.68
	sun.shadow_enabled = true
	root.add_child(sun)
	for name in Fleet.TYPES:
		var subject = fleet.make(name,1 if name in ["Kestrel","Courier"] else 0)
		root.add_child(subject)
		fleet.animate(subject,0.017,{"boost":false},0.0,0.7)
		for angle in [0,1] if name=="Kestrel" else [0]:
			var scale = 1.0
			if name=="Atlas": scale = 2.38
			if name=="Leviathan": scale = 6.5
			if name=="Courier": scale = 1.8
			camera.position = (Vector3(13,7,-11) if angle==0 else Vector3(-2,5,17))*scale
			camera.look_at(Vector3(0,3.5,0) if name=="Spire" else Vector3.ZERO,Vector3.UP)
			for i in 4:
				await process_frame
			await RenderingServer.frame_post_draw
			var path = "user://air_"+name+str(angle)+".png"
			root.get_texture().get_image().save_png(path)
			print(ProjectSettings.globalize_path(path))
		subject.free()
````

### Skybreak/game/art/fleet_test.gd.uid

````text
uid://cmtgdf2aa71fe
````

### Skybreak/game/art/heat_haze.gdshader

````glsl
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
instance uniform float effect_strength = 0.0;
varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	float along = clamp(local_position.z / 1.38, 0.0, 1.0);
	float radius = mix(0.48, 0.73, smoothstep(0.0, 0.26, along));
	radius = mix(radius, 0.61, smoothstep(0.26, 0.68, along));
	radius = mix(radius, 0.035, smoothstep(0.68, 1.0, along));
	float radial = length(local_position.xy);
	float radial_mask = 1.0 - smoothstep(radius * 0.62, radius, radial);
	float axial_mask = smoothstep(0.0, 0.10, along) * (1.0 - smoothstep(0.80, 1.0, along));
	float strength = clamp(effect_strength, 0.0, 1.0);
	float mask = radial_mask * axial_mask * strength;
	vec2 ripple = vec2(
		sin(SCREEN_UV.y * 127.0 + TIME * 2.1),
		cos(SCREEN_UV.x * 103.0 - TIME * 1.7)
	) * 0.0040 * mask;
	ALBEDO = texture(screen_texture, SCREEN_UV + ripple).rgb;
	ALPHA = 0.54 * mask;
}
````

### Skybreak/game/art/heat_haze.gdshader.uid

````text
uid://clgu2n58vwnhb
````

### Skybreak/game/art/jet.gdshader

````glsl
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
varying vec3 lp;
void vertex() {
	lp = VERTEX;
}
void fragment() {
	float z = clamp(lp.z,0.0,1.0);
	float plume = (1.0-z)*(1.0-z);
	float pulse = sin(32.0*z-TIME*15.0) * 0.12;
	float facing = pow(abs(dot(NORMAL,VIEW)),0.62);
	vec3 col = mix(vec3(2.1,0.52,0.095),vec3(0.22,0.57,1.8), smoothstep(0.03,0.34,z));
	ALBEDO = col * (0.95 + pulse);
	ALPHA = plume * (0.11 + facing*0.59);
}
````

### Skybreak/game/art/jet.gdshader.uid

````text
uid://cgplo288678mb
````

### Skybreak/game/art/skin.gdshader

````glsl
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Each mesh is batched into one draw. Vertex alpha picks the surface finish.
uniform sampler2D alloy : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform float damage_amount = 0.0;
varying vec3 local_point;
varying vec3 local_normal;

float plate_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1,311.7))) * 43758.5453123);
}

float plate_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = plate_hash(cell);
	float b = plate_hash(cell + vec2(1.0,0.0));
	float c = plate_hash(cell + vec2(0.0,1.0));
	float d = plate_hash(cell + vec2(1.0,1.0));
	return mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
}

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	float finish = round(COLOR.a * 10.0);
	vec3 paint = pow(COLOR.rgb, vec3(2.2));
	ALBEDO = paint;
	METALLIC = 0.34;
	ROUGHNESS = 0.39;
	if (finish == 2.0) {
		// Deep blue interference coating with a warm reflection at grazing angles.
		float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0);
		METALLIC = 0.53;
		ROUGHNESS = 0.106;
		CLEARCOAT = 0.96;
		CLEARCOAT_ROUGHNESS = 0.12;
		ALBEDO = mix(paint, vec3(0.24,0.16,0.075),rim);
		EMISSION = vec3(0.08,0.28,0.41) * (0.04+rim*0.24);
	} else if (finish == 3.0 || finish == 4.0) {
		METALLIC = 0.0;
		EMISSION = paint * (finish == 3.0 ? 4.8 : 1.45);
	} else if (finish == 5.0) {
		METALLIC = 0.83;
		ROUGHNESS = 0.29;
	} else if (finish == 6.0) {
		METALLIC = 0.02;
		ROUGHNESS = 0.77;
	} else {
		vec3 n = abs(local_normal);
		vec2 planar = (n.y >= max(n.z, n.x)) ? local_point.xz : ((n.x >= n.z) ? local_point.yz : local_point.xy);
		vec2 uv = planar * vec2(0.59,0.44);
		vec4 detail = texture(alloy,uv);
		// Broad, quiet plate variation breaks up large paint areas without
		// adding texture files or competing with the aircraft's livery.
		float plate = plate_noise(planar * vec2(0.32,0.16));
		float fine_plate = plate_noise(planar * vec2(1.7,0.82));
		ALBEDO *= mix(0.48,1.055,detail.a);
		ALBEDO *= 0.965 + plate * 0.07;
		ROUGHNESS = clamp(0.35 + (plate - 0.5) * 0.12 + (fine_plate - 0.5) * 0.055 + 0.15 * (1.0-detail.a),0.26,0.64);
		vec3 t = dFdx(VERTEX);
		vec3 b = dFdy(VERTEX);
		vec2 du = dFdx(uv);
		vec2 dv = dFdy(uv);
		vec3 tangent = cross(b,NORMAL)*du.x + cross(NORMAL,t)*dv.x;
		vec3 bitan = cross(b,NORMAL)*du.y + cross(NORMAL,t)*dv.y;
		float sc = inversesqrt(max(1e-15,max(dot(tangent,tangent),dot(bitan,bitan))));
		NORMAL = normalize(NORMAL + ((detail.r - 0.5)*tangent + (detail.g - 0.5)*bitan) * sc * 0.42);
	}
	// Sparse soot and chipped paint grow as hull health falls.
	// The effect stays on painted surfaces so metal fittings and exhausts keep their finish.
	float damage = clamp(damage_amount, 0.0, 1.0);
	if (damage > 0.0 && finish == 1.0) {
		vec3 n = abs(local_normal);
		vec2 plane = (n.y >= max(n.z, n.x)) ? local_point.xz : ((n.x >= n.z) ? local_point.yz : local_point.xy);
		float patch = plate_noise(plane * vec2(0.72, 0.44) + vec2(17.3, 8.7));
		float edge = 0.86 - damage * 0.33;
		float scorch = smoothstep(edge - 0.065, edge + 0.065, patch) * smoothstep(0.10, 0.48, damage);
		float chips = smoothstep(0.70, 0.84, plate_noise(plane * 11.0 + vec2(4.1, 13.7))) * scorch;
		ALBEDO = mix(ALBEDO, mix(vec3(0.038, 0.032, 0.028), vec3(0.28, 0.30, 0.32), chips), scorch * 0.76);
		ROUGHNESS = mix(ROUGHNESS, 0.82 - chips * 0.27, scorch);
		METALLIC = mix(METALLIC, 0.16 + chips * 0.67, scorch);
	}
}
````

### Skybreak/game/art/skin.gdshader.uid

````text
uid://d1p30066npkq1
````

## WP5 • Archipelago

### Skybreak/game/world/bake.py

````python
"""Regenerate Skybreak's map and tileable detail texture. Needs NumPy and Pillow."""
from pathlib import Path
import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent
rng = np.random.default_rng(8708)

def smooth(v):
    t = np.clip(v, 0, 1)
    return t*t*(3-2*t)

def noise(x, z, n):
    # Periodic smooth value noise evaluated at arbitrary, optionally warped points.
    values = rng.normal(0, .73, (n, n))
    i = np.floor(x*n).astype(int)
    j = np.floor(z*n).astype(int)
    u, v = smooth(x*n-i), smooth(z*n-j)
    a = values[j % n, i % n]*(1-u) + values[j % n, (i+1) % n]*u
    b = values[(j+1) % n, i % n]*(1-u) + values[(j+1) % n, (i+1) % n]*u
    return a*(1-v)+b*v


def bake_map():
    gx = np.arange(-384, 385) * 24
    x, z = np.meshgrid(gx, gx)
    # Define rough land masses and break the coastlines with domain warping.
    def n(scale):
        return noise(x/(scale*64), z/(scale*64), 64)
    u = x+355*n(1330)+179*n(560)+77*n(240)+35*n(118)+16*n(47)
    v = z+260*n(1450)+172*n(580)+70*n(260)+42*n(90)+22*n(49)
    def peak(cx, cz, rx, rz, h, tilt=0):
        return h*(1-np.hypot((u-cx+tilt*(v-cz))/rx, (v-cz)/rz))

    h = np.maximum.reduce([
        peak(-3100,-1200,2100,3420,960,-.34), peak(-2150,-3200,1720,1900,1185),
        peak(-4420,-4180,2300,3300,1310), peak(-6100,-3500,1400,1710,927),
        peak(-6040,1020,1380,2150,840,-.27), peak(-3050,980,1800,1300,835),
        peak(-2300,2330,1260,1670,830), peak(-1700,4500,2800,1500,995),
        peak(1400,5450,1870,1800,1190,.34), peak(4510,5910,2415,1450,950),
        peak(-1200,-6540,2700,1330,1190,.54), peak(1440,-7060,2080,1300,1420),
        peak(5270,-5600,2170,1950,1010,-.13), peak(3620,-3550,1540,2230,770,.21),
        peak(2300,-3030,1190,1430,413,-.19), peak(5230,-1520,1750,2340,1030),
        peak(3480,650,1620,1660,865,.54), peak(6560,2400,1370,2270,840,.48),
        peak(1790,2640,1020,1280,415), peak(-5620,5440,1360,1440,880,.37),
        peak(50,0,810,1330,165,-.07), peak(1210,-920,800,1200,304,.18),
        peak(650,-2080,480,630,271), peak(-1200,-450,1220,1860,244),
        peak(-3990,3130,930,690,305), peak(840,1300,450,400,193),
        peak(1280,-1670,530,700,315), peak(2080,650,580,1040,311),
        peak(3010,3090,490,1280,345,.16), peak(-60,-3900,760,630,349),
    ])
    # Add eroded ridges with sharper detail on the upper slopes.
    ridge = 0
    for size, amp in [(1150,196),(600,120),(290,65),(140,37),(65,16),(28,6)]:
        ridge += (.39-np.abs(noise(u/(64*size),v/(64*size),64)))*amp
    h = h+ridge*smooth((h+110)/520)+n(120)*10+n(35)*4
    # A drowned river in the western mountains with sandbanks and oxbows.
    river = -1350-305*np.sin(z/490)-144*np.cos(z/214)-27*np.cos(z/68)
    banks = np.abs(x-river)-83-32*np.sin(z/201)
    h = np.minimum(h, (banks*.17+np.maximum(banks-150,0)*.46+n(77)*3)
                   +np.maximum(np.abs(z+980)-2180,0)*.6)
    # Keep the approach lane open and grade open pads with blends at the edges.
    h = np.minimum(h, 44+np.maximum(np.abs(x)-300,0)*.62+np.maximum(np.abs(z+470)-4300,0)*.67+n(250)*19)
    def pad(cx, cz, width, length, level, feather):
        nonlocal h
        d = np.hypot(np.maximum(np.abs(x-cx)-width,0), np.maximum(np.abs(z-cz)-length,0))
        h = level+(h-level)*smooth(d/feather)
    pad(20, 0, 300, 916, 18, 268)
    pad(1150, -900, 396, 442, 13, 235)
    pad(2200, -3500, 383, 382, 35, 347)
    h = np.minimum(h, (8900-np.maximum(np.abs(x),np.abs(z)))*.52)
    h = np.clip(h,-120.,1950.)
    pixels = np.rint((h+128)*16).astype(np.uint16)
    wet = np.clip(130+84*n(870)+42*n(220)+27*n(125)+19*n(51),1,254)
    Image.fromarray(np.stack([pixels//256,pixels%256,wet],axis=-1).astype(np.uint8)).save(OUT/'relief.png')


def bake_detail():
    a = np.arange(1024)/1024
    x, z = np.meshgrid(a,a)
    channels = []
    for start, gain in [(5,.63), (14,.79), (32,.85)]:
        tex = sum(noise(x,z,start*2**i)*gain**i for i in range(6))
        tex = (tex-tex.mean())/tex.std()
        channels.append(np.clip(127+tex*42,0,255).astype(np.uint8))
    Image.fromarray(np.stack(channels,axis=-1)).save(OUT/'detail.png')


if __name__ == '__main__':
    bake_map()
    bake_detail()
````

### Skybreak/game/world/cloud.gdshader

````glsl
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
uniform vec3 cloud_light;
uniform vec3 shadow;
uniform vec3 sun_dir;
uniform float density;
uniform float layer;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	vec3 ray = wp - CAMERA_POSITION_WORLD;
	vec2 uv = wp.xz * (0.000075+layer*.000031)+TIME*vec2(.00053,.00021)+layer*.31;
	vec3 a = texture(detail,uv).rgb;
	vec3 b = texture(detail,uv*3.97-TIME*vec2(.00032,.00042)).rgb;
	float f = a.r*.48 + a.g*.23 + b.r*.16 + b.b*.07 + a.b*.06;
	float rim = max(dot(normalize(ray),sun_dir),0.0);
	float fog = 1.0-smoothstep(3000.,14000.,length(ray));
	float coverage = smoothstep(.605-.39*density,.75-.22*density,f);
	float light = clamp(.25+.90*(a.g-b.r)+rim*.3 + float(ray.y<0.)*.5,.0,1.0);
	ALBEDO = mix(shadow,cloud_light,light)+pow(rim,20.)*(1.-coverage)*vec3(.77,.41,.22)*(1.-density);
	ALPHA = coverage*fog*smoothstep(8.,110.,abs(ray.y))*.92;
}
````

### Skybreak/game/world/cloud.gdshader.uid

````text
uid://dmaluyt5n8vhs
````

### Skybreak/game/world/detail.png.import

````ini
[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://bu72k55ldopyc"
path="res://.godot/imported/detail.png-204eba1ae168f7db26f4baf714b7c02f.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://world/detail.png"
dest_files=["res://.godot/imported/detail.png-204eba1ae168f7db26f4baf714b7c02f.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/high_quality_mode=0
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
mipmaps/preserve_alpha_test_coverage=false
mipmaps/alpha_test_threshold=0.5
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
````

### Skybreak/game/world/islands.gd

````gdscript
extends Node3D
## Fixed-point relief feeds both the GPU mesh and flight collision. Each grid
## cell splits along the same diagonal as Godot's PlaneMesh.
var Relief: Texture2D
var Detail: Texture2D
var period = 600.0
var phase = 0.0
var sky_clock = 0.0
var cycling = false
var options = {}
const LandShader = preload("res://world/land.gdshader")
const SkyShader = preload("res://world/sky.gdshader")
const WaterShader = preload("res://world/sea.gdshader")
const CloudShader = preload("res://world/cloud.gdshader")
const ShapeShader = preload("res://world/structures.gdshader")
const Buildings = preload("res://world/scenery.gd")
const HDR = ["res://world/kloppenheim_06_puresky.hdr", "res://world/kloofendal_48d_partly_cloudy_puresky.hdr"]
const SPACING := 24.0
const MAP_HALF := 384
const STRIDE := 769
var env := Environment.new()
var sun := DirectionalLight3D.new()
var ground := Node3D.new()
var sky_mat = ShaderMaterial.new()
var sea_mat = ShaderMaterial.new()
var shapes = ShaderMaterial.new()
var clouds := []
var sky_layers := []
var relief: PackedByteArray
var photos := []
var sea: MeshInstance3D
var rain: GPUParticles3D
var trees := []
var weather := 0
var base_energy := 1.0
var lightning := 3.3
var empty := false
var rng := RandomNumberGenerator.new()

func _init():
	if ResourceLoader.exists("res://world/relief.png"): Relief = load("res://world/relief.png")
	if ResourceLoader.exists("res://world/detail.png"): Detail = load("res://world/detail.png")
	var image = Relief.get_image() if Relief else null
	if image == null or image.get_size() != Vector2i(STRIDE, STRIDE):
		push_warning("Missing terrain. Using the reserve island.")
		image = Image.create(STRIDE,STRIDE,false,Image.FORMAT_RGB8)
		image.fill(Color8(7,0,70))
		image.fill_rect(Rect2i(172,172,424,424),Color8(9,32,138))
		Relief = ImageTexture.create_from_image(image)
	if not Detail:
		image_detail_fallback()
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_RGB8)
	relief = image.get_data()

func image_detail_fallback():
	var image = Image.create(32,32,false,Image.FORMAT_RGB8)
	image.fill(Color(.5,.5,.5))
	Detail = ImageTexture.create_from_image(image)

func add_ridge_occluders():
	# Each box stays below every vertex in its 32x32 cells. A low flight
	# behind a ridge can skip complete chunks without hiding visible slopes.
	for z in range(0,768,32):
		for x in range(0,768,32):
			var floor_height = 2000.0
			for j in range(z,z+33):
				for i in range(x,x+33):
					floor_height = minf(floor_height,_h((j*STRIDE+i)*3))
					if floor_height < 340: break
				if floor_height < 340: break
			if floor_height < 340: continue
			var node = OccluderInstance3D.new()
			var shape = BoxOccluder3D.new()
			shape.size = Vector3(766,floor_height-4,766)
			node.occluder = shape
			node.position = Vector3((x+16-MAP_HALF)*SPACING,floor_height*.5,(z+16-MAP_HALF)*SPACING)
			ground.add_child(node)

func _h(i: int) -> float:
	return relief[i]*16.0 + relief[i+1]*0.0625 - 128.0

func height_at(x: float,z: float) -> float:
	if empty or relief.is_empty(): return 0.0
	var u = x / SPACING + MAP_HALF
	var v = z / SPACING + MAP_HALF
	if u < 0.0 or u >= STRIDE - 1 or v < 0.0 or v >= STRIDE - 1: return 0.0
	var i = (int(u) + int(v)*STRIDE)*3
	var fx = u - int(u)
	var fz = v - int(v)
	var h1 = _h(i+3)
	var h2 = _h(i+STRIDE*3)
	if fx+fz < 1.0:
		return maxf(0, _h(i)*(1.0-fx-fz) + h1*fx + h2*fz)
	return maxf(0, _h(i+STRIDE*3+3)*(fx+fz-1.0) + h1*(1.0-fz) + h2*(1.0-fx))

func set_slice(enabled: bool):
	empty = enabled
	ground.visible = not enabled

func _surface(geometry: Mesh, material: Material, pos: Vector3, parent: Node) -> MeshInstance3D:
	var mesh = MeshInstance3D.new()
	mesh.mesh = geometry
	mesh.material_override = material
	mesh.position = pos
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	return mesh

func _plane(width: float, resolution := 1):
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE*width
	plane.subdivide_depth = resolution-1
	plane.subdivide_width = resolution-1
	return plane

func _set_params(mat: ShaderMaterial, params: Dictionary):
	for key in params: mat.set_shader_parameter(key, params[key])

func setup(settings: Dictionary):
	rng.seed = 261106
	var world = WorldEnvironment.new()
	world.environment = env
	add_child(world)
	add_child(sun)
	add_child(ground)
	for path in HDR:
		photos.append(load(path) if ResourceLoader.exists(path) else null)
	sky_mat.shader = SkyShader
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.07
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 1250
	sun.directional_shadow_split_1 = .03
	sun.directional_shadow_split_2 = .12
	sun.directional_shadow_split_3 = .4
	sun.directional_shadow_blend_splits = true
	sun.shadow_normal_bias = 0.65
	sun.shadow_bias = .024
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sea_mat.shader = WaterShader
	_set_params(sea_mat,{"heights":Relief,"detail":Detail})
	sea = _surface(_plane(64000),sea_mat,Vector3.ZERO,ground)
	var terrain = ShaderMaterial.new()
	terrain.shader = LandShader
	_set_params(terrain,{"heights":Relief,"detail":Detail})
	var tile = _plane(64.0*SPACING,64)
	for x in range(-6,6):
		for z in range(-6,6):
			var at = Vector3(x+.5,0,z+.5)*64.0*SPACING
			var obj = _surface(tile,terrain,at,ground)
			obj.custom_aabb = AABB(Vector3(-768,-125,-768), Vector3(1536,1980,1536))
			obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	shapes.shader = ShapeShader
	add_ridge_occluders()
	Buildings.new().build(self)
	for index in 2:
		var cloud = ShaderMaterial.new()
		cloud.shader = CloudShader
		_set_params(cloud,{"detail":Detail,"layer":float(index)})
		clouds.append(cloud)
		sky_layers.append(_surface(_plane(29500),cloud,Vector3(0,1750+index*1290,0),self))
	_make_rain()
	configure(settings)

func _make_rain():
	rain = GPUParticles3D.new()
	rain.amount = 1900
	rain.lifetime = .66
	rain.local_coords = true
	rain.visibility_aabb = AABB(Vector3(-26,-21,-26), Vector3(52,48,52))
	var process = ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(22,1,22)
	process.direction = Vector3(.11,-1,.03)
	process.spread = 4
	process.gravity = Vector3(1,-9,0)
	process.initial_velocity_min = 37
	process.initial_velocity_max = 43
	rain.process_material = process
	var drop = BoxMesh.new()
	drop.size = Vector3(.009,.52,.009)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(.68,.81,.92,.26)
	drop.material = mat
	rain.draw_pass_1 = drop
	rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rain)

func shade(stops):
	var idx = int(phase) % 4
	var amount = smoothstep(0.,1.,phase-idx)
	return lerp(stops[idx],stops[(idx+1)%4],amount)

func configure(settings: Dictionary):
	options = settings
	weather = clampi(settings.get("weather",0),0,4)
	var time = clampi(settings.get("time",2),0,4)
	cycling = time == 4
	if not cycling: phase = float(time)
	var quality = clampi(settings.get("quality",2),0,3)
	var night = shade([0.,0.,0.,1.])
	var day = shade([0.,1.,0.,0.])
	var photo = photos[0] if photos[0] else photos[1]
	var daylight = photos[1] if photos[1] else photo
	var cloud = [0.,.83,.89,.67,.97][weather]
	var storm = float(weather == 4)
	var azimuth = shade([-.71,.46,.57,.79])
	var elevation = shade([.157,.831,.15,.43])
	var sun_dir = Vector3(sin(azimuth)*cos(elevation),sin(elevation),-cos(azimuth)*cos(elevation))
	var offset = lerpf(.613,.595,day) - azimuth/TAU
	var tint = shade([Vector3(1.07,.81,.79),Vector3(.98,1,1.08),Vector3(1.18,.75,.52),Vector3(.13,.24,.43)])
	var exposure = shade([.36,.85,.31,.075])
	var haze = shade([Color("d2bac1"),Color("a9cae6"),Color("d4b6ac"),Color("334b73")])
	var overcast = Color("869cb2").lerp(Color("344968"),storm).lerp(Color("273750"),night)
	haze = haze.lerp(overcast,cloud)
	var mist = haze.srgb_to_linear()
	var sky_params = {"has_photo": photo != null,"panorama":photo,"daylight":daylight,"blend":day,"offset":offset,"exposure":exposure,
		"sun_dir":sun_dir,"tint":tint,"haze":Vector3(mist.r,mist.g,mist.b),"cloud":cloud,"night":night,"storm":storm}
	_set_params(sky_mat,sky_params)
	var sea_light = shade([Vector3(.88,.83,.98),Vector3(1.12,1.24,1.33),Vector3(.95,.85,.85),Vector3(.18,.24,.34)])
	sea_light *= 1.0-cloud*.39-storm*.35
	_set_params(sea_mat,{"panorama":photo,"daylight":daylight,"blend":day,"offset":offset,"exposure":exposure,"sun_dir":sun_dir,"sky_tint":tint,
		"roughness":1.0+cloud*.39,"sea_light":sea_light,"cloud":cloud})
	_set_params(shapes,{"night":shade([.35,0.,.32,1.])})
	for i in 2:
		_set_params(clouds[i],{"density":cloud,"sun_dir":sun_dir,"cloud_light":Vector3(mist.r,mist.g,mist.b)*1.3,
			"shadow":Vector3(.22,.255,.37)*(1.0-.8*night-.35*cloud)*(1.0-.64*storm)})
		sky_layers[i].position.y = 1790. + i*1290.-cloud*720.
		sky_layers[i].visible = quality > i or (i == 0 and weather != 0)
	for tree_group in trees:
		tree_group.visibility_range_end = [1280,2200,3400,4900][quality]
		tree_group.multimesh.visible_instance_count = int(tree_group.multimesh.instance_count*[.33,.66,.88,1.0][quality])
	sun.look_at_from_position(sun_dir*100.,Vector3.ZERO,Vector3.UP)
	sun.shadow_enabled = settings.get("shadows",true)
	sun.light_color = shade([Color("ffe1bd"),Color("fff8eb"),Color("ffd09c"),Color("94c8ff")]).lerp(Color("c4d6e8"),cloud)
	base_energy = shade([2.37,2.29,2.8,.83])*(1.-.86*cloud)
	sun.light_energy = base_energy
	env.ambient_light_color = shade([Color("bbcbef"),Color("c2dcf7"),Color("c8d4ed"),Color("7f9dd3")])
	env.ambient_light_energy = shade([.58,.52,.57,.27])*(1.-.49*storm)
	env.fog_density = [.000104,.00023,.00038,.000755,.00049][weather]
	env.fog_light_color = haze
	env.fog_light_energy = shade([.7,.75,.63,.59])
	env.fog_sun_scatter = .074*(1.-cloud)
	rain.emitting = weather == 2 or weather == 4
	rain.visible = rain.emitting
	rain.amount_ratio = [.24,.38,.71,1.0][quality]

func tick(dt: float, camera: Camera3D):
	if cycling:
		sky_clock += dt
		if sky_clock >= .2:
			phase = fposmod(phase + 4.*sky_clock/maxf(period,4.),4.)
			sky_clock = 0.
			configure(options)
	var pos = camera.global_position
	sea.position = Vector3(pos.x,0,pos.z)
	for layer in sky_layers:
		layer.position = Vector3(pos.x,layer.position.y,pos.z)
	if rain.emitting:
		rain.position = pos + Vector3(-2,13,0)
		rain.visible = pos.y < 2000
	if weather == 4:
		lightning -= dt
		if lightning < 0.0: lightning = rng.randf_range(5.3,14.6)
		var flash = exp(-absf(lightning-.32)*23.)+.57*exp(-absf(lightning-.11)*33.)
		sun.light_energy = base_energy+flash*5.1
		env.fog_light_energy = .83+flash*2.75
````

### Skybreak/game/world/islands.gd.uid

````text
uid://bo5xa35r1ojiv
````

### Skybreak/game/world/kloofendal_48d_partly_cloudy_puresky.hdr.import

````ini
[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://k2ctlja01e6m"
path="res://.godot/imported/kloofendal_48d_partly_cloudy_puresky.hdr-62cf15adef645e314368cbe29147453b.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://world/kloofendal_48d_partly_cloudy_puresky.hdr"
dest_files=["res://.godot/imported/kloofendal_48d_partly_cloudy_puresky.hdr-62cf15adef645e314368cbe29147453b.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/high_quality_mode=0
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
mipmaps/preserve_alpha_test_coverage=false
mipmaps/alpha_test_threshold=0.5
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
````

### Skybreak/game/world/kloppenheim_06_puresky.hdr.import

````ini
[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://bn0k7f2i2fwqf"
path="res://.godot/imported/kloppenheim_06_puresky.hdr-d3aae78366a00a446f8dca22ee2b99b2.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://world/kloppenheim_06_puresky.hdr"
dest_files=["res://.godot/imported/kloppenheim_06_puresky.hdr-d3aae78366a00a446f8dca22ee2b99b2.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/high_quality_mode=0
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
mipmaps/preserve_alpha_test_coverage=false
mipmaps/alpha_test_threshold=0.5
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
````

### Skybreak/game/world/land.gdshader

````glsl
shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D heights : filter_nearest,repeat_disable;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
varying vec3 wp;
varying float wet;
varying float slope;

float sample_h(ivec2 ij) {
	vec2 data = texelFetch(heights, clamp(ij,ivec2(0),ivec2(768)),0).rg;
	return dot(data,vec2(4080.0,15.9375))-128.0;
}
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	ivec2 ij = ivec2(round(wp.xz / 24.0 + 384.0));
	wp.y = sample_h(ij);
	VERTEX.y = wp.y;
	wet = texelFetch(heights,ij,0).b;
	float dx = sample_h(ij+ivec2(1,0))-sample_h(ij-ivec2(1,0));
	float dz = sample_h(ij+ivec2(0,1))-sample_h(ij-ivec2(0,1));
	NORMAL = normalize(vec3(-dx,48,-dz));
	slope = NORMAL.y;
}
void fragment() {
	vec3 n = texture(detail,wp.xz*.0012).rgb;
	vec3 chip = texture(detail,(wp.xz+wp.y*vec2(.47,.68))*.009).rgb;
	vec3 stone = texture(detail,wp.xz*.045).rgb;
	float slope_noise = (n.y-.5)*.18+(chip.z-.5)*.12+(stone.z-.5)*.03;
	float rock = 1.0-smoothstep(.70,.91,slope+slope_noise);
	float moisture = smoothstep(.15,.82,wet+n.x*.55-.28);
	vec3 grass = mix(vec3(.235,.218,.091),vec3(.031,.090,.054),moisture);
	grass *= (vec3(.60)+vec3(.86,.77,.56)*n.x) * (.6+n.y*.69);
	vec3 mineral = mix(vec3(.077,.067,.062),vec3(.276,.251,.229),n.z);
	vec3 base = mix(grass,mineral,rock);
	float snowline = wp.y + (n.x-.5)*235.0 + (slope_noise-.03)*430.0;
	base = mix(base,vec3(.81,.86,.92),smoothstep(705.0,861.0,snowline)*smoothstep(.55,.82,slope+slope_noise));
	float sand = 1.0-smoothstep(2.3,11.5,wp.y+(n.z-.5)*9.0);
	base = mix(base,vec3(.56,.426,.231),sand);
	float shadow = smoothstep(.34,.54,texture(detail,wp.xz*.000107+TIME*vec2(.00038,.00012)).g);
	base *= (.82+.27*shadow)*(.56+.55*chip.x+.34*chip.y)*(.76+stone.z*.46);
	ALBEDO = base * mix(.60,1.0,smoothstep(.3,2.3,wp.y));
	ROUGHNESS = .93;
}
````

### Skybreak/game/world/land.gdshader.uid

````text
uid://c46fw4c8e8xd5
````

### Skybreak/game/world/relief.png.import

````ini
[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://xctqtjxmey2l"
path="res://.godot/imported/relief.png-851465b702c9a48e019eee711b6998b7.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://world/relief.png"
dest_files=["res://.godot/imported/relief.png-851465b702c9a48e019eee711b6998b7.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/high_quality_mode=0
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=false
mipmaps/limit=-1
mipmaps/preserve_alpha_test_coverage=false
mipmaps/alpha_test_threshold=0.5
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
````

### Skybreak/game/world/scenery.gd

````gdscript
extends RefCounted
# Bake scenery into draw batches so individual trees, windows and lights never
# require per-frame script updates. Positions are metres in world coordinates.
var world
var rng = RandomNumberGenerator.new()
var items := []
var asphalt := Color("393e44")
var concrete := Color("939283")
var ivory := Color("ede7d3")
var hangar := Color("687582")
var stripe := Color("f6a345")
var glass := Color("164053")

func _batch(mesh: Mesh, data: Array, material: Material, casts := true):
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.use_colors = true
	mm.use_custom_data = true
	mm.instance_count = data.size()
	for i in data.size():
		var item = data[i]
		mm.set_instance_transform(i,item[0])
		mm.set_instance_color(i,item[1].srgb_to_linear())
		mm.set_instance_custom_data(i,Color(item[2],0,0))
	var group = MultiMeshInstance3D.new()
	group.multimesh = mm
	group.material_override = material
	if not casts: group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.ground.add_child(group)
	return group

func _box(x,y,z,w,h,d,tint,kind:=0.,tilt:=0.):
	var transform = Transform3D(Basis(Vector3.BACK,tilt).scaled_local(Vector3(w,h,d)),Vector3(x,y,z))
	items.append([transform,tint,kind])

func _lamp(x,y,z,tint):
	_box(x,y,z,1.45,1.03,1.45,tint,1.)

func _shed(x,y,z,tint):
	_box(x,y+9,z,57,18,74,tint)
	for side in [-1.,1.]:
		_box(x+side*15,y+20,z,31,1.4,76,concrete,0.,-side*.16)
		_box(x+side*28.6,y+7,z,.7,14,61,asphalt)
		_box(x+side*28.8,y+12,z,.8,2,59,glass)
		_box(x+side*28.9,y+15,z,.8,.95,69,stripe)
	for i in 7:
		_box(x,y+12,z+9*i-27,58,10,.55,tint)

func _runway_digit(x,z,digit):
	var segments=[]
	match digit:
		0: segments=["top","upper_left","upper_right","lower_left","lower_right","bottom"]
		2: segments=["top","upper_right","middle","lower_left","bottom"]
		7: segments=["top","upper_right","lower_right"]
		9: segments=["top","upper_left","upper_right","middle","lower_right","bottom"]
	for segment in segments:
		match segment:
			"top": _box(x,18.31,z-5.2,7.7,.10,.8,ivory)
			"middle": _box(x,18.31,z,7.7,.10,.8,ivory)
			"bottom": _box(x,18.31,z+5.2,7.7,.10,.8,ivory)
			"upper_left": _box(x-3.45,18.31,z-2.6,.8,.10,5.2,ivory)
			"upper_right": _box(x+3.45,18.31,z-2.6,.8,.10,5.2,ivory)
			"lower_left": _box(x-3.45,18.31,z+2.6,.8,.10,5.2,ivory)
			"lower_right": _box(x+3.45,18.31,z+2.6,.8,.10,5.2,ivory)

func _airfield():
	_box(0,18.015,0,100,.05,1680,concrete)
	_box(0,18.07,0,84,.08,1660,asphalt)
	_box(170,18.06,0,204,.1,1160,Color("73767a"))
	_box(96,18.17,0,32,.12,1540,asphalt)
	for z in [-746,-410,0,410,746]:
		_box(68,18.24,z,63,.11,34,asphalt)
		_box(67,18.36,z,58,.12,.8,stripe)
	_box(96,18.36,0,.8,.12,1494,stripe)
	for i in range(-18,19): _box(0,18.21,i*40,1.4,.09,25,ivory)
	# Add touchdown blocks and runway designators to the existing single batch.
	for direction in [-1.,1.]:
		for distance in [420.,515.,610.]:
			for side in [-1.,1.]:
				_box(side*11,18.25,direction*distance,1.7,.10,14,ivory)
	for runway in 2:
		var direction=-1. if runway==0 else 1.
		var digits=[0,9] if runway==0 else [2,7]
		var z=direction*672.
		_runway_digit(-5.6,z,digits[0])
		_runway_digit(5.6,z,digits[1])
	for s in [-1,1]:
		_box(s*39,18.21,0,1.15,.12,1655,ivory)
		_box(s*16,18.21,-535,6.3,.12,58,ivory)
		_box(s*16,18.21,535,6.3,.12,58,ivory)
		for i in 12:
			_box((i-5.5)*5.5,18.21,s*788,2.8,.12,33,ivory)
		for i in range(-23,24):
			_lamp(42*s,18.47,i*35,Color("ddefff") if abs(i)<19 else stripe)
			_lamp(96+s*15,18.61,i*33,Color("5389ff"))
		for i in 20: _lamp((i-9.5)*4,18.5,s*823,Color("3dffc5") if s>0 else Color("ff6351"))
	for i in range(-17,18): _box(170,18.24,i*34,1.0,.08,14,stripe)
	for i in range(-3,4):
		var stand_z=i*112
		_box(134,18.24,stand_z-29,38,.08,.9,stripe)
		_box(134,18.24,stand_z+29,38,.08,.9,stripe)
		_box(115,18.24,stand_z,.9,.08,58,stripe)
		_box(153,18.24,stand_z,.9,.08,58,stripe)
	for i in range(-4,5):
		if i: _shed(232,18,i*114,hangar)
	_box(221,26,10,42,16,81,ivory,.5)
	_box(191,38,10,15,40,15,concrete)
	_box(191,57,10,26,3,26,ivory)
	_box(191,62,10,21,7,21,glass)
	_box(191,66,10,24,1.4,24,concrete)
	_box(191,72,10,1,12,1,ivory)
	_lamp(191,79,10,Color("ff4727"))
	for i in 26:
		_box(-149,19,26*i-340,82,2,1.3,concrete)
		_box(-149,20,26*i-340,83,1,21,Color("233d55"),0.,.013)
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _city():
	_box(1150,13,-900,711,.19,811,asphalt)
	var palette = [Color("889ca9"),Color("bdc6cc"),Color("6a7981"),Color("dcc49e"),Color("817969")]
	for col in range(-5,6):
		for row in range(-6,7):
			var x = 1150+col*63
			var z = -900+row*61
			var dist = sqrt(float(col*col+row*row))
			_box(x,13.22,z,54,.35,52,concrete)
			_lamp(x-28,16,z+24,stripe)
			if rng.randf()<.14:
				_box(x,13.56,z,48,.43,45,Color("5e753f"))
				continue
			var w = rng.randf_range(21,43)
			var d = rng.randf_range(24,44)
			var h = 8+rng.randf_range(20.,148.)*clampf(1.1-dist*.14,.12,1.)
			var tint = palette[rng.randi_range(0,palette.size()-1)]
			_box(x,13+h/2.,z,w,h,d,tint,.5)
			_box(x,13.5+h,z,w+1.8,1.2,d+1.8,tint.lightened(.13))
			_box(x+6,15+h,z,w*.31,4.,d*.33,asphalt)
			if h>64:
				_box(x,21+h,z,w*.68,14.,d*.64,tint,.5)
				_box(x,34+h,z,.9,21.,.9,concrete)
				_lamp(x,44.5+h,z,Color("ff503b"))
	for i in 4:
		_box(900+i*102,8,-361,62,11,171,concrete)
		_box(885+i*102,35,-371,5,48,6,stripe)
		_box(885+i*102,57,-340,5,5,87,stripe)
		_box(885+i*102,43,-307,1,26,1,asphalt)
		for j in 6:
			_box(919+i*102,17,-371+j*14,14,6,7,palette[(i+j)%5])
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _camp():
	_box(2200,35,-3500,591,.29,566,Color("545653"))
	for s in [-1,1]:
		_box(2200+297*s,37,-3500,4,5,569,concrete)
		_box(2200,37,-3500+284*s,591,5,4,concrete)
		for i in 4: _shed(2200+216*s,35,-3680+115*i,Color("675d48"))
		for t in [-1,1]:
			_box(2200+286*s,46,-3500+t*273,13,22,13,asphalt)
			_box(2200+286*s,57,-3500+t*273,17,8,17,concrete,.5)
			_lamp(2200+286*s,63,-3500+t*273,Color("ff5327"))
		_box(2200+105*s,35.31,-3500,29,.2,548,asphalt)
	for i in range(-4,5):
		_box(2200,35.4,-3500+i*53,167,.33,22,asphalt)
		for s in [-1,1]: _lamp(2200+86*s,35.9,-3500+i*53,stripe)
	_batch(BoxMesh.new(),items,world.shapes)
	items.clear()

func _forest():
	var tree = CylinderMesh.new()
	tree.top_radius = .035
	tree.bottom_radius = .5
	tree.height = 1
	tree.radial_segments = 5
	tree.rings = 0
	tree.cap_bottom = false
	tree.cap_top = false
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.
	var sectors = {}
	for i in 755:
		var cx = rng.randf_range(-4900.,5100.)
		var cz = rng.randf_range(-5300.,4070.)
		var base = world.height_at(cx,cz)
		if base<15 or base>585: continue
		var tint = Color("305037").lerp(Color("677239"),rng.randf()*.74)
		for k in 175:
			var x = cx + rng.randfn(0.,122.)
			var z = cz + rng.randfn(0.,103.)
			var y = world.height_at(x,z)
			if y<10. or y>590.: continue
			if absf(x)<335 and absf(z)<963: continue
			if absf(x-1150)<399 and absf(z+900)<480: continue
			if absf(x-2200)<382 and absf(z+3500)<380: continue
			var cell = Vector2i(floori(x/1340.),floori(z/1340.))
			if not sectors.has(cell): sectors[cell]=[]
			var h = rng.randf_range(10.,26.)
			var width = h*rng.randf_range(.35,.66)
			var transform = Transform3D(Basis.from_scale(Vector3(width,h,width)),Vector3(x,y+h*.27,z))
			sectors[cell].append([transform,tint.darkened(rng.randf()*.32),0.])
	for cell in sectors:
		world.trees.append(_batch(tree,sectors[cell],mat,false))

func build(owner):
	world = owner
	rng.seed = 183752
	_airfield()
	_city()
	_camp()
	_forest()
````

### Skybreak/game/world/scenery.gd.uid

````text
uid://de11c3mg4vul2
````

### Skybreak/game/world/sea.gdshader

````glsl
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D heights : filter_linear,repeat_disable;
uniform sampler2D detail : filter_linear_mipmap,repeat_enable;
uniform sampler2D panorama : filter_linear_mipmap,repeat_enable;
uniform sampler2D daylight : filter_linear_mipmap,repeat_enable;
uniform float blend;
uniform vec3 sun_dir;
uniform vec3 sky_tint;
uniform vec3 sea_light;
uniform float roughness;
uniform float offset;
uniform float exposure;
uniform float cloud;
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
}
void fragment() {
	float t = TIME;
	vec3 ray = normalize(wp-CAMERA_POSITION_WORLD);
	vec2 data = texture(heights,(wp.xz/24.0+384.5)/769.0).rg;
	float depth = max(.01,128.0-dot(data,vec2(4080.0,15.9375)));
	vec2 uv = wp.xz*vec2(.0025,.0047);
	vec3 a = texture(detail,uv+vec2(.0024,-.006)*t).rgb;
	vec3 b = texture(detail,uv*4.1+vec2(.011,.012)*t).rgb;
	vec3 c = texture(detail,uv*13.4-vec2(.047,.016)*t).rgb;
	float swell = sin(t*2.5+wp.x*.18+wp.z*.64+a.x*14.0);
	vec2 n = a.rg+b.gb*.57+c.br*.39-.98;
	n.y += swell*.048;
	n *= .24*roughness;
	vec3 normal = normalize(vec3(n.x,1.0,n.y));
	vec3 r = reflect(ray,normal);
	vec2 st = vec2(atan(r.x,-r.z)/TAU + offset, acos(clamp(r.y,.01,1.0))/PI);
	vec3 sky = min(mix(textureLod(panorama,st,1.0).rgb,textureLod(daylight,st,1.0).rgb,blend)*exposure,vec3(2.2))*sky_tint;
	float sun = max(.0,dot(r,sun_dir));
	float fresnel = .049+.64*pow(1.-clamp(dot(-ray,normal),0.,1.),4.4);
	vec3 water = mix(vec3(.015,.29,.291),vec3(.004,.073,.105),smoothstep(0.,68.,depth+a.r*9.0));
	water *= sea_light*(.79+.48*a.x);
	vec3 reflect_color = mix(sky,sea_light*.42,cloud);
	vec3 specular = (pow(sun,1690.0)*5.0+pow(sun,90.0)*.12)*(1.0-cloud)*sky_tint;
	float foam_noise = b.b+.13*swell+n.x*.12;
	float foam = (1.0-smoothstep(.8,5.,depth))*smoothstep(.23,.58,foam_noise);
	float wash = (1.0-smoothstep(4.,17.,depth))*smoothstep(.28,.62,a.b+.12*swell)*.24;
	vec3 shore_tint = mix(sea_light*.72,vec3(.68,.79,.78),clamp(max(sea_light.r,max(sea_light.g,sea_light.b))*.52,0.,1.));
	vec3 rgb = mix(water,reflect_color,fresnel)+specular;
	ALBEDO = mix(rgb,shore_tint,clamp(foam*.86+wash,0.,1.));
}
````

### Skybreak/game/world/sea.gdshader.uid

````text
uid://ch3imec5hgoqk
````

### Skybreak/game/world/sky.gdshader

````glsl
shader_type sky;
// Longitude is zero down the runway. Both panoramas face the same bearing.
uniform sampler2D panorama : filter_linear, repeat_enable;
uniform sampler2D daylight : filter_linear, repeat_enable;
uniform float blend;
uniform bool has_photo = true;
uniform float offset;
uniform float exposure;
uniform vec3 sun_dir;
uniform vec3 tint;
uniform vec3 haze;
uniform float cloud;
uniform float night;
uniform float storm;

float star(vec3 ray) {
	vec3 cell = ray*430.0;
	vec3 i = floor(cell);
	float value = fract(sin(dot(i,vec3(28.41,73.61,37.7))) * 23854.07);
	float spot = max(0.0, 1.0-length(fract(cell)-0.5)*4.1);
	return spot*step(.969,value)*smoothstep(.03,.3,ray.y);
}
void sky() {
	vec3 dir = EYEDIR;
	float y = max(.007, dir.y);
	vec2 uv = vec2(atan(dir.x,-dir.z)/TAU + offset, acos(min(y,1.0))/PI);
	vec3 image = has_photo ? mix(texture(panorama,uv).rgb,texture(daylight,uv).rgb,blend) : mix(haze*1.5,vec3(.11,.30,.68),smoothstep(0.0,.67,y));
	vec3 c = min(image * exposure,vec3(4.0));
	c *= mix(tint, vec3(.5,.73,.96),smoothstep(.03,.68,y));
	float d = max(dot(dir,sun_dir),0.0);
	vec3 warm = mix(vec3(1.0,.49,.21),vec3(.76,.86,1.0),night);
	c += warm*(pow(d,21.0)*.11 + pow(d,179.0)*.39)*(1.0-night);
	c = mix(c,vec3(.008,.016,.055)+.023*min(image,vec3(3.0))*vec3(.56,.71,1.12),night);
	if (night > .0) { c += star(dir)*2.0; }
	c += (smoothstep(.999908,.99995,d)*7.0+pow(d,1111.0)*1.15)*mix(vec3(1.0,.88,.61),vec3(.44,.73,1.0),night);
	vec3 gray = mix(vec3(.055,.09,.14),vec3(.21,.255,.30),min(dot(image,vec3(.24,.50,.26)),1.0));
	c = mix(c, gray*(1.0-.73*storm)*(1.0-.8*night),cloud);
	c = mix(haze,c,smoothstep(-.095,.03,dir.y));
	COLOR = min(c,vec3(12.0));
}
````

### Skybreak/game/world/sky.gdshader.uid

````text
uid://0amr7qk1burm
````

### Skybreak/game/world/structures.gdshader

````glsl
shader_type spatial;
render_mode diffuse_lambert;
uniform float night;
varying vec3 wp;
varying float kind;
varying vec3 norm;
void vertex(){
	wp = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	kind = INSTANCE_CUSTOM.r;
	norm = (MODEL_MATRIX*vec4(NORMAL,0.)).xyz;
}
void fragment(){
	vec3 color = COLOR.rgb;
	float light = .0;
	float spec = .74;
	if (kind > .75) {
		light = 2.0+night*4.;
	} else if (kind>.25 && abs(norm.y)<.5) {
		vec2 coord = vec2(wp.x+wp.z,wp.y)*vec2(.29,.263);
		vec2 tile = fract(coord);
		float win = step(.11,tile.x)*step(.22,tile.y)*step(tile.y,.94);
		color = mix(color,vec3(.032,.073,.106),win*.89);
		spec = .74-win*.47;
		float bright = fract(sin(dot(floor(coord),vec2(8.342,42.052)))*23561.75);
		light = win*night*step(.73,bright)*7.2;
	} else if (abs(norm.y)>.5){
		float f = fract(sin(dot(floor(wp.xz*.4),vec2(.517,48.1)))*1321.21);
		color *= .89+f*.16;
	}
	EMISSION = color * light * (kind>.75?vec3(1.):vec3(1.0,.63,.39));
	ALBEDO = color;
	ROUGHNESS = spec;
}
````

### Skybreak/game/world/structures.gdshader.uid

````text
uid://t8yjmwveilav
````

## WP6 • Combat

### Skybreak/game/art/check_combat.gd

````gdscript
extends SceneTree
const Fleet = preload("res://art/fleet.gd")
const Flight = preload("res://core/flight.gd")
const Combat = preload("res://core/combat.gd")
const Effects = preload("res://core/effects.gd")
const Squad = preload("res://core/squad.gd")
var combat = Combat.new()
var effects = Effects.new()
var squad = Squad.new()
var fleet = Fleet.new()
var flight = Flight.new()
var player = fleet.make("Kestrel",1)
var camera = Camera3D.new()
var settings = {"difficulty":1}
var controls = {}
var state = "playing"
var mission = {"id":0}
var tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
var pilot = self
var sound = self
var world = self
func _initialize(): run.call_deferred()
func level_of(_key): return 0
func height_at(_x,_z): return 0.0
func play_event(_name): pass
func notify(s): print(s)
func step(count=1):
	for i in count:
		combat.tick(1.0/60)
		effects.tick(1.0/60)
var failures = 0
func check(condition):
	if not condition:
		printerr("Combat check failed, line ",get_stack()[1].line)
		failures+=1
func run():
	flight.cfg = tuning.flight
	flight.reset()
	flight.pos=Vector3(0,400,0)
	root.add_child(player)
	player.position=flight.pos
	root.add_child(camera)
	camera.position=flight.pos+Vector3(0,10,35)
	camera.look_at(flight.pos)
	for obj in [squad,combat,effects]:
		root.add_child(obj)
		obj.setup(self)
	var u = squad.spawn("Wasp",0,flight.pos+Vector3.FORWARD*410.0)
	controls.gun=true
	step(60)
	controls.gun=false
	check(combat.kills==1 and combat.ammo==944 and u.hp==0)
	combat.reset()
	effects.reset()
	squad.reset()
	var a=squad.spawn("Wasp",0,flight.pos+Vector3(110,40,-808))
	var b=squad.spawn("Vector",0,flight.pos+Vector3(-90,-70,-869))
	squad.target=a
	step(75)
	check(combat.locked)
	squad.target=b
	step()
	check(not combat.locked)
	step(75)
	check(combat.locked)
	controls.missile=true
	step()
	controls.missile=false
	step(125)
	check(b.hp==0 and combat.kills==1 and combat.missiles==9)
	var tower=squad.spawn("Spire",0,Vector3(8,4,-3))
	check(combat.drop())
	check(not combat.drop())
	step(45)
	check(tower.hp==0 and combat.bombs==7 and combat.drop_cd==0.0)
	tower=squad.spawn("Spire",0,flight.pos+Vector3(0,0,-900))
	combat.enemy_attack(tower,{})
	step(3)
	check(combat.incoming)
	controls.flare=true
	step()
	controls.flare=false
	check(combat.flares==7 and not combat.incoming)
	step(410)
	check(flight.hp==100)
	combat.enemy_attack(tower,{})
	step(220)
	check(flight.hp<100 and flight.wing<1.0 and flight.engine<1.0)
	var before=combat.get_child_count()
	controls.gun=true
	step(900)
	check(combat.get_child_count()==before)
	controls.gun=false
	step(220)
	for p in combat.pool: check(not p.node.visible)
	combat.reset()
	effects.reset()
	squad.reset()
	check(combat.ammo==960 and combat.kills==0)
	for i in 5: effects.explode(flight.pos+Vector3(20,5,-45))
	step(15)
	if DisplayServer.get_name()!="headless" and "--photo" in OS.get_cmdline_user_args():
		for i in 4: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://air_explode.png")
	print("Combat and effects failures = ",failures)
	quit(failures)
````

### Skybreak/game/art/check_combat.gd.uid

````text
uid://bmrl1fvm4luu3
````

### Skybreak/game/core/combat.gd

````gdscript
extends Node3D
## All projectiles share a bounded mesh pool. Game time, contact identity and a
## swept segment test keep hits consistent through pause, restart and low FPS.
var game
var cfg
var ammo = 0
var missiles = 0
var flares = 0
var bombs = 0
var locked = false
var lock_progress = 0.0
var incoming = false
var incoming_pos = Vector3.ZERO
var shake = 0.0
var hurt = 0.0
var hit_flash = 0.0
var kills = 0
var score = 0
var drop_cd = 0.0
var shot_clock = 0.0
var player_decoy = 0.0
var focus = {}
var pool = []
var cursor = 0
var shapes = {}
var colors = {}
var rng = RandomNumberGenerator.new()

func setup(g):
	game = g
	cfg = g.tuning.combat
	rng.seed = 4837
	for kind in ["gun","missile","crate"]:
		var shape = BoxMesh.new()
		shape.size = {"gun":Vector3(0.28,0.28,14.0),"missile":Vector3(0.75,0.75,4.1),"crate":Vector3(2.5,2.5,2.5)}[kind]
		shapes[kind] = shape
	for color in ["ff542f","ffc556","9efaff"]:
		var mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(color)
		mat.emission_enabled = true
		mat.emission = Color(color)
		mat.emission_energy_multiplier = 4.5
		colors[color] = mat
	for i in 88:
		var node = MeshInstance3D.new()
		node.mesh = shapes.gun
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visible = false
		add_child(node)
		pool.append({"node":node,"life":0.0,"target":{},"kind":"gun","pos":Vector3.ZERO,"v":Vector3.ZERO,"power":0.0,"hostile":false,"age":0.0,"trail":0.0,"distracted":false})
	reset()

func stop():
	for p in pool:
		p.life = 0.0
		p.node.visible = false
		p.target = {}
	focus = {}
	incoming = false
	locked = false
	lock_progress = 0.0

func reset():
	stop()
	cursor = 0
	ammo = int(cfg.ammo)
	missiles = int(cfg.missiles)+int(game.pilot.level_of("missiles"))
	flares = int(cfg.flares)+int(game.pilot.level_of("flares"))
	bombs = int(cfg.get("bombs",8))
	incoming_pos = Vector3.ZERO
	shake = 0.0
	hurt = 0.0
	hit_flash = 0.0
	kills = 0
	score = 0
	drop_cd = 0.0
	shot_clock = 0.0
	player_decoy = 0.0

func _allocate(kind,start,velocity,power,life,target={},hostile=false):
	var p = pool[cursor]
	for i in pool.size():
		cursor = (cursor+1)%pool.size()
		if p.life<=0.0: break
		p = pool[cursor]
	p.pos = start
	p.kind = kind
	p.v = velocity
	p.life = life
	p.age = 0.0
	p.trail = 0.0
	p.target = target
	p.hostile = hostile
	p.power = power
	p.distracted = false
	p.node.mesh = shapes[kind]
	p.node.material_override = colors["ff542f" if hostile else ("9efaff" if kind=="missile" else "ffc556")]
	p.node.visible = true
	p.node.position = start
	p.node.basis = _align(velocity)
	return p

func _align(v: Vector3):
	var d = v.normalized()
	return Basis.looking_at(d,Vector3.UP if absf(d.y)<0.999 else Vector3.RIGHT)

func _point(contact):
	if contact.is_empty(): return game.flight.pos
	return contact.pos+Vector3.UP*(3.0 if contact.kind=="Spire" else 0.0)

func _radius(contact):
	return {"Leviathan":53.0,"Atlas":34.0,"Courier":34.0,"Spire":28.0}.get(contact.get("kind",""),21.0)

func tick(dt):
	shot_clock = maxf(-dt,shot_clock-dt)
	drop_cd = maxf(0.0,drop_cd-dt)
	player_decoy = maxf(0.0,player_decoy-dt)
	shake = maxf(0.0,shake-dt*2.8)
	hurt = maxf(0.0,hurt-dt*0.86)
	hit_flash = maxf(0.0,hit_flash-dt*5.7)
	for u in game.squad.units: u.decoy = maxf(0.0,u.decoy-dt)
	_update_lock(dt)
	var c = game.controls
	if game.flight.hp>0 and not game.flight.crashed:
		if c.get("gun",false) and ammo>0 and shot_clock<=0.0: _fire()
		if c.get("missile",false):
			if missiles>0 and locked: _launch()
			elif missiles<=0: game.notify("Missiles depleted")
			else: game.notify("Select with R and hold the target ahead")
		if c.get("flare",false):
			if flares>0: _flare()
			else: game.notify("Flares depleted")
	incoming = false
	var nearest = INF
	for p in pool:
		if p.life<=0.0: continue
		p.age += dt
		p.life -= dt
		if p.kind=="missile": _guide(p,dt)
		var old = p.pos
		p.pos += p.v*dt
		p.node.position = p.pos
		if p.kind=="crate":
			if p.pos.y<=game.world.height_at(p.pos.x,p.pos.z)+2.0 or p.life<=0: _land_crate(p)
		elif _collide(p,old): p.life = 0.0
		elif p.pos.y<game.world.height_at(p.pos.x,p.pos.z):
			game.effects.impact(p.pos)
			p.life = 0.0
		if p.life<=0.0:
			p.node.visible = false
			p.target = {}
		elif p.kind=="missile" and p.hostile and p.target.is_empty() and not p.distracted:
			incoming = true
			var distance = game.flight.pos.distance_squared_to(p.pos)
			if distance<nearest:
				nearest = distance
				incoming_pos = p.pos

func _update_lock(dt):
	var target = game.squad.target
	if not is_same(focus,target):
		focus = target
		lock_progress = 0.0
	locked = false
	if focus.is_empty() or focus.hp<=0 or focus.team!=0 or focus.decoy>0.0:
		lock_progress = 0.0
		return
	var delta = _point(focus)-game.flight.pos
	if delta.length()<cfg.lock_range and (-game.flight.basis.z).dot(delta.normalized())>0.60:
		lock_progress = minf(1.0,lock_progress+dt/maxf(0.2,cfg.lock_seconds))
		locked = lock_progress>=1.0
	else: lock_progress = maxf(0.0,lock_progress-dt*1.35)

func lead_point():
	var u = game.squad.target
	if u.is_empty(): return game.flight.pos-game.flight.basis.z*900.0
	var p = _point(u)
	return p+u.vel*clampf(game.flight.pos.distance_to(p)/cfg.gun_speed,0.0,cfg.gun_lifetime)

func get_lead_point():
	return lead_point()

func _fire():
	shot_clock += 1.0/maxf(1.0,cfg.gun_rate)
	ammo -= 1
	game.sound.play_event("gun")
	var b = game.flight.basis
	var direction = -b.z
	if locked:
		var hint = game.flight.pos.direction_to(lead_point())
		if direction.dot(hint)>0.99: direction = direction.slerp(hint,0.57)
	var random_offset = Vector3(rng.randf_range(-cfg.spread,cfg.spread),rng.randf_range(-cfg.spread,cfg.spread),0)
	direction = (direction+b*random_offset).normalized()
	var origin = game.flight.pos+b*Vector3(0.61 if ammo%2==0 else -0.61,0.0,-6.0)
	_allocate("gun",origin,direction*cfg.gun_speed,cfg.gun_damage,cfg.gun_lifetime)
	shake = maxf(shake,0.15)

func _launch():
	missiles -= 1
	locked = false
	lock_progress = 0.0
	var b = game.flight.basis
	var start = game.flight.pos+b*Vector3(2.02 if missiles%2==0 else -2.02,-0.62,1.0)
	_allocate("missile",start,-b.z*cfg.missile_speed,cfg.missile_damage,cfg.missile_life,focus)
	game.sound.play_event("launch")
	shake = maxf(shake,0.44)

func _flare():
	flares -= 1
	player_decoy = cfg.flare_time
	game.sound.play_event("flare")
	game.effects.flare(game.flight.pos+game.flight.basis.z*4.8,game.flight.basis)
	game.notify("Flares deployed")

func drop():
	if bombs<=0 or drop_cd>0.0 or game.state!="playing": return false
	bombs -= 1
	drop_cd = 0.74
	var origin = game.flight.pos-Vector3.UP*1.4
	var height = maxf(0.5,origin.y-game.world.height_at(origin.x,origin.z))
	_allocate("crate",origin,Vector3.DOWN*height/0.65,9999.0,0.67)
	game.sound.play_event("launch")
	return true

func _land_crate(p):
	p.life = 0.0
	var found = false
	for u in game.squad.units:
		if u.kind=="Spire" and u.team==0 and u.hp>0:
			if Vector2(u.pos.x-p.pos.x,u.pos.z-p.pos.z).length()<=cfg.get("drop_radius",135):
				hit(u,p.power)
				found = true
	if not found: game.effects.explode(p.pos,"crate",0.72)

func enemy_attack(attacker,victim):
	var ally = attacker.team==1
	var point = _point(victim)
	var distance = point.distance_to(attacker.pos)
	if distance<0.01: return
	var direction = attacker.pos.direction_to(point)
	var origin = attacker.pos+direction*4.0
	var skill = int(attacker.skill)
	var use_guidance = not ally and victim.is_empty() and distance>320.0 and (attacker.kind in ["Leviathan","Spire"] or rng.randf()<0.18+skill*0.12)
	if use_guidance:
		_allocate("missile",origin,direction*minf(340.0,distance*0.49),12.0+skill*1.5,7.4,victim,true)
		game.notify("Incoming missile   •   C for flares")
	else:
		var speed = 650.0
		var movement = game.flight.vel if victim.is_empty() else victim.vel
		var guess = point+movement*minf(distance/speed,1.55)
		var spread = 0.044-skill*0.014
		for i in 3:
			var aim = origin.direction_to(guess)+Vector3(rng.randf_range(-spread,spread),rng.randf_range(-spread,spread),rng.randf_range(-spread,spread))
			_allocate("gun",origin+direction*i*16.0,aim.normalized()*speed,8.0 if ally else 2.2+skill*0.8,2.7,victim,not ally)

func _guide(p,dt):
	var t = p.target
	if not p.distracted:
		var lost = player_decoy>0.0 if t.is_empty() else (t.hp<=0 or t.decoy>0.0)
		if not lost and not t.is_empty() and t.skill==2 and t.kind in ["Wasp","Vector","Talon"] and p.age>0.48 and not t.get("flared",false):
			t.flared = true
			if rng.randf()<0.37:
				t.decoy = 1.1
				game.effects.flare(t.pos,t.model.basis)
				game.notify("Target released flares")
				lost = true
		if lost:
			p.distracted = true
			p.life = minf(p.life,0.72)
			p.v = p.v.rotated(Vector3.UP,0.74)
		else:
			var goal = p.pos.direction_to(_point(t))
			if not goal.is_zero_approx():
				var dir = p.v.normalized()
				var axis = dir.cross(goal)
				if axis.length_squared()>0.0000001:
					var speed = p.v.length()
					var angle = minf(dir.angle_to(goal),(2.45 if p.hostile else 6.75)*dt)
					p.v = dir.rotated(axis.normalized(),angle)*speed
	p.node.basis = _align(p.v)
	p.trail -= dt
	if p.trail<=0:
		p.trail = 0.035
		game.effects.trail(p.pos,p.hostile)

func _collide(p,old):
	if p.distracted: return false
	if p.target.is_empty() and not p.hostile:
		for u in game.squad.units:
			if u.team==0 and u.hp>0 and _touch(_point(u),old,p.pos,_radius(u)):
				hit(u,p.power)
				game.effects.impact(p.pos)
				return true
	else:
		var u = p.target
		if not u.is_empty() and u.hp<=0: return false
		var radius = _radius(u) if not u.is_empty() else 11.0
		if _touch(_point(u),old,p.pos,radius):
			hit(u,p.power)
			game.effects.impact(p.pos)
			return true
	return false

func _touch(point: Vector3,a: Vector3,b: Vector3,radius: float):
	var nearest = Geometry3D.get_closest_point_to_segment(point,a,b)
	return point.distance_squared_to(nearest)<=radius*radius

func hit(target: Dictionary,amount: float):
	if target.is_empty():
		var f = game.flight
		if f.hp<=0.0 or f.crashed: return
		var loss = amount / maxf(0.5,f.armor)
		f.hp = maxf(0.0,f.hp-loss)
		f.engine = maxf(0.43,f.engine-loss*0.005)
		f.wing = maxf(0.53,f.wing-loss*0.004)
		hurt = minf(1.0,hurt+loss*0.06)
		shake = minf(1.0,shake+loss*0.10)
		return
	if target.hp<=0.0: return
	var loss = minf(target.hp,amount/maxf(0.5,target.get("armor",1.0)))
	target.hp = maxf(0.0,target.hp-loss)
	var fraction = loss/maxf(1.0,target.max_hp)
	target.engine = maxf(0.44,target.engine-fraction*0.49)
	target.wing = maxf(0.49,target.wing-fraction*0.41)
	if target.team==0:
		hit_flash = 1.0
		score += roundi(loss*0.5)
	if target.hp<=0:
		if target.team==0:
			kills += 1
			var value = {"Leviathan":1600,"Atlas":400,"Spire":250}.get(target.kind,200)
			score += value
			game.notify("%s down   +%d"%[target.name,value])
		if is_same(target,game.squad.target):
			game.squad.target = {}
			lock_progress = 0.0
			locked = false
		game.effects.explode(target.pos,target.kind,clampf(target.max_hp/120.0,0.9,3.6))



````

### Skybreak/game/core/combat.gd.uid

````text
uid://ctupvl8fvfuxv
````

### Skybreak/game/core/effects.gd

````gdscript
extends Node3D
## A bounded bank of instanced sprites and fragments. Simulation uses fixed game
## time, so smoke and hot debris freeze together with the scene in the pause menu.
const FOG = 0
const FIRE = 1
const SPARK = 2
const CHIP = 3
const LIMITS = [440,175,165,80]
var game
var pools = []
var cursor = [0,0,0,0]
var batches = []
var timer = 0.0
var glow: OmniLight3D
var rng = RandomNumberGenerator.new()

func setup(g):
	game = g
	rng.seed = 20261214
	for kind in LIMITS.size():
		var m = MultiMesh.new()
		m.transform_format = MultiMesh.TRANSFORM_3D
		m.use_colors = true
		m.mesh = _particle_mesh(kind)
		m.instance_count = LIMITS[kind]
		m.visible_instance_count = 0
		var n = MultiMeshInstance3D.new()
		n.multimesh = m
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.custom_aabb = AABB(Vector3(-30000,-5000,-30000),Vector3(60000,20000,60000))
		add_child(n)
		batches.append(m)
		var entries = []
		for i in LIMITS[kind]:
			entries.append({"left":0.0,"life":0.0,"pos":Vector3.ZERO,"vel":Vector3.ZERO,"size":0.0,"col":Color.WHITE,"spin":0.0})
		pools.append(entries)
	glow = OmniLight3D.new()
	glow.light_color = Color("ff8d42")
	glow.light_energy = 0.0
	glow.omni_range = 75.0
	add_child(glow)

func _particle_mesh(kind):
	var mat = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if kind in [FOG,FIRE]:
		var texture = Image.create(96,96,false,Image.FORMAT_RGBA8)
		for x in 96:
			for y in 96:
				var uv = (Vector2(x,y)-Vector2(47.5,47.5))/47.5
				var r = uv.length()
				var w = 0.074*sin(uv.x*11.4+uv.y*4.6)*cos(uv.y*15.0-uv.x*4.3)+0.024*cos(uv.x*28.8)*sin(uv.y*32.4)
				var fade = pow(maxf(0.0,1.0-r+w),1.4 if kind==FIRE else 0.81)
				texture.set_pixel(x,y,Color(1,1,1,fade))
		texture.generate_mipmaps()
		mat.albedo_texture = ImageTexture.create_from_image(texture)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		if kind==FIRE: mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		var q = QuadMesh.new()
		q.size = Vector2.ONE
		q.material = mat
		return q
	if kind==SPARK:
		mat.emission_enabled = true
		mat.emission = Color(1.0,0.45,0.08)
		mat.emission_energy_multiplier = 3.6
	var debris = BoxMesh.new()
	debris.size = Vector3(0.35,0.28,2.2) if kind==SPARK else Vector3(1.3,0.23,0.72)
	debris.material = mat
	return debris

func reset():
	for kind in pools.size():
		for p in pools[kind]: p.left = 0.0
		batches[kind].visible_instance_count = 0
		cursor[kind] = 0
	glow.light_energy = 0.0
	timer = 0.0

func _emit(kind,p,v,seconds,size,color):
	var entry = pools[kind][cursor[kind]]
	cursor[kind] = (cursor[kind]+1)%LIMITS[kind]
	entry.pos = p
	entry.vel = v
	entry.size = size
	entry.col = color
	entry.life = seconds
	entry.left = seconds
	entry.spin = rng.randf_range(-12.0,12.0)

func _random_vec() -> Vector3:
	return Vector3(rng.randf_range(-1,1),rng.randf_range(-1,1),rng.randf_range(-1,1)).normalized()

func explode(pos: Vector3,_kind="aircraft",scale_factor=1.0):
	var r = scale_factor
	glow.position = pos
	glow.light_energy = 14.0
	glow.omni_range = 68.0*r
	game.sound.play_event("burst")
	for i in 19:
		var d = _random_vec()
		_emit(FIRE,pos+d*2.0*r,d*rng.randf_range(8,20)*r,rng.randf_range(0.32,0.98),rng.randf_range(20,40)*r,Color(1.0,0.66,0.15,0.95))
		_emit(FOG,pos+d*5.0*r,(d*12+Vector3.UP*9)*r,rng.randf_range(1.8,3.85),rng.randf_range(8,19)*r,Color(0.14,0.16,0.19,0.86))
		_emit(SPARK,pos,d*rng.randf_range(24,77)*r,rng.randf_range(0.28,1.21),1.62*r,Color.WHITE)
		if i%2==0: _emit(CHIP,pos,d*rng.randf_range(12,45)*r,2.34,r*1.65,Color(0.17,0.19,0.22))

func impact(pos: Vector3):
	_emit(FIRE,pos,Vector3.ZERO,0.19,12.0,Color(1.0,0.65,0.16,0.94))
	for i in 7: _emit(SPARK,pos,_random_vec()*rng.randf_range(32,63),0.32,0.95,Color.WHITE)

func trail(pos: Vector3,hostile=false):
	var tint = Color(0.81,0.84,0.85,0.41) if not hostile else Color(0.85,0.54,0.42,0.56)
	_emit(FOG,pos,Vector3.UP,1.27,4.7,tint)
	_emit(FIRE,pos,Vector3.ZERO,0.105,4.8,Color(1.0,0.50,0.14,0.76))

func flare(pos: Vector3,basis: Basis):
	for side in [-1,1]:
		for i in 7:
			var v = basis*Vector3(side*rng.randf_range(22,51),rng.randf_range(-23,11),rng.randf_range(6,44))
			_emit(SPARK,pos,v,1.34,1.55,Color.WHITE)
			_emit(FIRE,pos,v,1.29,6.6,Color(1.0,0.78,0.37,0.84))

func _vapor(model,health,load):
	if not is_instance_valid(model) or not model.visible: return
	if health<0.69:
		var p = model.position+model.basis.z*4.09
		_emit(FOG,p+_random_vec(),Vector3.UP*6,1.8,4.6,Color(0.112,0.136,0.17,0.83))
		if health<0.34: _emit(FIRE,p,Vector3.UP*2,0.26,5.8,Color(1.0,0.48,0.04,0.83))
	if model.position.y>1800.0:
		for point in model.get_meta("exhausts",PackedVector3Array()):
			_emit(FOG,model.transform*point,Vector3.UP*0.51,2.72,3.55,Color(0.92,0.94,1.0,0.36))
	if absf(load)>3.1:
		for point in model.get_meta("wingtips",PackedVector3Array()):
			_emit(FOG,model.transform*point,Vector3.UP*0.29,0.40,2.64,Color(0.89,0.94,1.0,0.53))

func tick(dt):
	glow.light_energy = move_toward(glow.light_energy,0.0,dt*31.0)
	timer -= dt
	if timer<=0.0:
		timer = 1.0/40.0
		if game.flight.hp>0: _vapor(game.player,game.flight.hp*0.01,game.flight.g)
		for unit in game.squad.units:
			if unit.hp>0.0 and unit.pos.distance_squared_to(game.flight.pos)<4200000:
				_vapor(unit.model,unit.hp/unit.max_hp,unit.bank*3.35)
	for kind in pools.size():
		var mesh = batches[kind]
		var count = 0
		for p in pools[kind]:
			if p.left<=0.0: continue
			p.left = maxf(0.0,p.left-dt)
			p.pos += p.vel*dt
			var t = p.left/p.life
			var col: Color = p.col
			var size = p.size
			var b = Basis.IDENTITY
			match kind:
				FOG:
					col.a *= t
					size *= 2.42-t*1.4
				FIRE:
					col.g *= t
					col.a *= t
					size *= 0.5+0.55*t
				SPARK:
					p.vel.y -= dt*18.5
					size *= t
					b = Basis.looking_at(p.vel.normalized(),Vector3.UP)
				CHIP:
					p.vel.y -= dt*19.0
					b = Basis(Vector3(1.0,0.57,0.18).normalized(),p.spin*p.left)
			mesh.set_instance_transform(count,Transform3D(b.scaled(Vector3.ONE*maxf(0.01,size)),p.pos))
			mesh.set_instance_color(count,col)
			count += 1
		mesh.visible_instance_count = count
````

### Skybreak/game/core/effects.gd.uid

````text
uid://bmu4y3mk8ljn2
````

## WP7 • Squadrons

### Skybreak/game/core/squad.gd

````gdscript
extends Node3D
# A unit can disappear between ticks. Consumers keep a dictionary reference
# for the last known position and test hp before touching the scene node.
var game
var units = []
var target = {}
var clock = 0.0
var uid = 0
var cfg
var reinforcements = false
var wingman_order = "attack"
const AIRFRAME_DAMAGE = preload("res://art/airframe_damage.gd")
const TAGS = ["NOVA","ECHO","FROST","EMBER","ONYX","LIMA","NORTH","CIRRUS","JADE","VIOLET","FABLE","SABLE"]
const DURABILITY = {"Atlas":205,"Manta":95,"Courier":335,"Spire":110,"Leviathan":925,"Wasp":65,"Talon":110,"Vector":85}

func setup(g):
	game = g
	cfg = g.tuning.ai

func reset():
	for u in units: u.model.queue_free()
	units.clear()
	target = {}
	clock = 0
	uid = 0
	reinforcements = false
	wingman_order = "attack"

func spawn(kind,team,pos):
	var model = game.fleet.make(kind,team)
	add_child(model)
	model.position = pos
	var skill = clampi(int(game.settings.difficulty)+uid%3-1,0,2)
	var hp = DURABILITY.get(kind,145)
	var u = {"name":TAGS[uid%TAGS.size()]+"-%02d"%(uid+1),"kind":kind,"id":uid,"team":team,"pos":pos,"vel":Vector3.FORWARD*125.0,"hp":float(hp),"max_hp":float(hp),"engine":1.0,"wing":1.0,"armor":1.0,"model":model,"state":"Patrol","skill":skill,"decoy":0.0,"cool":3.6+uid*0.47,"bank":0.0,"anchor":pos,"evade":0.0,"prev_hp":hp,"role":"fighter","goal":pos,"last_call":0.0,"command":wingman_order if team==1 else ""}
	uid += 1
	units.append(u)
	return u

func has_wingmen() -> bool:
	for u in units:
		if u.team==1 and u.role=="fighter" and u.hp>0: return true
	return false

func issue_wingman_order(order:String) -> bool:
	if order not in ["attack","cover"] or not has_wingmen(): return false
	wingman_order=order
	for u in units:
		if u.team==1 and u.role=="fighter" and u.hp>0: u.command=order
	return true

func nearest(origin,team):
	var best = {}
	var dist = INF
	for u in units:
		if u.team != team or u.hp<=0: continue
		var d = u.pos.distance_squared_to(origin)
		if d < dist:
			best = u
			dist = d
	return best

func cycle():
	var roster = []
	for u in units:
		if u.team==0 and u.hp>0: roster.append(u)
	if not roster:
		target = {}
		return
	if target.is_empty():
		var forward = -game.flight.basis.z
		var best = -INF
		for u in roster:
			var delta = u.pos-game.flight.pos
			var weight = forward.dot(delta.normalized())-delta.length()/13000.0
			if weight>best:
				best = weight
				target = u
	else: target = roster[(roster.find(target)+1)%roster.size()]

func tick(dt):
	clock += dt
	if target.get("hp",0)<=0: target = {}
	if game.controls.get("lock",false): cycle()
	var call = false
	for i in range(units.size()-1,-1,-1):
		var u = units[i]
		if u.hp<=0:
			u.model.queue_free()
			units.remove_at(i)
			continue
		if u.hp < u.prev_hp and u.role=="fighter": u.evade = 1.7
		AIRFRAME_DAMAGE.apply(u.model,u.hp/maxf(1.0,u.max_hp))
		u.prev_hp = u.hp
		if u.team==0 and u.hp<u.max_hp*0.52 and not reinforcements and game.mission.id in [5,7] and not game.slice:
			call = true
			reinforcements = true
		step_unit(u,dt)
	if call:
		spawn("Wasp",0,game.flight.pos+game.flight.basis*Vector3(-520,280,-1850))
		game.notify("Hostile reinforcements detected")

func step_unit(u,dt):
	var f = game.flight
	var victim = {}
	var goal = f.pos
	var active = true
	var speed = cfg.speeds[u.skill]
	var turn = cfg.turn[u.skill]
	u.cool -= dt
	u.evade -= dt
	if u.team==1:
		if u.role=="fighter" and u.get("command","attack")=="cover":
			active = false
			goal = f.pos+f.basis*Vector3(-72,18,53)
		else:
			victim = nearest(u.pos,0)
			active = not victim.is_empty()
			if not active: goal = f.pos+f.basis*Vector3(-72,18,53)
	elif u.role=="hunter" and game.mission.protected.get("hp",0)>0:
		victim = game.mission.protected
	if victim: goal = victim.pos
	var distance = goal.distance_to(u.pos)
	var aim = (goal-u.pos).normalized()
	var dir = u.vel.normalized()
	var stationary = u.kind=="Spire"
	var heavy = u.kind in ["Atlas","Leviathan","Manta"]
	var can_fire = (stationary or heavy or dir.dot(aim)>0.72) and active and distance<cfg.range
	u.state = "Chase"
	if u.role in ["cargo","objective","civilian"]:
		goal = u.goal
		speed = 115 if u.role=="cargo" else 78
		u.state = "Patrol"
		can_fire = false
	elif u.role=="drone":
		goal = u.pos+Vector3.FORWARD*900
		speed = 125
		can_fire = false
		u.state = "Patrol"
	elif stationary:
		u.state = "Attack" if can_fire else "Patrol"
	elif u.kind=="Leviathan":
		goal = u.anchor+Vector3(1000*sin(clock*0.08),80*sin(clock*0.15),1200*cos(clock*0.08))
		speed = 87
		u.state = "Attack" if can_fire else "Patrol"
	elif u.role=="bomber":
		goal = Vector3(0,260,0)
		speed = 87
		u.state = "Attack"
	elif u.hp < u.max_hp*0.24 and u.last_call < 5.5:
		u.state = "Retreat"
		goal = u.pos-aim*700+Vector3.UP*300
		u.last_call += dt
		can_fire = false
	elif u.evade>0 or distance<155:
		u.state = "Evade"
		goal = u.pos+(dir+Vector3.UP*0.27+dir.cross(Vector3.UP)*(1 if u.id%2 else -1))*780
		can_fire = false
	elif not active or (distance>3100 and clock<8):
		u.state = "Patrol"
		if active: goal = u.anchor+Vector3(480*cos(clock*0.1),0,900*sin(clock*0.1))
	elif can_fire: u.state = "Attack"
	if can_fire and u.cool<=0 and (not victim.is_empty() or game.mission.id!=8):
		game.combat.enemy_attack(u,victim)
		u.cool = cfg.reaction[u.skill]*randf_range(0.84,1.28)
	if not stationary:
		var ahead = u.pos+dir*365
		var floor_y = game.world.height_at(ahead.x,ahead.z)+115
		goal.y = maxf(goal.y,floor_y)
		if u.pos.y<floor_y: goal = ahead+Vector3.UP*(floor_y-u.pos.y+90)
		var intended = (goal-u.pos).normalized()
		var axis = dir.cross(intended)
		if axis.length_squared()<0.000001: axis = Vector3.UP
		var rate = turn*u.wing*(0.5 if heavy else 1.0)
		var course = dir.rotated(axis.normalized(),minf(dir.angle_to(intended),dt*rate))
		u.bank = lerpf(u.bank,clampf(axis.y*1.6,-1.14,1.14),dt*2.9)
		if u.kind=="Manta": speed = 48
		u.vel = course*speed*maxf(0.45,u.engine)
		u.pos += u.vel*dt
		u.pos.y = maxf(u.pos.y,game.world.height_at(u.pos.x,u.pos.z)+48)
		if absf(course.y)<0.999:
			u.model.basis = Basis.looking_at(course,Vector3.UP)*Basis(Vector3.BACK,u.bank)
	else: u.vel = Vector3.ZERO
	u.model.position = u.pos
	if f.pos.distance_squared_to(u.pos)<500000: game.fleet.animate(u.model,dt,{"roll":-u.bank},0.0,0.7)
````

### Skybreak/game/core/squad.gd.uid

````text
uid://bgj36jo5u0vc6
````

## WP8 • Interface

### Skybreak/game/fonts/Body.ttf.import

````ini
[remap]

importer="font_data_dynamic"
type="FontFile"
uid="uid://barwuqkp4gkpj"
path="res://.godot/imported/Body.ttf-e10c9c5a14a68da41787f5fa4673ccb3.fontdata"

[deps]

source_file="res://fonts/Body.ttf"
dest_files=["res://.godot/imported/Body.ttf-e10c9c5a14a68da41787f5fa4673ccb3.fontdata"]

[params]

Rendering=null
antialiasing=1
generate_mipmaps=false
disable_embedded_bitmaps=true
multichannel_signed_distance_field=false
msdf_pixel_range=8
msdf_size=48
allow_system_fallback=true
force_autohinter=false
modulate_color_glyphs=false
hinting=3
subpixel_positioning=4
keep_rounding_remainders=true
oversampling=0.0
Fallbacks=null
fallbacks=[]
Compress=null
compress=true
preload=[]
language_support={}
script_support={}
opentype_features={}
````

### Skybreak/game/fonts/Display.ttf.import

````ini
[remap]

importer="font_data_dynamic"
type="FontFile"
uid="uid://d2mt0oo2kkjab"
path="res://.godot/imported/Display.ttf-9cfb543b11def62d539213ebfa9dc91d.fontdata"

[deps]

source_file="res://fonts/Display.ttf"
dest_files=["res://.godot/imported/Display.ttf-9cfb543b11def62d539213ebfa9dc91d.fontdata"]

[params]

Rendering=null
antialiasing=1
generate_mipmaps=false
disable_embedded_bitmaps=true
multichannel_signed_distance_field=false
msdf_pixel_range=8
msdf_size=48
allow_system_fallback=true
force_autohinter=false
modulate_color_glyphs=false
hinting=3
subpixel_positioning=4
keep_rounding_remainders=true
oversampling=0.0
Fallbacks=null
fallbacks=[]
Compress=null
compress=true
preload=[]
language_support={}
script_support={}
opentype_features={}
````

### Skybreak/game/fonts/Mono.ttf.import

````ini
[remap]

importer="font_data_dynamic"
type="FontFile"
uid="uid://d2t6gxsexqtgf"
path="res://.godot/imported/Mono.ttf-230e6678dcd620d78cf96ddf085bdc13.fontdata"

[deps]

source_file="res://fonts/Mono.ttf"
dest_files=["res://.godot/imported/Mono.ttf-230e6678dcd620d78cf96ddf085bdc13.fontdata"]

[params]

Rendering=null
antialiasing=1
generate_mipmaps=false
disable_embedded_bitmaps=true
multichannel_signed_distance_field=false
msdf_pixel_range=8
msdf_size=48
allow_system_fallback=true
force_autohinter=false
modulate_color_glyphs=false
hinting=3
subpixel_positioning=4
keep_rounding_remainders=true
oversampling=0.0
Fallbacks=null
fallbacks=[]
Compress=null
compress=true
preload=[]
language_support={}
script_support={}
opentype_features={}
````

### Skybreak/game/icon.svg

````xml
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" width="128" height="128"><rect width="128" height="128" rx="23" fill="#0d1b2a"/><path fill="#ffb43f" d="M12 40L53 53L64 16L75 53L116 40L109 57L73 73L64 104L55 73L19 57Z"/><path fill="#ffffff" d="M24 68L48 79L52 93L31 82ZM104 68L80 79L76 93L97 82Z"/></svg>
````

### Skybreak/game/icon.svg.import

````ini
[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://cm7wytdxpnseo"
path="res://.godot/imported/icon.svg-218a8f2b3041327d8a5756f3a245f83b.ctex"
metadata={
"vram_texture": false
}

[deps]

source_file="res://icon.svg"
dest_files=["res://.godot/imported/icon.svg-218a8f2b3041327d8a5756f3a245f83b.ctex"]

[params]

compress/mode=0
compress/high_quality=false
compress/high_quality_mode=0
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=false
mipmaps/limit=-1
mipmaps/preserve_alpha_test_coverage=false
mipmaps/alpha_test_threshold=0.5
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=1
svg/scale=1.0
editor/scale_with_editor_scale=false
editor/convert_colors_with_editor_theme=false
````

### Skybreak/game/ui/control_screens.gd

````gdscript
extends Control

## Native Control replacements for the first menu and flight screen group.
var panel
var game
var current_page := ""
const PAGES := ["splash", "home", "campaign", "briefing", "loadout", "hangar", "loading", "pause", "quit", "result", "settings", "credits", "help", "bindings", "bindings_keyboard", "bindings_gamepad", "bindings_system"]
const GOLD := Color("ffb338")
const CYAN := Color("79eede")
const WHITE := Color("f9fbfe")
const MUTED := Color("b2c4d4")
var ui_scale := 1.0
var input_device := "KEYBOARD"
var prompt_label: Label

func setup(owner) -> void:
	panel = owner
	game = owner.game
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	if ResourceLoader.exists("res://ui/skybreak_theme.tres"):
		theme = load("res://ui/skybreak_theme.tres")
	sync()
	_apply_ui_scale()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_apply_ui_scale()

func _apply_ui_scale() -> void:
	if game == null:
		return
	ui_scale = clampf(float(game.settings.get("ui_scale", 1.0)), 0.8, 1.3)
	# Scale theme metrics and layout spacing while leaving the full-window scrim
	# in viewport coordinates. Scaling this full-rect node clips content at 1.3x.
	if theme != null:
		if not has_meta("local_theme"):
			theme = theme.duplicate()
			set_meta("local_theme", true)
		theme.default_base_scale = ui_scale
	scale = Vector2.ONE

func owns_page(page: String) -> bool:
	return page in PAGES

func sync() -> void:
	var target = panel.page if owns_page(panel.page) else ""
	if current_page == target:
		return
	current_page = target
	for child in get_children():
		remove_child(child)
		child.queue_free()
	visible = not target.is_empty()
	if target.is_empty():
		return
	_build(target)
	call_deferred("_focus_first_control")

func rebuild() -> void:
	current_page = ""
	sync()

func _build(page: String) -> void:
	var scrim := ColorRect.new()
	scrim.color = Color(0.012, 0.038, 0.071, 0.19 if page == "home" else 0.89)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scrim)
	if page == "home":
		var shade := ColorRect.new()
		shade.color = Color(0.012, 0.038, 0.071, 0.68)
		shade.anchor_right = 0.55
		shade.anchor_bottom = 1.0
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)
	root.add_child(_header())
	var body := Control.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	match page:
		"splash": _splash(body)
		"home": _home(body)
		"campaign": _campaign(body)
		"briefing": _briefing(body)
		"loadout": _loadout(body)
		"hangar": _hangar(body)
		"loading": _loading(body)
		"pause": _modal(body, false)
		"quit": _modal(body, true)
		"result": _result(body)
		"settings": _settings(body)
		"credits": _credits(body)
		"help": _help(body)
		"bindings": _bindings(body, "hub")
		"bindings_keyboard": _bindings(body, "keyboard")
		"bindings_gamepad": _bindings(body, "gamepad")
		"bindings_system": _bindings(body, "system")
	root.add_child(_footer())

func _header() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 42
	row.add_theme_constant_override("separation", 12)
	var brand := _label("✦  N O R T H S T A R   /   A I R   W I N G", 15, GOLD)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(brand)
	var status := _label("%s   /   %d XP   /   %d CR" % [game.pilot.rank_name().to_upper(), game.pilot.data.xp, game.pilot.data.credits], 14, MUTED)
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(status)
	return row

func _footer() -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 28
	var tracker_text := "●   KEYBOARD  /  GAMEPAD CONTROLS"
	var tracker_color := MUTED
	if bool(game.settings.get("gestures", false)):
		tracker_text = "●   KEYBOARD  +  TRACKER %s" % game.input.status.to_upper()
		tracker_color = CYAN if game.input.status == "tracking" else MUTED
	var tracker := _label(tracker_text, 13, tracker_color)
	tracker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tracker)
	prompt_label = _label(_prompt_text(input_device), 13, MUTED)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(prompt_label)
	return row

func _input(event: InputEvent) -> void:
	var prior := input_device
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		input_device = "MOUSE"
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		input_device = "GAMEPAD"
	elif event is InputEventKey:
		input_device = "KEYBOARD"
	if prior != input_device and is_instance_valid(prompt_label):
		prompt_label.text = _prompt_text(input_device)

func _prompt_text(device: String) -> String:
	if device == "MOUSE":
		return "CLICK SELECT   /   ESC BACK"
	if device == "GAMEPAD":
		return "%s SELECT   /   %s BACK   /   %s PAUSE" % [
			_input_action_label("ui_accept", device, "A"),
			_input_action_label("ui_cancel", device, "B"),
			_system_binding_label("system_pad", "pause", "START")]
	return "%s SELECT   /   %s BACK   /   %s FULLSCREEN" % [
		_input_action_label("ui_accept", device, "ENTER"),
		_input_action_label("ui_cancel", device, "ESC"),
		_system_binding_label("system_keys", "fullscreen", "F11")]

func _input_action_label(action: String, device: String, fallback: String) -> String:
	for event in InputMap.action_get_events(action):
		if device == "KEYBOARD" and event is InputEventKey and event.keycode > 0:
			return OS.get_keycode_string(event.keycode)
		if device == "GAMEPAD" and event is InputEventJoypadButton:
			return panel.pad_button_name(event.button_index)
	return fallback

func _system_binding_label(group: String, slot: String, fallback: String) -> String:
	var bindings: Dictionary = game.settings.get("bindings", {})
	var group_bindings: Dictionary = bindings.get(group, {})
	if not group_bindings.has(slot):
		return fallback
	if group == "system_pad":
		var button_id := int(group_bindings[slot])
		return panel.pad_button_name(button_id) if button_id >= 0 else "Unbound"
	var keycode := int(group_bindings[slot])
	return OS.get_keycode_string(keycode) if keycode > 0 else "Unbound"

func _home(body: Control) -> void:
	var split := HBoxContainer.new()
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	split.add_theme_constant_override("separation", 36)
	body.add_child(split)
	var menu := VBoxContainer.new()
	menu.custom_minimum_size.x = 380
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu.alignment = BoxContainer.ALIGNMENT_CENTER
	menu.add_theme_constant_override("separation", 8)
	split.add_child(menu)
	menu.add_child(_label("SKYBREAK", 72, WHITE, true))
	menu.add_child(_label("COMBAT FLIGHT SIMULATOR", 15, GOLD))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12
	menu.add_child(spacer)
	var rows := [["Campaign","campaign"],["Dogfight Arena","brief/7"],["Free Flight","brief/6"],["Flight School","brief/8"],["Hangar","hangar"],["Settings","settings"],["Credits","credits"]]
	for i in rows.size():
		var action: String = rows[i][1]
		var button := _button("%02d    %s" % [i + 1, rows[i][0]], i == 0)
		button.pressed.connect(_activate.bind(action))
		menu.add_child(button)
	var exit := _button("EXIT GAME", false)
	exit.pressed.connect(_activate.bind("quit"))
	menu.add_child(exit)
	var hero_panel := PanelContainer.new()
	hero_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hero_style := StyleBoxFlat.new()
	hero_style.bg_color = Color(0.012, 0.025, 0.042, 0.48)
	hero_style.corner_radius_top_left = 6
	hero_style.corner_radius_top_right = 6
	hero_style.corner_radius_bottom_right = 6
	hero_style.corner_radius_bottom_left = 6
	hero_style.content_margin_left = 26.0
	hero_style.content_margin_right = 26.0
	hero_style.content_margin_top = 20.0
	hero_style.content_margin_bottom = 20.0
	hero_panel.add_theme_stylebox_override("panel", hero_style)
	var hero := VBoxContainer.new()
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.add_theme_constant_override("separation", 7)
	hero_panel.add_child(hero)
	split.add_child(hero_panel)
	var eyebrow := _label("ACTIVE AIRCRAFT", 14, WHITE)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(eyebrow)
	var preview := AircraftPreview.new()
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.custom_minimum_size = Vector2(280, 300)
	preview.game = game
	preview.kind = game.pilot.data.selected
	hero.add_child(preview)
	var airframe := _label(game.pilot.data.selected.to_upper(), 39, WHITE, true)
	airframe.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(airframe)
	var line := _label("The islands are open. Your wing is ready.", 17, MUTED)
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hero.add_child(line)

func _campaign(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	content.add_child(_label("CAMPAIGN", 48, WHITE, true))
	content.add_child(_label("ARCHIPELAGO   /   SELECT A SORTIE", 15, GOLD))
	var area := HBoxContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_theme_constant_override("separation", 20)
	content.add_child(area)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 380
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 5)
	area.add_child(list)
	for i in 6:
		var data = game.mission.DATA[i]
		var cleared: bool = i in game.pilot.data.cleared
		var unlocked: bool = cleared or game.pilot.campaign.is_unlocked(i)
		var state = "CLEARED" if cleared else (data.kind if unlocked else "LOCKED")
		var button := _button("0%d   %s   /   %s" % [i + 1, data.name, state], i == 0)
		button.custom_minimum_size.y = 54
		button.disabled = not unlocked
		if not unlocked:
			button.tooltip_text = "Complete the previous sortie to unlock this flight."
		button.pressed.connect(_activate.bind("brief/" + str(i)))
		list.add_child(button)
	var map := MissionMap.new()
	map.custom_minimum_size = Vector2(300, 230)
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.game = game
	area.add_child(map)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	content.add_child(back)

func _briefing(body: Control) -> void:
	var data = game.mission.DATA[panel.choice]
	var outer := HBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 24)
	body.add_child(outer)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 12)
	outer.add_child(details)
	details.add_child(_label("FLIGHT BRIEFING   /   " + data.kind, 15, GOLD))
	details.add_child(_label(data.name.to_upper(), 50, WHITE, true))
	details.add_child(_body(data.brief, 22))
	details.add_child(_body("OBJECTIVE   /   " + data.objective, 19, CYAN))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(spacer)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	details.add_child(actions)
	var launch := _button("LAUNCH FLIGHT", true)
	launch.pressed.connect(_activate.bind("fly"))
	actions.add_child(launch)
	var loadout := _button("LOADOUT", false)
	loadout.pressed.connect(_activate.bind("loadout"))
	actions.add_child(loadout)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)
	var side := PanelContainer.new()
	side.custom_minimum_size.x = 280
	side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(side)
	var summary := VBoxContainer.new()
	summary.add_theme_constant_override("separation", 12)
	side.add_child(summary)
	summary.add_child(_label("FLIGHT CONFIGURATION", 15, GOLD))
	summary.add_child(_body("AIRCRAFT   /   " + game.pilot.data.selected.to_upper(), 18))
	summary.add_child(_body("FLIGHT MODEL   /   " + panel.OPTIONS.difficulty[int(game.settings.difficulty)], 18))
	var hangar := _button("CHOOSE AIRCRAFT", false)
	hangar.pressed.connect(_activate.bind("hangar"))
	summary.add_child(hangar)

func _splash(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 12)
	center.add_child(stack)
	stack.add_child(_label("SKYBREAK", 72, WHITE, true))
	stack.add_child(_label("NORTHSTAR  /  AIR WING", 16, GOLD))
	stack.add_child(_label("PRESS ANY KEY OR BUTTON", 14, MUTED))
	var proceed := _button("CONTINUE TO MENU", true)
	proceed.pressed.connect(_activate.bind("home"))
	stack.add_child(proceed)

func _loadout(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 10)
	body.add_child(content)
	content.add_child(_label("FLIGHT LOADOUT", 48, WHITE, true))
	content.add_child(_label("AIRFRAME AND SORTIE UPGRADES", 15, GOLD))
	var area := HBoxContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_theme_constant_override("separation", 18)
	content.add_child(area)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 10)
	area.add_child(details)
	details.add_child(_label(game.pilot.data.selected.to_upper(), 36, WHITE, true))
	var model: int = game.pilot.HANGAR.find(game.pilot.data.selected)
	var stats: Array = game.pilot.STATS[maxi(0, model)]
	details.add_child(_body("POWER  %.0f%%     AGILITY  %.0f%%     ARMOR  %.0f%%" % [stats[0] * 100.0, stats[1] * 100.0, stats[2] * 100.0], 18, CYAN))
	details.add_child(_body("Upgrade levels change aircraft performance and carry into the next sortie.", 17, MUTED))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 7)
	area.add_child(right)
	for key in ["speed", "armor", "missiles", "flares"]:
		var level: int = game.pilot.level_of(key)
		var cost: int = game.pilot.price(key)
		var text := "%s   /   LEVEL %d OF 4" % [key.to_upper(), level]
		var purchase := "MAX" if level >= 4 else "%d CR" % cost
		var button := _button(text + "     " + purchase, false)
		button.disabled = level >= 4
		button.pressed.connect(_activate.bind("buy/" + key))
		right.add_child(button)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var hangar := _button("CHOOSE AIRCRAFT", true)
	hangar.pressed.connect(_activate.bind("hangar"))
	actions.add_child(hangar)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _hangar(body: Control) -> void:
	var outer := HBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 18)
	body.add_child(outer)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 300
	left.add_theme_constant_override("separation", 7)
	outer.add_child(left)
	left.add_child(_label("HANGAR", 42, WHITE, true))
	left.add_child(_label("SELECT AN AIRCRAFT", 15, GOLD))
	for i in game.pilot.HANGAR.size():
		var kind: String = game.pilot.HANGAR[i]
		var owned: bool = kind in game.pilot.data.owned
		var selected: bool = kind == game.pilot.data.selected
		var status := "ACTIVE" if selected else ("OWNED" if owned else "%d CR" % game.pilot.COSTS[i])
		var button := _button(kind + "   /   " + status, selected)
		button.pressed.connect(_activate.bind("buy/" + kind))
		left.add_child(button)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	left.add_child(back)
	var display := VBoxContainer.new()
	display.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display.add_theme_constant_override("separation", 8)
	outer.add_child(display)
	var aircraft := AircraftPreview.new()
	aircraft.size_flags_vertical = Control.SIZE_EXPAND_FILL
	aircraft.custom_minimum_size = Vector2(240, 250)
	aircraft.game = game
	aircraft.kind = game.pilot.data.selected
	display.add_child(aircraft)
	var title := _label(game.pilot.data.selected.to_upper(), 30, WHITE, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	display.add_child(title)
	var rotate := HBoxContainer.new()
	rotate.add_theme_constant_override("separation", 8)
	display.add_child(rotate)
	var left_turn := _button("ROTATE LEFT", false)
	left_turn.pressed.connect(aircraft.rotate_by.bind(-0.45))
	rotate.add_child(left_turn)
	var right_turn := _button("ROTATE RIGHT", false)
	right_turn.pressed.connect(aircraft.rotate_by.bind(0.45))
	rotate.add_child(right_turn)

func _loading(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 10)
	center.add_child(stack)
	stack.add_child(_label("PREPARING SORTIE", 38, WHITE, true))
	stack.add_child(_label("CHECKING AIRFRAME  /  LOADING ARCHIPELAGO", 15, GOLD))
	var cancel := _button("CANCEL", false)
	cancel.pressed.connect(_activate.bind("back"))
	stack.add_child(cancel)

func _credits(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 10)
	body.add_child(content)
	content.add_child(_label("CREDITS", 50, WHITE, true))
	content.add_child(_label("SKYBREAK  /  NORTHSTAR AIR WING", 16, GOLD))
	var summary := _body("Original single-player flight game.", 20, WHITE)
	content.add_child(summary)
	content.add_child(_body("Development assistance: GPT-6.3 Astra xhigh.", 17, MUTED))
	content.add_child(_body("Project-created art and audio are listed in the asset notices.", 16, MUTED))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(spacer)
	var splash := _button("VIEW SPLASH SCREEN", false)
	splash.pressed.connect(_activate.bind("splash"))
	content.add_child(splash)
	var back := _button("BACK", true)
	back.pressed.connect(_activate.bind("back"))
	content.add_child(back)

func _help(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	content.add_child(_label("FLIGHT CONTROLS", 44, WHITE, true))
	content.add_child(_label("KEYBOARD AND GAMEPAD BINDINGS", 15, GOLD))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	var controls := [["Pitch down / up","key/pitch_negative","pad/pitch"],["Roll left / right","key/roll_negative","pad/roll"],["Yaw left / right","key/yaw_negative","pad/yaw"],["Throttle down / up","key/throttle_negative","pad/throttle"],["Fire guns","key/gun","pad/gun"],["Launch missile","key/missile","pad/missile"],["Lock target","key/lock","pad/lock"],["Release flares","key/flare","pad/flare"],["Boost","key/boost","pad/boost"],["Landing gear","key/gear","pad/gear"],["Previous / next weapon","key/prev","pad/prev"]]
	for row in controls:
		var line := HBoxContainer.new()
		line.custom_minimum_size.y = 34
		var name := _label(row[0], 16, WHITE)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var key_name := _label(panel.binding_label(row[1]), 15, CYAN)
		key_name.custom_minimum_size.x = 110
		line.add_child(key_name)
		var pad_name := _label(panel.binding_label(row[2]), 15, GOLD)
		pad_name.custom_minimum_size.x = 110
		line.add_child(pad_name)
		rows.add_child(line)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	var keys := _button("KEYBOARD BINDINGS", true)
	keys.pressed.connect(_activate.bind("bindings_keyboard"))
	actions.add_child(keys)
	var pad := _button("GAMEPAD BINDINGS", false)
	pad.pressed.connect(_activate.bind("bindings_gamepad"))
	actions.add_child(pad)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _bindings(body: Control, device: String) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 7)
	body.add_child(content)
	var heading := HBoxContainer.new()
	content.add_child(heading)
	heading.add_child(_label("INPUT BINDINGS", 40, WHITE, true))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(spacer)
	for item in [["KEYBOARD","bindings_keyboard"],["GAMEPAD","bindings_gamepad"],["SYSTEM","bindings_system"]]:
		var tab := _button(item[0], (device == "keyboard" and item[1] == "bindings_keyboard") or (device == "gamepad" and item[1] == "bindings_gamepad") or (device == "system" and item[1] == "bindings_system"))
		tab.pressed.connect(_activate.bind(item[1]))
		heading.add_child(tab)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	if device == "hub":
		rows.add_child(_body("Choose a device below. Select a row and press a key or move the required controller control. Escape cancels capture.", 19, MUTED))
		for item in [["Keyboard and mouse","bindings_keyboard"],["Gamepad","bindings_gamepad"],["System shortcuts","bindings_system"]]:
			var button := _button(item[0], item[0] == "Keyboard and mouse")
			button.pressed.connect(_activate.bind(item[1]))
			rows.add_child(button)
	else:
		var labels := {}
		var slots: Array = []
		if device == "keyboard":
			labels = {"pitch_negative":"Pitch down","pitch_positive":"Pitch up","roll_negative":"Roll left","roll_positive":"Roll right","yaw_negative":"Yaw left","yaw_positive":"Yaw right","throttle_negative":"Throttle down","throttle_positive":"Throttle up"}
			for slot in labels: slots.append(["key", slot, labels[slot]])
			for slot in panel.ACTION_SLOTS: slots.append(["key", slot, panel.ACTION_LABELS[slot]])
		elif device == "gamepad":
			for slot in panel.AXIS_SLOTS: slots.append(["pad", slot, panel.AXIS_LABELS[panel.AXIS_SLOTS.find(slot)]])
			for slot in panel.ACTION_SLOTS: slots.append(["pad", slot, panel.ACTION_LABELS[slot]])
		else:
			for slot in panel.SYSTEM_SLOTS: slots.append(["syskey", slot, panel.SYSTEM_LABELS[slot]])
		for entry in slots:
			var prefix: String = entry[0]
			var slot: String = entry[1]
			var line := HBoxContainer.new()
			line.custom_minimum_size.y = 44
			var name := _label(entry[2], 16, WHITE)
			name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(name)
			var target := prefix + "/" + slot
			if device == "system":
				var key_button := _button(panel.binding_label("syskey/" + slot), false)
				key_button.pressed.connect(_activate.bind("bind/syskey/" + slot))
				line.add_child(key_button)
				var pad_button := _button(panel.binding_label("syspad/" + slot), false)
				pad_button.pressed.connect(_activate.bind("bind/syspad/" + slot))
				line.add_child(pad_button)
			else:
				var binding := _button(panel.binding_label(target), false)
				binding.pressed.connect(_activate.bind("bind/" + target))
				line.add_child(binding)
			rows.add_child(line)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	if device != "hub":
		var reset := _button("RESTORE DEFAULTS", false)
		reset.pressed.connect(_activate.bind("reset_system" if device == "system" else ("reset_gamepad" if device == "gamepad" else "reset_keyboard")))
		actions.add_child(reset)
	var back := _button("BACK", true)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _modal(body: Control, quitting: bool) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(420, 300)
	center.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)
	stack.add_child(_label("NORTHSTAR  /  " + ("EXIT FLIGHT" if quitting else "FLIGHT PAUSED"), 15, GOLD))
	stack.add_child(_label("LEAVE THE SKY?" if quitting else "PAUSED", 40, WHITE, true))
	var resume := _button("CANCEL" if quitting else "RESUME FLIGHT", true)
	resume.pressed.connect(_activate.bind("back"))
	stack.add_child(resume)
	if not quitting:
		var settings := _button("SETTINGS", false)
		settings.pressed.connect(_activate.bind("settings"))
		stack.add_child(settings)
	var final := _button("QUIT GAME" if quitting else "MAIN MENU", false)
	final.pressed.connect(_activate.bind("exit" if quitting else "home"))
	stack.add_child(final)

func _result(body: Control) -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 330)
	center.add_child(card)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 12)
	card.add_child(stack)
	stack.add_child(_label(game.mission.info().kind + "  /  DEBRIEF", 15, GOLD))
	stack.add_child(_label(game.mission.result.to_upper(), 42, WHITE, true))
	stack.add_child(_body("SCORE  %d     /     DESTROYED  %d" % [game.mission.score, game.combat.kills], 19))
	stack.add_child(_body("XP EARNED  %d     /     CREDITS  %d" % [game.pilot.payout[0], game.pilot.payout[1]], 19, CYAN))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	stack.add_child(actions)
	if game.mission.won and game.mission.id < 5:
		var next := _button("NEXT MISSION", true)
		next.pressed.connect(_activate.bind("next"))
		actions.add_child(next)
	var retry := _button("FLY AGAIN", false)
	retry.pressed.connect(_activate.bind("retry"))
	actions.add_child(retry)
	var home := _button("MAIN MENU", false)
	home.pressed.connect(_activate.bind("home"))
	actions.add_child(home)

func _settings(body: Control) -> void:
	var content := VBoxContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_theme_constant_override("separation", 8)
	body.add_child(content)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 8)
	content.add_child(heading)
	var title_row := HBoxContainer.new()
	heading.add_child(title_row)
	title_row.add_child(_label("SETTINGS", 42, WHITE, true))
	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title_spacer)
	var tab_row := HBoxContainer.new()
	tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_theme_constant_override("separation", 8)
	heading.add_child(tab_row)
	var names := ["GRAPHICS", "CONTROLS", "AUDIO", "ACCESSIBILITY"]
	for i in names.size():
		var tab := _button(names[i], i == panel.section)
		tab.custom_minimum_size.x = 0
		tab.add_theme_font_size_override("font_size", 15)
		tab.clip_text = false
		tab.pressed.connect(_select_settings_section.bind(i))
		tab_row.add_child(tab)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 64)
	scroll.add_child(columns)
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 0
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	columns.add_child(left)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 0
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 8)
	columns.add_child(right)
	var fields := _setting_fields(panel.section)
	for i in fields.size():
		var host: VBoxContainer = left if i < int(ceil(float(fields.size()) / 2.0)) else right
		var field: Array = fields[i]
		host.add_child(_setting_row(str(field[0]), str(field[1])))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)
	if panel.section == 1:
		var bindings := _button("CONFIGURE INPUT BINDINGS", true)
		bindings.pressed.connect(_activate.bind("bindings"))
		actions.add_child(bindings)
		var recalibrate := _button("RECALIBRATE HAND INPUT", false)
		recalibrate.pressed.connect(_activate.bind("calibrate"))
		actions.add_child(recalibrate)
	var back := _button("BACK", false)
	back.pressed.connect(_activate.bind("back"))
	actions.add_child(back)

func _setting_fields(section: int) -> Array:
	match section:
		0: return [["Quality","quality"],["3D upscaler","upscaler"],["Anti-aliasing","antialiasing"],["Render scale","scale"],["Frame cap","fps"],["Time of day","time"],["Weather","weather"],["Sun shadows","shadows"],["Ambient occlusion","ssao"],["Bloom","bloom"],["Motion blur","blur"],["Tone mapping","tonemap"],["Lens flare","lens"],["Film grain","grain"],["Camera shake","shake"]]
		1: return [["Flight model","difficulty"],["Gesture input","gestures"],["Camera preview","preview"],["Mouse aim","mouse_aim"],["Invert pitch","pitch_invert"],["Roll sensitivity","roll"],["Pitch sensitivity","pitch"],["Yaw sensitivity","yaw"],["Controller dead zone","dead_zone"],["Response curve","response_curve"],["Camera FOV","camera_fov"],["Shake strength","shake_strength"],["VSync","vsync"]]
		2: return [["Master volume","master"],["Music volume","music"],["Flight and radio","sfx"]]
		_: return [["UI scale","ui_scale"],["HUD display","hud_mode"],["Subtitles","subtitles"],["Colorblind aid","colorblind"],["Reduce flashing","reduce_flashing"],["Reduce camera shake","shake"]]

func _setting_row(label_text: String, key: String) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 50
	row.add_theme_constant_override("separation", 8)
	var label := _label(label_text, 16, WHITE)
	label.custom_minimum_size.x = 150
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	if key in panel.OPTIONS or key in ["hud_mode", "colorblind"]:
		var option := OptionButton.new()
		option.custom_minimum_size.x = 132
		option.size_flags_horizontal = Control.SIZE_SHRINK_END
		option.focus_mode = Control.FOCUS_ALL
		var values: Array = panel.OPTIONS[key] if key in panel.OPTIONS else (["Full","Minimal","Off"] if key == "hud_mode" else ["Off","Protanopia","Deuteranopia","Tritanopia"])
		for value in values: option.add_item(str(value))
		var selected := int(game.settings[key])
		if key == "fps":
			selected = values.find(selected)
		option.select(maxi(0, selected))
		option.item_selected.connect(_set_option.bind(key))
		row.add_child(option)
	elif key in panel.SLIDERS or key == "ui_scale":
		var slider := HSlider.new()
		var bounds: Array = panel.SLIDERS.get(key, [0.8, 1.3])
		slider.min_value = bounds[0]
		slider.max_value = bounds[1]
		slider.step = 0.01
		slider.value = float(game.settings.get(key, 1.0))
		slider.custom_minimum_size.x = 132
		slider.size_flags_horizontal = Control.SIZE_SHRINK_END
		slider.focus_mode = Control.FOCUS_ALL
		slider.value_changed.connect(_set_slider.bind(key))
		row.add_child(slider)
	else:
		var toggle := OptionButton.new()
		toggle.custom_minimum_size.x = 132
		toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
		toggle.focus_mode = Control.FOCUS_ALL
		toggle.add_item("Off")
		toggle.add_item("On")
		toggle.select(1 if bool(game.settings.get(key, false)) else 0)
		toggle.item_selected.connect(_set_boolean_option.bind(key))
		row.add_child(toggle)
	return row

func _select_settings_section(section: int) -> void:
	panel.section = section
	rebuild()

func _set_option(index: int, key: String) -> void:
	if key == "quality":
		game.graphics.preset(index)
	else:
		var values: Array = panel.OPTIONS[key] if key in panel.OPTIONS else ([0, 1, 2] if key == "hud_mode" else [0, 1, 2, 3])
		game.settings[key] = values[index] if key == "fps" else index
	_apply_setting(key)

func _set_slider(value: float, key: String) -> void:
	game.settings[key] = value
	_apply_setting(key)

func _set_toggle(enabled: bool, key: String) -> void:
	game.settings[key] = enabled
	_apply_setting(key)

func _set_boolean_option(index: int, key: String) -> void:
	game.settings[key] = index == 1
	_apply_setting(key)

func _apply_setting(key: String) -> void:
	game.graphics.apply()
	if key == "vsync":
		game.apply_sync_settings()
	if key == "ui_scale":
		_apply_ui_scale()
	game.save_settings()

func _focus_first_control() -> void:
	if not is_inside_tree() or not visible:
		return
	var pending: Array[Node] = [self]
	while not pending.is_empty():
		var node: Node = pending.pop_front()
		if node is Control and node != self and node.focus_mode != Control.FOCUS_NONE and node.is_visible_in_tree() and not node is Label:
			node.grab_focus()
			return
		for child in node.get_children():
			pending.append(child)

func _label(text: String, font_size: int, color: Color, display := false) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_color_override("font_color", color)
	result.add_theme_font_size_override("font_size", font_size)
	if display:
		result.add_theme_font_override("font", load("res://fonts/Display.ttf"))
	return result

func _body(text: String, font_size: int, color := WHITE) -> Label:
	var result := _label(text, font_size, color)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result

func _button(text: String, primary: bool) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size.y = 48
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.focus_mode = Control.FOCUS_ALL
	result.add_theme_font_size_override("font_size", 17)
	if primary:
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color("ffb338")
		normal.border_color = Color("ffd27a")
		normal.border_width_left = 1
		normal.border_width_top = 1
		normal.border_width_right = 1
		normal.border_width_bottom = 2
		normal.corner_radius_top_left = 3
		normal.corner_radius_top_right = 3
		normal.corner_radius_bottom_right = 3
		normal.corner_radius_bottom_left = 3
		normal.content_margin_left = 16.0
		normal.content_margin_right = 16.0
		normal.content_margin_top = 8.0
		normal.content_margin_bottom = 8.0
		var hover: StyleBoxFlat = normal.duplicate()
		hover.bg_color = Color("ffd27a")
		var pressed: StyleBoxFlat = normal.duplicate()
		pressed.bg_color = Color("dc8a24")
		var focused := StyleBoxFlat.new()
		focused.bg_color = Color(0, 0, 0, 0)
		focused.border_color = CYAN
		focused.border_width_left = 2
		focused.border_width_top = 2
		focused.border_width_right = 2
		focused.border_width_bottom = 2
		focused.corner_radius_top_left = 4
		focused.corner_radius_top_right = 4
		focused.corner_radius_bottom_right = 4
		focused.corner_radius_bottom_left = 4
		result.add_theme_stylebox_override("normal", normal)
		result.add_theme_stylebox_override("hover", hover)
		result.add_theme_stylebox_override("pressed", pressed)
		result.add_theme_stylebox_override("hover_pressed", pressed)
		result.add_theme_stylebox_override("focus", focused)
		result.add_theme_color_override("font_color", Color("111c27"))
		result.add_theme_color_override("font_hover_color", Color("111c27"))
		result.add_theme_color_override("font_pressed_color", Color("111c27"))
		result.add_theme_color_override("font_focus_color", Color("111c27"))
	return result

func _activate(action: String) -> void:
	panel.activate(action)
	rebuild()

class AircraftPreview extends SubViewportContainer:
	var game
	var kind := "Kestrel"
	var viewport: SubViewport
	var model: Node3D
	var camera: Camera3D
	var drag := false
	var last_mouse := Vector2.ZERO

	func _ready() -> void:
		stretch = true
		mouse_filter = Control.MOUSE_FILTER_STOP
		viewport = SubViewport.new()
		viewport.size = Vector2i(960, 540)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.transparent_bg = false
		viewport.own_world_3d = true
		add_child(viewport)
		var environment := WorldEnvironment.new()
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("101e2b")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.42, 0.49, 0.59)
		env.ambient_light_energy = 0.42
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.glow_enabled = false
		environment.environment = env
		viewport.add_child(environment)
		var light := DirectionalLight3D.new()
		light.rotation_degrees = Vector3(-38, -32, 0)
		light.light_energy = 0.72
		light.shadow_enabled = true
		viewport.add_child(light)
		camera = Camera3D.new()
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = 42.0
		camera.position = Vector3(0.0, 7.5, 15.0)
		viewport.add_child(camera)
		camera.current = true
		camera.look_at(Vector3(0.0, 0.0, 0.0))
		show_aircraft()

	func show_aircraft() -> void:
		if model != null:
			model.queue_free()
		model = game.fleet.make(kind, 1)
		model.rotation.y = -0.4
		viewport.add_child(model)
		_frame_aircraft()
		queue_redraw()

	func _frame_aircraft() -> void:
		if camera == null or model == null:
			return
		var bounds := AABB()
		var found := false
		for child in model.get_children():
			if child is MeshInstance3D and child.mesh != null:
				var mesh_bounds: AABB = child.mesh.get_aabb()
				for corner in [
					mesh_bounds.position,
					mesh_bounds.position + Vector3(mesh_bounds.size.x, 0.0, 0.0),
					mesh_bounds.position + Vector3(0.0, mesh_bounds.size.y, 0.0),
					mesh_bounds.position + Vector3(0.0, 0.0, mesh_bounds.size.z),
					mesh_bounds.position + Vector3(mesh_bounds.size.x, mesh_bounds.size.y, 0.0),
					mesh_bounds.position + Vector3(mesh_bounds.size.x, 0.0, mesh_bounds.size.z),
					mesh_bounds.position + Vector3(0.0, mesh_bounds.size.y, mesh_bounds.size.z),
					mesh_bounds.position + mesh_bounds.size
				]:
					var point: Vector3 = model.transform * child.transform * corner
					if not found:
						bounds = AABB(point, Vector3.ZERO)
						found = true
					else:
						bounds = bounds.expand(point)
		if not found:
			return
		var target := bounds.position + bounds.size * 0.5
		var vertical_half_tangent := tan(deg_to_rad(camera.fov) * 0.5)
		var aspect := float(viewport.size.x) / maxf(float(viewport.size.y), 1.0)
		var horizontal_half_tangent := vertical_half_tangent * aspect
		var horizontal_span := maxf(bounds.size.x, bounds.size.z)
		var distance := maxf(7.0, horizontal_span * 0.5 / maxf(horizontal_half_tangent, 0.01) * 0.72)
		distance = maxf(distance, bounds.size.y * 0.5 / maxf(vertical_half_tangent, 0.01) * 0.72)
		var view_direction := Vector3(0.0, 0.38, 1.0).normalized()
		camera.position = target + view_direction * distance
		camera.look_at(target, Vector3.UP)

	func rotate_by(amount: float) -> void:
		if model != null:
			model.rotation.y += amount
			_frame_aircraft()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			drag = event.pressed
			last_mouse = event.position
			accept_event()
		elif event is InputEventMouseMotion and drag and model != null:
			model.rotation.y += (event.position.x - last_mouse.x) * 0.012
			last_mouse = event.position
			_frame_aircraft()
			accept_event()

class MissionMap extends Control:
	var game
	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.08, 0.12, 0.92), true)
		var center := size * 0.5
		var extent := minf(size.x, size.y)
		for i in 5:
			draw_arc(center, extent * (0.10 + float(i) * 0.065), 0.0, TAU, 72, Color(0.47, 0.8, 0.79, 0.17), 1.0, true)
		var anchors := [Vector2(0.39,0.68),Vector2(0.58,0.55),Vector2(0.69,0.38),Vector2(0.47,0.34),Vector2(0.3,0.47),Vector2(0.57,0.77)]
		var previous := Vector2.ZERO
		for i in anchors.size():
			var point := Vector2(anchors[i].x * size.x, anchors[i].y * size.y)
			if i > 0:
				draw_line(previous, point, Color(0.37, 0.75, 0.8, 0.48), 2.0, true)
			var cleared: bool = i in game.pilot.data.cleared
			draw_circle(point, 7.0, CYAN if cleared else GOLD)
			draw_arc(point, 13.0, 0.0, TAU, 32, WHITE, 1.2, true)
			previous = point
		draw_string(ThemeDB.fallback_font, Vector2(12, size.y - 12), "NORTHSTAR   /   ROUTE MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED)
````

### Skybreak/game/ui/control_screens.gd.uid

````text
uid://cn36arco8lo2q
````

### Skybreak/game/ui/hud.gd

````gdscript
extends "res://ui/ink.gd"
var debug=false
var tuning_debug=false
var tuning_cursor=0
var map_open=false
var board_open=false
var dragging=false
var grab_offset=Vector2.ZERO
var chart
var f
var m
var c
var viewport_center=Vector2(800,450)
var colors=[RED,BLUE,GOLD]
var occupied=[]
var zoom=3800.
const NativeHUD = preload("res://ui/hud_controls.gd")
var native_hud: Control

func setup(g):
	super.setup(g)
	f=g.flight
	m=g.mission
	c=g.combat
	# Precompute the moving map once, from the same height field as collisions.
	var img=Image.create(384,384,false,Image.FORMAT_RGB8)
	for z in 384:
		for x in 384:
			var h=g.world.height_at((x-192)*48,(z-192)*48)
			var col=Color("0e2438") if h<=0 else Color("246064").lerp(Color("95ad96"),clampf(h/1250.,0.,1.))
			if h>85 and fmod(h,105)<10: col=col.lightened(.12)
			img.set_pixel(x,z,col)
	chart=ImageTexture.create_from_image(img)
	native_hud=NativeHUD.new()
	native_hud.name="NativeFlightHUD"
	add_child(native_hud)
	native_hud.setup(g)
	native_hud.set_chart(chart)

func refresh():
	if native_hud != null: native_hud.refresh_state()
	queue_redraw()

func reset():
	map_open=false
	board_open=false
	dragging=false

func preview_rect(): return Rect2(game.settings.preview_x,game.settings.preview_y,222,167)
func has_video(): return game.settings.preview and game.settings.gestures and game.input.preview!=null and Time.get_ticks_msec()-game.input.last_video<900
func handle(e):
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if e.pressed and has_video() and preview_rect().has_point(e.position):
			dragging=true
			grab_offset=e.position-preview_rect().position
		elif dragging:
			dragging=false
			game.save_settings()
	if e is InputEventMouseMotion and dragging:
		var p=(e.position-grab_offset).clamp(Vector2(8,8),Vector2(1370,709))
		game.settings.preview_x=p.x
		game.settings.preview_y=p.y
	return dragging

func _draw():
	if game.state!="playing": return
	var mode=int(game.settings.get("hud_mode",0))
	if game.camera_mode in [0,1]: horizon()
	if mode==0:
		contacts()
		radar(Vector2(size.x*0.105,size.y*0.81),size.y*0.105)
		tracking()
	else:
		offscreen_cues(true)

func offscreen_cues(essential_only:=false):
	for unit in game.squad.units:
		if unit.hp<=0: continue
		if essential_only and not is_same(unit,game.squad.target): continue
		project(unit.pos,team_color(unit.team),unit.team)
	if m.markers.size()>0: project(m.markers[0],GOLD)

func team_color(team:int) -> Color:
	var index=clampi(team,0,2)
	var mode=int(game.settings.get("colorblind",0))
	if mode<=0: return colors[index]
	var palettes=[
		[Color("e69f00"),Color("0072b2"),Color("999999")],
		[Color("d55e00"),Color("56b4e9"),Color("f0e442")],
		[Color("aa4499"),Color("009e73"),Color("ddcc77")]
	]
	return palettes[clampi(mode-1,0,palettes.size()-1)][index]

func team_marker(p:Vector2,team:int,col:Color,radius:=9.0) -> void:
	if team==0:
		var diamond_points=PackedVector2Array([p+Vector2.UP*radius,p+Vector2.RIGHT*radius,p+Vector2.DOWN*radius,p+Vector2.LEFT*radius,p+Vector2.UP*radius])
		draw_colored_polygon(PackedVector2Array([p+Vector2.UP*radius,p+Vector2.RIGHT*radius,p+Vector2.DOWN*radius,p+Vector2.LEFT*radius]),col)
		draw_polyline(diamond_points,WHITE,1.5,true)
	elif team==1:
		draw_circle(p,radius,col)
		draw_arc(p,radius,0,TAU,24,WHITE,1.5,true)
		line(p+Vector2(-radius*.5,0),p+Vector2(radius*.5,0),WHITE,1.5)
		line(p+Vector2(0,-radius*.5),p+Vector2(0,radius*.5),WHITE,1.5)
	else:
		var triangle=PackedVector2Array([p+Vector2(0,-radius),p+Vector2(radius*.86,radius*.5),p+Vector2(-radius*.86,radius*.5)])
		draw_colored_polygon(triangle,col)
		draw_polyline(PackedVector2Array([triangle[0],triangle[1],triangle[2],triangle[0]]),WHITE,1.5,true)

func horizon():
	var look=f.pos-f.basis.z*1200
	var center=game.camera.unproject_position(look)
	var col=Color(.7,1.,.93,.85)
	# Projected world horizon in the camera's own frame.
	var tangent=Vector3(cos(f.heading),0,sin(f.heading))
	var screen_up=game.camera.global_basis.x.dot(tangent)
	var screen_down=-game.camera.global_basis.y.dot(tangent)
	var bank=atan2(screen_down,screen_up)
	var scale_px=size.y*.5/tan(deg_to_rad(game.camera.fov*.5))
	for i in range(-85,86,5):
		var d=f.pitch-deg_to_rad(i)
		if absf(d)>.19: continue
		var p=center+Vector2(0,tan(d)*scale_px).rotated(bank)
		var dx=Vector2.RIGHT.rotated(bank)
		for sign_x in [-1,1]:
			var v=dx*sign_x
			var left=p+v*89
			var right=p+v*(189 if i==0 else 151)
			line(left,right,Color(0,.057,.093,.6),4.)
			line(left,right,col,1.65)
			if i!=0: line(right,right+v.rotated(PI/2)*sign_x*signi(i)*9,col,1.5)
	var t=GOLD if c.locked else WHITE
	for h in [-1,1]:
		line(center+Vector2(h*16,0),center+Vector2(h*41,0),t,2.6)
		line(center+Vector2(0,h*16),center+Vector2(0,h*27),t,2.)
	draw_arc(center,13,0,TAU,32,t,1.8,true)
	draw_circle(center,2.5,t)
	if c.hit_flash>0:
		for i in 4:
			var v=Vector2.RIGHT.rotated(PI*.25+i*PI*.5)
			line(center+v*21,center+v*33,RED,3)
	if f.vel.length()>15:
		var p=game.camera.unproject_position(f.pos+f.vel.normalized()*900)
		if p.distance_to(center)>23:
			draw_arc(p,8,0,TAU,24,CYAN,2,true)
			for v in [Vector2.UP,Vector2.LEFT,Vector2.RIGHT]: line(p+v*8,p+v*18,CYAN,2)

func project(pos,col,team:=-1):
	var cam=game.camera
	var local=cam.to_local(pos)
	if local.z<-.1:
		var p=cam.unproject_position(pos)
		if Rect2(Vector2.ZERO,size).has_point(p): return p
	var v=Vector2(local.x,-local.y)
	if v.length_squared()<.01: v=Vector2.DOWN
	if local.z>0: v.y+=.33*local.z
	var d=v.normalized()
	var center=size*.5
	var half=size*.5-Vector2(22,22)
	var tip=center+d*minf(half.x/maxf(.001,absf(d.x)),half.y/maxf(.001,absf(d.y)))
	var b=tip-d*20
	var a=d.orthogonal()*9
	draw_colored_polygon([tip,b-a,b+d*6,b+a],col)
	if team>=0: team_marker(tip,team,col,5.0)
	return null

func contacts():
	for u in game.squad.units:
		if u.hp<=0: continue
		var p=project(u.pos,team_color(u.team),u.team)
		if p==null: continue
		var selected=is_same(game.squad.target,u)
		if selected:
			var tint=CYAN if c.locked else GOLD
			edge(p.x-25,p.y-25,50,50,tint,2.2)
			draw_arc(p,31,-PI/2,TAU*c.lock_progress-PI/2,36,tint,2.2,true)
			var lead=c.lead_point()
			if not game.camera.is_position_behind(lead):
				var q=game.camera.unproject_position(lead)
				line(p,q,Color(tint,.62),1.5)
				draw_arc(q,7,0,TAU,20,tint,2,true)
		team_marker(p,u.team,team_color(u.team),12.0 if selected else 8.0)
	if m.id==4:
		for i in mini(3,m.markers.size()):
			var pt=m.markers[i]
			if game.camera.is_position_behind(pt): continue
			var projected=game.camera.unproject_position(pt)
			var radius=game.camera.unproject_position(pt+game.camera.basis.x*game.tuning.mission.course_radius).distance_to(projected)
			if radius<=1500: draw_arc(projected,radius,0,TAU,64,GOLD if i==0 else Color(1.,.9,.65,.45),4 if i==0 else 1.6,true)
	elif m.markers and not game.slice:
		var p=project(m.markers[0],GOLD)
		if p!=null: diamond(p,16,GOLD)
func radar(center,r):
	draw_circle(center,r+8,Color(.012,.042,.067,.72))
	for j in [1.,.65,.33]: draw_arc(center,r*j,0,TAU,64,Color(.4,.78,.78,.46),1.2,true)
	for i in 36:
		var v=Vector2.UP.rotated(i*TAU/36.-f.heading)
		line(center+v*r,center+v*(r-5),WHITE,.8)
	for d in [-1,1]: line(center,center+Vector2.UP.rotated(.76*d)*r,LINE,1.2)
	plane(center,10,0,WHITE)
	for u in game.squad.units:
		var v=Vector2(u.pos.x-f.pos.x,u.pos.z-f.pos.z).rotated(-f.heading)
		var p=center+(v*r/zoom).limit_length(r-5)
		team_marker(p,u.team,team_color(u.team),4.0)
		if is_same(u,game.squad.target): diamond(p,8,GOLD)
	if m.markers:
		var v=Vector2(m.markers[0].x-f.pos.x,m.markers[0].z-f.pos.z).rotated(-f.heading)
		diamond(center+(v*r/zoom).limit_length(r-4),7,GOLD)
func tracking():
	# The movable camera preview remains available in the full HUD mode.
	if not has_video(): return
	var rectangle=preview_rect()
	draw_texture_rect(game.input.preview,rectangle,false)
	draw_rect(rectangle,CYAN,false,2.)
func missile_direction() -> String:
	var local=game.camera.to_local(c.incoming_pos)
	var parts=[]
	parts.append("REAR" if local.z>0.1 else "AHEAD")
	var depth=maxf(absf(local.z),1.0)
	if absf(local.x)/depth>.14: parts.append("RIGHT" if local.x>0.0 else "LEFT")
	if absf(local.y)/depth>.12: parts.append("HIGH" if local.y>0.0 else "LOW")
	return " ".join(parts)

func adjust_tuning(direction):
	match tuning_cursor:
		0: f.cfg.roll_rate=clampf(f.cfg.roll_rate+direction*.1,.8,3.5)
		1: f.cfg.pitch_rate=clampf(f.cfg.pitch_rate+direction*.02,.2,.8)
		2: f.cfg.yaw_rate=clampf(f.cfg.yaw_rate+direction*.02,.2,.8)
		3: f.cfg.stall_speed=clampf(f.cfg.stall_speed+direction,48,80)
		4: f.cfg.g_limits[f.level]=clampf(f.cfg.g_limits[f.level]+direction*.25,4,12)
````

### Skybreak/game/ui/hud.gd.uid

````text
uid://brhafilgwr6m6
````

### Skybreak/game/ui/hud_controls.gd

````gdscript
extends Control

## Responsive native HUD panels. Canvas drawing remains responsible for flight geometry.
var game
var mode := 0
var objective_title: Label
var objective_text: Label
var compass_text: Label
var score_text: Label
var hull_text: Label
var hull_bar: ProgressBar
var speed_text: Label
var minimal_speed_text: Label
var minimal_altitude_text: Label
var minimal_power_text: Label
var minimal_fuel_text: Label
var off_objective_title: Label
var off_objective_text: Label
var altitude_text: Label
var power_text: Label
var fuel_text: Label
var ammo_text: Label
var radar_text: Label
var prompt_text: Label
var wingman_text: Label
var alert_text: Label
var notice_text: Label
var radio_text: Label
var full_group: Control
var minimal_group: Control
var vital_group: Control
var contact_layer: Control
var map_panel: PanelContainer
var map_image: TextureRect
var map_layer: Control
var map_markers: Dictionary = {}
var board_panel: PanelContainer
var board_title: Label
var board_objective: Label
var board_status: Label
var board_metrics: Label
var contact_labels: Dictionary = {}
var debug_panel: PanelContainer
var debug_text: Label
var tuning_panel: PanelContainer
var tuning_text: Label

const WHITE := Color("f9fbfe")
const GOLD := Color("ffb338")
const CYAN := Color("79eede")
const MUTED := Color("b2c4d4")
const RED := Color("ff6659")
const DEEP := Color("071727")

func setup(owner) -> void:
	game = owner
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shared_theme = load("res://ui/skybreak_theme.tres")
	if shared_theme != null:
		theme = shared_theme
	_build()
	refresh_state()

func _build() -> void:
	full_group = Control.new()
	full_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	full_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(full_group)
	_build_full_group()

	minimal_group = Control.new()
	minimal_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	minimal_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(minimal_group)
	_build_minimal_group()

	vital_group = Control.new()
	vital_group.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vital_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vital_group)
	_build_vital_group()
	_build_overlays()

func _build_full_group() -> void:
	var top := HBoxContainer.new()
	top.anchor_left = 0.018
	top.anchor_right = 0.982
	top.anchor_top = 0.018
	top.anchor_bottom = 0.018
	top.offset_bottom = 118
	top.add_theme_constant_override("separation", 12)
	full_group.add_child(top)
	var objective_card := _card(390, 0)
	objective_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(objective_card)
	var objective_box := _vbox(objective_card, 3)
	objective_title = _text("OBJECTIVE", 15, GOLD)
	objective_box.add_child(objective_title)
	objective_text = _text("", 18, WHITE)
	objective_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_box.add_child(objective_text)

	var compass_card := _card(206, 0)
	compass_card.custom_minimum_size = Vector2(206, 0)
	top.add_child(compass_card)
	var compass_box := _vbox(compass_card, 2)
	compass_box.alignment = BoxContainer.ALIGNMENT_CENTER
	compass_box.add_child(_text("HEADING", 13, MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	compass_text = _text("000°", 31, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	compass_box.add_child(compass_text)

	var status_card := _card(278, 0)
	status_card.custom_minimum_size = Vector2(250, 0)
	top.add_child(status_card)
	var status_box := _vbox(status_card, 6)
	score_text = _text("SCORE  000000", 17, WHITE)
	status_box.add_child(score_text)
	hull_text = _text("HULL  100%", 16, CYAN)
	status_box.add_child(hull_text)
	hull_bar = ProgressBar.new()
	hull_bar.custom_minimum_size.y = 9
	hull_bar.show_percentage = false
	status_box.add_child(hull_bar)

	var sides := HBoxContainer.new()
	sides.anchor_left = 0.018
	sides.anchor_right = 0.982
	sides.anchor_top = 0.5
	sides.anchor_bottom = 0.5
	sides.offset_top = -62
	sides.offset_bottom = 62
	sides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full_group.add_child(sides)
	var left_card := _card(172, 0)
	left_card.custom_minimum_size = Vector2(172, 0)
	sides.add_child(left_card)
	var left_box := _vbox(left_card, 5)
	left_box.alignment = BoxContainer.ALIGNMENT_CENTER
	left_box.add_child(_text("SPEED  /  KT", 14, CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	speed_text = _text("000", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	left_box.add_child(speed_text)
	power_text = _text("PWR  100%", 14, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	left_box.add_child(power_text)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sides.add_child(spacer)
	var right_card := _card(172, 0)
	right_card.custom_minimum_size = Vector2(172, 0)
	sides.add_child(right_card)
	var right_box := _vbox(right_card, 5)
	right_box.alignment = BoxContainer.ALIGNMENT_CENTER
	right_box.add_child(_text("ALTITUDE  /  M", 14, CYAN, HORIZONTAL_ALIGNMENT_CENTER))
	altitude_text = _text("000", 38, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	right_box.add_child(altitude_text)
	fuel_text = _text("FUEL  100%", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	right_box.add_child(fuel_text)

	var bottom := HBoxContainer.new()
	bottom.anchor_left = 0.018
	bottom.anchor_right = 0.982
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_top = -62
	bottom.offset_bottom = -12
	bottom.add_theme_constant_override("separation", 12)
	full_group.add_child(bottom)
	var ammo_card := _card(300, 0)
	bottom.add_child(ammo_card)
	var ammo_box := _vbox(ammo_card, 1)
	ammo_text = _text("GUN  000     MSL  00     FLR  00", 15, WHITE)
	ammo_box.add_child(ammo_text)
	var center_spacer := Control.new()
	center_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(center_spacer)
	var prompt_card := _card(460, 0)
	prompt_card.custom_minimum_size = Vector2(460, 0)
	bottom.add_child(prompt_card)
	prompt_text = _text("R TARGET    F MISSILE    C FLARE    V VIEW    F1 HELP", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	prompt_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_card.add_child(prompt_text)

func _build_minimal_group() -> void:
	var row := HBoxContainer.new()
	row.anchor_left = 0.018
	row.anchor_right = 0.982
	row.anchor_top = 1.0
	row.anchor_bottom = 1.0
	row.offset_top = -62
	row.offset_bottom = -12
	row.add_theme_constant_override("separation", 10)
	minimal_group.add_child(row)
	var left := _card(224, 0)
	left.custom_minimum_size = Vector2(224, 0)
	row.add_child(left)
	var left_box := _vbox(left, 2)
	left_box.add_child(_text("SPEED  /  KT", 13, CYAN))
	var pair := HBoxContainer.new()
	left_box.add_child(pair)
	minimal_speed_text = _text("000", 26, WHITE)
	pair.add_child(minimal_speed_text)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair.add_child(fill)
	minimal_altitude_text = _text("ALT  000 M", 17, WHITE)
	pair.add_child(minimal_altitude_text)
	var right := _card(224, 0)
	right.custom_minimum_size = Vector2(224, 0)
	var mid_spacer := Control.new()
	mid_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mid_spacer)
	row.add_child(right)
	var right_box := _vbox(right, 3)
	minimal_power_text = _text("POWER  100%", 14, GOLD)
	right_box.add_child(minimal_power_text)
	minimal_fuel_text = _text("FUEL  100%", 14, WHITE)
	right_box.add_child(minimal_fuel_text)
	var radar_card := _card(190, 0)
	radar_card.anchor_left = 0.015
	radar_card.anchor_right = 0.015
	radar_card.anchor_top = 0.92
	radar_card.anchor_bottom = 0.92
	full_group.add_child(radar_card)
	radar_text = _text("RADAR  /  3.8 KM", 13, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	radar_card.add_child(radar_text)

func _build_vital_group() -> void:
	var stack := VBoxContainer.new()
	stack.anchor_left = 0.08
	stack.anchor_right = 0.92
	stack.anchor_top = 0.10
	stack.anchor_bottom = 0.10
	stack.add_theme_constant_override("separation", 5)
	vital_group.add_child(stack)
	off_objective_title = _text("CURRENT OBJECTIVE", 15, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(off_objective_title)
	off_objective_text = _text("", 17, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	off_objective_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(off_objective_text)
	alert_text = _text("", 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	alert_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(alert_text)
	wingman_text = _text("", 14, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(wingman_text)
	notice_text = _text("", 17, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	stack.add_child(notice_text)
	radio_text = _text("", 16, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(radio_text)

func _build_overlays() -> void:
	contact_layer = Control.new()
	contact_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	contact_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full_group.add_child(contact_layer)

	map_panel = _card(0, 0)
	map_panel.anchor_left = 0.11
	map_panel.anchor_right = 0.89
	map_panel.anchor_top = 0.10
	map_panel.anchor_bottom = 0.90
	map_panel.z_index = 20
	map_panel.visible = false
	add_child(map_panel)
	var map_box := VBoxContainer.new()
	map_box.add_theme_constant_override("separation", 8)
	map_panel.add_child(map_box)
	map_box.add_child(_text("SECTOR MAP", 25, WHITE))
	map_image = TextureRect.new()
	map_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map_image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_image.custom_minimum_size = Vector2(240, 180)
	map_box.add_child(map_image)
	map_layer = Control.new()
	map_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_image.add_child(map_layer)
	var legend := _text("NORTHSTAR  /  HOSTILES  /  WINGMEN  /  OBJECTIVES", 15, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	map_box.add_child(legend)
	map_box.add_child(_text("M  CLOSE MAP", 13, MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	board_panel = _card(0, 0)
	board_panel.anchor_left = 0.20
	board_panel.anchor_right = 0.80
	board_panel.anchor_top = 0.18
	board_panel.anchor_bottom = 0.82
	board_panel.z_index = 21
	board_panel.visible = false
	add_child(board_panel)
	var board_box := VBoxContainer.new()
	board_box.add_theme_constant_override("separation", 10)
	board_panel.add_child(board_box)
	board_title = _text("MISSION BOARD", 27, WHITE)
	board_box.add_child(board_title)
	board_objective = _text("", 18, GOLD)
	board_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	board_box.add_child(board_objective)
	board_status = _text("", 16, CYAN)
	board_box.add_child(board_status)
	board_metrics = _text("", 16, WHITE)
	board_box.add_child(board_metrics)
	var close_hint := _text("TAB CLOSE   /   M MAP", 14, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	board_box.add_child(close_hint)

	debug_panel = _card(390, 0)
	debug_panel.anchor_left = 0.02
	debug_panel.anchor_right = 0.02
	debug_panel.anchor_top = 0.18
	debug_panel.anchor_bottom = 0.18
	debug_panel.visible = false
	debug_panel.z_index = 30
	add_child(debug_panel)
	debug_text = _text("", 14, CYAN)
	debug_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	debug_panel.add_child(debug_text)

	tuning_panel = _card(410, 0)
	tuning_panel.anchor_left = 0.70
	tuning_panel.anchor_right = 0.70
	tuning_panel.anchor_top = 0.18
	tuning_panel.anchor_bottom = 0.18
	tuning_panel.visible = false
	tuning_panel.z_index = 31
	add_child(tuning_panel)
	tuning_text = _text("", 14, WHITE)
	tuning_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tuning_panel.add_child(tuning_text)

func _card(width: float, height: float) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(width, height)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.012, 0.037, 0.061, 0.86)
	style.border_color = Color(0.40, 0.72, 0.78, 0.40)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	return panel

func _vbox(parent: Control, separation: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", separation)
	parent.add_child(box)
	return box

func _text(value: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func set_chart(texture: Texture2D) -> void:
	if map_image != null:
		map_image.texture = texture

func refresh_state() -> void:
	if game == null: return
	visible = game.state == "playing"
	mode = clampi(int(game.settings.get("hud_mode", 0)), 0, 2)
	full_group.visible = mode == 0
	minimal_group.visible = mode == 1
	map_panel.visible = visible and game.hud.map_open
	board_panel.visible = visible and game.hud.board_open
	_update_text()
	_update_contacts()
	_update_map()
	_update_board()
	_update_debug_panels()

func _update_text() -> void:
	var flight = game.flight
	var mission = game.mission
	var combat = game.combat
	objective_title.text = "%s  /  %s" % [mission.info().kind.to_upper(), mission.annotate()]
	objective_text.text = mission.objective
	off_objective_title.text = "%s  /  %s" % [mission.info().kind.to_upper(), mission.annotate()]
	off_objective_text.text = mission.objective
	compass_text.text = "%03d°" % posmod(roundi(rad_to_deg(flight.heading)), 360)
	radar_text.text = "RADAR  /  3.8 KM"
	score_text.text = "SCORE  %06d" % combat.score
	var hull_color = RED if flight.hp <= 35 else CYAN
	hull_text.text = "HULL  %03d%%" % roundi(flight.hp)
	hull_text.add_theme_color_override("font_color", hull_color)
	hull_bar.value = clampf(flight.hp, 0, 100)
	speed_text.text = "%03d" % roundi(flight.speed * 1.94384)

	minimal_speed_text.text = "%03d" % roundi(flight.speed * 1.94384)
	altitude_text.text = "%03d" % roundi(flight.pos.y)

	minimal_altitude_text.text = "ALT  %d M" % roundi(flight.pos.y)
	power_text.text = "PWR  %d%%" % roundi(flight.throttle * 100)

	minimal_power_text.text = "POWER  %d%%" % roundi(flight.throttle * 100)
	fuel_text.text = "FUEL  %d%%" % roundi(flight.fuel * 100)

	minimal_fuel_text.text = "FUEL  %d%%" % roundi(flight.fuel * 100)
	ammo_text.text = "GUN  %03d     MSL  %02d     FLR  %02d" % [combat.ammo, combat.missiles, combat.flares]
	var active_prompts = ["R TARGET", "F MISSILE", "C FLARE", "V VIEW", "F1 HELP"]
	if game.panel != null and game.panel.has_method("binding_label") and game.panel.get("s") != null:
		var binding_prefix := "pad" if _active_input_device() == "GAMEPAD" else "key"
		var system_prefix := "syspad" if binding_prefix == "pad" else "syskey"
		active_prompts = [game.panel.binding_label(binding_prefix + "/lock") + " TARGET", game.panel.binding_label(binding_prefix + "/missile") + " MISSILE", game.panel.binding_label(binding_prefix + "/flare") + " FLARE", game.panel.binding_label(system_prefix + "/camera") + " VIEW", game.panel.binding_label(system_prefix + "/help") + " HELP"]
	prompt_text.text = "    ".join(active_prompts)
	wingman_text.text = _wingman_prompt()
	alert_text.text = "\n".join(_alerts())
	alert_text.visible = not alert_text.text.is_empty()
	notice_text.text = game.notice if game.notice_time > 0 else ""
	notice_text.visible = not notice_text.text.is_empty()
	radio_text.text = "RADIO  /  FLIGHT CONTROL\n" + game.sound.subtitle_line if bool(game.settings.get("subtitles", true)) and not game.sound.subtitle_line.is_empty() else ""
	radio_text.visible = not radio_text.text.is_empty()
	wingman_text.visible = not wingman_text.text.is_empty() and mode != 2
	var essentials := alert_text.visible or notice_text.visible or radio_text.visible or wingman_text.visible
	off_objective_title.visible = mode == 2
	off_objective_text.visible = mode == 2
	vital_group.visible = essentials or mode == 2

func _tracking_status() -> String:
	var source = game.input
	if source.status == "tracking": return "TRACKING  /  %s %d%%" % [source.packet.gesture.to_upper(), roundi(source.packet.confidence * 100)]
	if source.status == "calibrating": return "CALIBRATING  /  %02d%%" % int(source.packet.cal * 100)
	return "INPUT  /  " + source.status.to_upper().replace("_", " ")

func _active_input_device() -> String:
	if game.panel == null:
		return "KEYBOARD"
	var screens = game.panel.get("control_screens")
	if screens != null:
		return str(screens.get("input_device"))
	return "KEYBOARD"

func _wingman_prompt() -> String:
	if not game.squad.has_wingmen(): return ""
	var system_prefix := "syspad" if _active_input_device() == "GAMEPAD" else "syskey"
	return "WINGMAN  %s   /   %s ATTACK   ·   %s COVER" % [game.squad.wingman_order.to_upper(), game.panel.binding_label(system_prefix + "/wing_attack"), game.panel.binding_label(system_prefix + "/wing_cover")]

func _alerts() -> Array[String]:
	var alerts: Array[String] = []
	var flight = game.flight
	var combat = game.combat
	if combat.incoming: alerts.append("MISSILE INCOMING  /  %s  /  C FLARES" % game.hud.missile_direction())
	if combat.hurt > 0.14: alerts.append("AIRFRAME HIT  /  HULL %d%%" % roundi(flight.hp))
	if not flight.grounded:
		var approach = flight.pos + flight.vel * 1.75
		if approach.y < game.world.height_at(approach.x, approach.z) + 55 and not flight.gear: alerts.append("PULL UP")
		if flight.stall: alerts.append("STALL")
	if flight.fuel < 0.15: alerts.append("LOW FUEL")
	if game.controls.get("assist", false): alerts.append("HAND LOST  /  LEVEL HOLD")
	elif game.input.status == "lost": alerts.append("HAND LOST  /  MANUAL")
	if game.input.status != "offline" and not game.input.packet.get("light", true): alerts.append("LOW LIGHT")
	if combat.locked: alerts.append("WEAPON LOCK  /  " + str(game.squad.target.get("name", "CONTACT")))
	return alerts.slice(0, 4)

func _update_contacts() -> void:
	if mode != 0 or not visible:
		for node in contact_labels.values(): node.visible = false
		return
	var alive := {}
	for unit in game.squad.units:
		if float(unit.get("hp", 0.0)) <= 0: continue
		var key = str(unit.get("id", unit.get("name", "contact")))
		alive[key] = true
		var label: Label = contact_labels.get(key)
		if label == null:
			label = _text("", 13, WHITE)
			contact_layer.add_child(label)
			contact_labels[key] = label
		var unit_pos: Vector3 = unit.get("pos", Vector3.ZERO)
		var distance = game.flight.pos.distance_to(unit_pos)
		label.text = "%s  /  %s  /  %s" % [str(unit.get("name", "CONTACT")).to_upper(), str(unit.get("kind", "UNKNOWN")).to_upper(), ("%.1f KM" % (distance / 1000.0)) if distance >= 1000 else "%d M" % roundi(distance)]
		label.add_theme_color_override("font_color", game.hud.team_color(int(unit.get("team", 0))))
		var point = game.camera.unproject_position(unit_pos)
		label.visible = not game.camera.is_position_behind(unit_pos) and Rect2(Vector2.ZERO, size).has_point(point)
		if label.visible:
			var width = label.get_combined_minimum_size().x
			label.position = Vector2(clampf(point.x - width * 0.5, 8, maxf(8, size.x - width - 8)), clampf(point.y - 52, 8, maxf(8, size.y - 26)))
	for key in contact_labels.keys():
		if not alive.has(key):
			contact_labels[key].queue_free()
			contact_labels.erase(key)

func _update_map() -> void:
	if not map_panel.visible:
		return
	var entries: Array = []
	entries.append(["PLAYER", game.flight.pos, WHITE])
	for unit in game.squad.units:
		if unit.hp > 0: entries.append([unit.name.to_upper(), unit.pos, game.hud.team_color(unit.team)])
	for i in game.mission.markers.size():
		entries.append(["GOAL %02d" % (i + 1), game.mission.markers[i], GOLD])
	var alive := {}
	for entry in entries:
		var key: String = str(entry[0])
		alive[key] = true
		var label: Label = map_markers.get(key)
		if label == null:
			label = _text("", 11, WHITE)
			map_layer.add_child(label)
			map_markers[key] = label
		label.text = "● " + key
		label.add_theme_color_override("font_color", entry[2])
		var world_position: Vector3 = entry[1]
		var normalized := Vector2(0.5 + world_position.x / 18432.0, 0.5 + world_position.z / 18432.0).clamp(Vector2.ZERO, Vector2.ONE)
		var label_size = label.get_combined_minimum_size()
		label.position = Vector2(normalized.x * map_layer.size.x - label_size.x * 0.5, normalized.y * map_layer.size.y - label_size.y * 0.5)
	for key in map_markers.keys():
		if not alive.has(key):
			map_markers[key].queue_free()
			map_markers.erase(key)

func _update_board() -> void:
	var mission = game.mission
	board_title.text = mission.full_name().to_upper() + "  /  MISSION BOARD"
	board_objective.text = mission.objective
	board_status.text = mission.annotate() + "   /   " + mission.result if not mission.result.is_empty() else mission.annotate()
	var flight = game.flight
	board_metrics.text = "HULL  %03d%%      ENGINE  %03d%%      WINGS  %03d%%      BOOST  %03d%%\nSCORE  %06d      DOWNED  %03d      TIME  %02d:%02d" % [roundi(flight.hp), roundi(flight.engine * 100), roundi(flight.wing * 100), roundi(flight.reserve * 100), game.combat.score, game.combat.kills, int(mission.time / 60), int(mission.time) % 60]

func _update_debug_panels() -> void:
	var hud_debug := bool(_hud_value("debug", false))
	var tuning_debug := bool(_hud_value("tuning_debug", false))
	debug_panel.visible = visible and OS.is_debug_build() and hud_debug
	tuning_panel.visible = visible and OS.is_debug_build() and tuning_debug
	if not debug_panel.visible and not tuning_panel.visible:
		return
	var source = game.input
	var packet = source.packet
	var latency := "--" if source.status in ["offline", "disabled", "port busy"] else "%.1f ms" % source.latency
	debug_text.text = "FPS  %d    /    3D  %d%%\nCAPTURE TO PHYSICS   %s\nTRACKER   %s\nROLL %+0.2f   PITCH %+0.2f   YAW %+0.2f\nTHROTTLE %+.2f  /  SEQ %d\nAOA %.1f DEG  /  ENGINE %d%%" % [Engine.get_frames_per_second(), game.settings.scale * 100, latency, source.status.to_upper(), packet.get("roll", 0), packet.get("pitch", 0), packet.get("yaw", 0), packet.get("throttle", 0), packet.get("seq", 0), rad_to_deg(game.flight.aoa), game.flight.engine * 100]
	if tuning_panel.visible:
		var flight = game.flight
		var labels := ["ROLL RATE", "PITCH RATE", "YAW RATE", "STALL SPEED", "%s G LIMIT" % [ ["ARCADE", "NORMAL", "REALISTIC"][flight.level] ]]
		var values := ["%.2f rad/s" % flight.cfg.roll_rate, "%.2f rad/s" % flight.cfg.pitch_rate, "%.2f rad/s" % flight.cfg.yaw_rate, "%.0f m/s" % flight.cfg.stall_speed, "%.2f g" % flight.cfg.g_limits[flight.level]]
		var rows: Array[String] = ["DEBUG TUNING  /  F4 CLOSE"]
		for index in labels.size():
			rows.append(("> " if index == int(_hud_value("tuning_cursor", 0)) else "  " ) + labels[index] + "    " + values[index])
		rows.append("UP / DOWN SELECT     LEFT / RIGHT ADJUST")
		tuning_text.text = "\n".join(rows)

func _hud_value(key: String, fallback):
	if game == null or game.hud == null:
		return fallback
	if game.hud is Dictionary:
		return game.hud.get(key, fallback)
	var value = game.hud.get(key)
	return fallback if value == null else value
````

### Skybreak/game/ui/hud_controls.gd.uid

````text
uid://c4oxs8ov6w4ls
````

### Skybreak/game/ui/ink.gd

````gdscript
extends Control
var DISPLAY=typeface("Display")
var BODY=typeface("Body")
var MONO=typeface("Mono")
func typeface(face):
	var path="res://fonts/"+face+".ttf"
	if ResourceLoader.exists(path):
		var loaded=load(path)
		if loaded: return loaded
	return ThemeDB.fallback_font
const WHITE=Color("f9fbfe")
const GOLD=Color("ffb338")
const DIM=Color("b2c4d4")
const CYAN=Color("79eede")
const DARK=Color("0b1825")
const BLUE=Color("60bfff")
const RED=Color("ff6659")
const LINE=Color(.79,.87,1,.25)
const SHADE=Color(.022,.057,.094,.84)
var game
func setup(g): game=g
func refresh(): queue_redraw()
func box(x,y,w,h,c): draw_rect(Rect2(x,y,w,h),c)
func edge(x,y,w,h,c=LINE,n=1.): draw_rect(Rect2(x,y,w,h),c,false,n)
func line(a,b,c=LINE,n=1.): draw_line(a,b,c,n,true)
func label(x,y,s,n=18,c=WHITE,font=null,align=0,shadow=false):
	if font==null: font=BODY
	var p=Vector2(round(x),round(y))
	if align: p.x-=round(font.get_string_size(str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n).x*align*.5)
	if shadow: draw_string_outline(font,p,str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n,4,Color(.0,.025,.055,.67))
	draw_string(font,p,str(s),HORIZONTAL_ALIGNMENT_LEFT,-1,n,c)
func micro(x,y,s,c=DIM,n=15,align=0,shadow=false): label(x,y,s,n,c,MONO,align,shadow)
func title(x,y,s,n=60,c=WHITE,align=0): label(x,y,s,n,c,DISPLAY,align)
func para(x,y,s,w,n=22,c=WHITE):
	var a=""
	for word in s.split(" "):
		if BODY.get_string_size(a+word,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x>w:
			label(x,y,a,n,c)
			a=""
			y+=n+7
		a+=word+" "
	label(x,y,a,n,c)
	return y+n+7
func bar(x,y,w,h,v,c):
	box(x,y,w,h,Color(.68,.8,.88,.2))
	box(x,y,w*clampf(v,0,1),h,c)
func crest(p,s,col):
	for k in [-1,1]:
		var a=Vector2(s*k,s)
		draw_colored_polygon([p+Vector2(0,-.66)*a,p+Vector2(.21,-.06)*a,p+Vector2(1,-.4)*a,p+Vector2(.86,-.08)*a,p+Vector2(.14,.24)*a,p+Vector2(0,.71)*a],col)
		draw_colored_polygon([p+Vector2(.76,.12)*a,p+Vector2(.27,.34)*a,p+Vector2(.21,.55)*a,p+Vector2(.65,.36)*a],col)
func diamond(p,r,c):
	var x=Vector2(r,0)
	var y=Vector2(0,r)
	draw_polyline([p-y,p+x,p+y,p-x,p-y],c,2,true)
func plane(p,s,a,c):
	var points=PackedVector2Array()
	for v in [Vector2(0,-1),Vector2(.16,-.15),Vector2(.96,.48),Vector2(.15,.32),Vector2(.29,.87),Vector2(0,.72),Vector2(-.29,.87),Vector2(-.15,.32),Vector2(-.96,.48),Vector2(-.16,-.15)]: points.append(p+v.rotated(a)*s)
	draw_colored_polygon(points,c)
````

### Skybreak/game/ui/ink.gd.uid

````text
uid://dfkhrk4yhix8o
````

### Skybreak/game/ui/panel.gd

````gdscript
extends "res://ui/ink.gd"
# Retained hit regions share the exact drawing coordinates of the menu.
var page="home"
var history=[]
var choice=0
var cursor=0
var items=[]
var elapsed=0.
var sliding=""
var slide_rect=Rect2()
var section=0
var focus_was_mouse=false
var hover=Vector2(-1,-1)
var binding_target=""
var s
var startup_splash_pending=true
var launch_pending=false
var splash_elapsed=0.0
var control_screens=preload("res://ui/control_screens.gd").new()
const OPTIONS={"quality":["Low","Medium","High","Ultra"],"upscaler":["Bilinear","FSR 1","FSR 2"],"antialiasing":["Off","FXAA","SMAA"],"time":["Dawn","Noon","Sunset","Night","Cycle"],"weather":["Clear","Overcast","Rain","Fog","Storm"],"difficulty":["Arcade","Normal","Realistic"],"fps":[30,45,60,75,90,120,144]}
const SLIDERS={"roll":[.25,2.],"pitch":[.25,2.],"yaw":[.25,2.],"scale":[.5,1.],"dead_zone":[0.,.4],"response_curve":[.5,2.],"camera_fov":[55.,78.],"shake_strength":[0.,1.],"master":[0.,1.],"music":[0.,1.],"sfx":[0.,1.],"ui_scale":[.8,1.3]}
const CONTROL_FIELDS=[["Mouse aim","mouse_aim"],["Invert pitch","pitch_invert"],["Controller dead zone","dead_zone"],["Response curve","response_curve"],["Camera FOV","camera_fov"],["Shake strength","shake_strength"],["VSync","vsync"]]
const KEY_AXIS_SLOTS=["pitch_negative","pitch_positive","roll_negative","roll_positive","yaw_negative","yaw_positive","throttle_negative","throttle_positive"]
const KEY_AXIS_LABELS=["Pitch down","Pitch up","Roll left","Roll right","Yaw left","Yaw right","Throttle down","Throttle up"]
const AXIS_SLOTS=["pitch","roll","yaw","throttle"]
const AXIS_LABELS=["Pitch axis","Roll axis","Yaw axis","Throttle axis"]
const ACTION_SLOTS=["gun","missile","lock","flare","boost","gear","prev","next"]
const ACTION_LABELS={"gun":"Fire guns","missile":"Launch missile","lock":"Lock target","flare":"Release flares","boost":"Boost","gear":"Landing gear","prev":"Previous weapon","next":"Next weapon"}
const SYSTEM_SLOTS=["pause","camera","map","board","calibrate","preview","fullscreen","bomb","help","wing_attack","wing_cover"]
const SYSTEM_LABELS={"pause":"Pause flight","camera":"Change view","map":"Toggle map","board":"Mission board","calibrate":"Calibrate hand input","preview":"Camera preview","fullscreen":"Fullscreen","bomb":"Drop bomb","help":"Controls help","wing_attack":"Wingman attack","wing_cover":"Wingman cover"}
const FIELDS=[[["Quality","quality"],["3D upscaler","upscaler"],["Anti-aliasing","antialiasing"],["Render scale","scale"],["Frame cap","fps"],["Time of day","time"],["Weather","weather"],["Sun shadows","shadows"],["Ambient occlusion","ssao"],["Bloom","bloom"],["Motion blur","blur"],["Tone mapping","tonemap"],["Lens flare","lens"],["Film grain","grain"],["Camera shake","shake"]],[["Flight model","difficulty"],["Gesture input","gestures"],["Camera preview","preview"],["Roll sensitivity","roll"],["Pitch sensitivity","pitch"],["Yaw sensitivity","yaw"]],[["Master","master"],["Music","music"],["Flight + radio","sfx"]]]

func setup(g):
	super.setup(g)
	s=g.settings
	control_screens.setup(self)
	add_child(control_screens)

func _process(delta):
	if page=="splash":
		splash_elapsed+=delta
		if splash_elapsed>=1.15:
			show_page("home")

func show_page(p,remember=false):
	if p=="home" and startup_splash_pending and not game.testing:
		p="splash"
		startup_splash_pending=false
		splash_elapsed=0.0
	if p!="loading": launch_pending=false
	if remember: history.append([page,cursor])
	else: history.clear()
	page=p
	binding_target=""
	cursor=0
	if p=="bindings_gamepad": cursor=1
	elif p=="bindings_system": cursor=2
	elapsed=0.
	sliding=""
	items.clear()
	focus_was_mouse=false
	queue_redraw()
	control_screens.sync()

func back():
	if page=="loading": launch_pending=false
	if history:
		var last=history.pop_back()
		page=last[0]
		cursor=last[1]
		items.clear()
		elapsed=0.
		control_screens.sync()
	elif game.state=="pause": game.resume_game()
	elif game.state=="result": game.home()
	elif page=="home": show_page("quit",true)

func toggle_help():
	if page=="help":
		back()
		if page=="pause": game.resume_game()
	else: show_page("help",true)

func change(k,direction=1):
	if k in SLIDERS: s[k]=clampf(s[k]+direction*.05,SLIDERS[k][0],SLIDERS[k][1])
	elif k in OPTIONS:
		var values=OPTIONS[k]
		var n=values.find(int(s[k])) if k=="fps" else int(s[k])
		n=posmod(n+direction,values.size())
		if k=="quality": game.graphics.preset(n)
		else: s[k]=values[n] if k=="fps" else n
	else: s[k]=not s[k]
	game.graphics.apply()
	if k=="vsync": game.apply_sync_settings()
	game.save_settings()

func activate(key,direction=1):
	game.sound.play_event("click")
	if key.begins_with("bind/"):
		binding_target=key.substr(5)
		queue_redraw()
		return
	var value=key.get_slice("/",1)
	match key.get_slice("/",0):
		"brief":
			var requested=int(value)
			if requested < 6 and not game.testing and not game.pilot.campaign.is_unlocked(requested):
				game.notify("Complete the previous mission first")
				return
			choice=requested; show_page("briefing",true)
		"fly": launch_sortie()
		"next": choice=game.mission.id+1; show_page("briefing",true)
		"again": game.start(game.mission.id)
		"retry": game.retry_sortie()
		"resume": game.resume_game()
		"home": game.home()
		"end": game.finish(true,"Sortie ended by pilot")
		"exit": game.shutdown()
		"back": back()
		"buy":
			if game.pilot.buy(value):
				game.fit_player()
				game.notify(value.capitalize()+" equipped")
			else: game.notify("Upgrade at maximum" if game.pilot.level_of(value)==4 else "Insufficient credits")
		"set": change(value,direction)
		"section": section=int(value); cursor=section; items.clear()
		"calibrate": game.calibrate()
		"bindings": show_page("bindings",true)
		"bindings_keyboard": show_page("bindings_keyboard",true)
		"bindings_gamepad": show_page("bindings_gamepad",true)
		"bindings_system": show_page("bindings_system",true)
		"reset_keyboard": reset_bindings("key")
		"reset_gamepad": reset_bindings("pad")
		"reset_system": reset_bindings("system")
		_: show_page(key,true)
	control_screens.rebuild()

func launch_sortie():
	if launch_pending: return
	launch_pending=true
	show_page("loading",true)
	await get_tree().create_timer(0.35).timeout
	if launch_pending and page=="loading":
		launch_pending=false
		game.start(choice)

func reset_bindings(device):
	var defaults=game.input.DEFAULT_BINDINGS
	var groups=["keyboard_axes","keyboard_actions"] if device=="key" else (["pad_axes","pad_actions"] if device=="pad" else ["system_keys","system_pad"])
	for group in groups: s.bindings[group]=defaults[group].duplicate(true)
	game.save_settings()
	var device_name="Keyboard" if device=="key" else ("Gamepad" if device=="pad" else "System")
	game.notify("%s bindings restored"%device_name)
	queue_redraw()

func binding_label(target):
	var parts=target.split("/")
	if parts.size()!=2: return "BIND"
	var device=parts[0]
	var slot=parts[1]
	if device=="syskey":
		var code=int(s.bindings.system_keys[slot])
		return OS.get_keycode_string(code) if code>0 else "Unbound"
	if device=="syspad":
		var button_id=int(s.bindings.system_pad[slot])
		return pad_button_name(button_id) if button_id>=0 else "Unbound"
	if device=="key":
		if slot in ACTION_SLOTS: return OS.get_keycode_string(int(s.bindings.keyboard_actions[slot]))
		var axis=slot.get_slice("_",0)
		var index=1 if slot.ends_with("positive") else 0
		return OS.get_keycode_string(int(s.bindings.keyboard_axes[axis][index]))
	if slot in ACTION_SLOTS: return pad_button_name(int(s.bindings.pad_actions[slot]))
	var axis_binding=s.bindings.pad_axes[slot]
	if typeof(axis_binding)==TYPE_DICTIONARY: return "LT / RT"
	return pad_axis_name(int(axis_binding[0]))+(" +" if float(axis_binding[1])>0 else " -")

func pad_button_name(index):
	var names={0:"A",1:"B",2:"X",3:"Y",4:"Back",5:"Guide",6:"Start",7:"L stick",8:"R stick",9:"LB",10:"RB",11:"D-pad Up",12:"D-pad Down",13:"D-pad Left",14:"D-pad Right",15:"Misc",16:"Paddle 1",17:"Paddle 2",18:"Paddle 3",19:"Paddle 4",20:"Touchpad"}
	return names.get(index,"Button %d"%index)

func pad_axis_name(index):
	var names={0:"Left X",1:"Left Y",2:"Right X",3:"Right Y",4:"LT",5:"RT",6:"Axis 6",7:"Axis 7",8:"Axis 8",9:"Axis 9"}
	return names.get(index,"Axis %d"%index)

func capture_binding(event):
	# Consume capture input before rebuilding or forwarding it to focused Controls.
	# Otherwise Enter/A can activate the newly focused control after a capture.
	get_viewport().set_input_as_handled()
	if event is InputEventJoypadButton and event.pressed and event.button_index==JOY_BUTTON_BACK:
		# The dedicated Back button cancels capture while face buttons remain bindable.
		binding_target=""
		queue_redraw()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		binding_target=""
		queue_redraw()
		return
	var parts=binding_target.split("/")
	if parts.size()!=2: binding_target=""; return
	var device=parts[0]
	var slot=parts[1]
	if device in ["key","syskey"] and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_ESCAPE: binding_target=""; queue_redraw(); return
		var code=int(event.physical_keycode if event.physical_keycode else event.keycode)
		if code<=0: return
		if device=="syskey": s.bindings.system_keys[slot]=code
		elif slot in ACTION_SLOTS: s.bindings.keyboard_actions[slot]=code
		else:
			var axis=slot.get_slice("_",0)
			var index=1 if slot.ends_with("positive") else 0
			s.bindings.keyboard_axes[axis][index]=code
		binding_target=""
		game.save_settings()
		queue_redraw()
	elif device in ["pad","syspad"] and event is InputEventJoypadButton and event.pressed and (slot in ACTION_SLOTS or device=="syspad"):
		if device=="syspad": s.bindings.system_pad[slot]=event.button_index
		else: s.bindings.pad_actions[slot]=event.button_index
		binding_target=""
		game.save_settings()
		queue_redraw()
	elif device=="pad" and event is InputEventJoypadMotion and absf(event.axis_value)>=0.65 and slot in AXIS_SLOTS:
		s.bindings.pad_axes[slot]=[event.axis,signf(event.axis_value)]
		binding_target=""
		game.save_settings()
		queue_redraw()

func adjust_slide(x):
	var ratio=clampf((x-slide_rect.position.x)/slide_rect.size.x,0,1)
	s[sliding]=snappedf(lerpf(SLIDERS[sliding][0],SLIDERS[sliding][1],ratio),.01)
	if sliding=="scale": game.get_viewport().scaling_3d_scale=s.scale

func handle(e):
	if not page: return
	if page=="splash":
		if (e is InputEventKey or e is InputEventJoypadButton) and e.pressed:
			show_page("home")
			get_viewport().set_input_as_handled()
		elif e is InputEventMouseButton and e.pressed:
			show_page("home")
			get_viewport().set_input_as_handled()
		return
	if binding_target:
		var previous_target=binding_target
		capture_binding(e)
		if previous_target and not binding_target:
			control_screens.rebuild()
		return
	if e is InputEventMouse:
		hover=e.position
		if e is InputEventMouseMotion and sliding:
			adjust_slide(e.position.x)
			return
		if e is InputEventMouseButton and not e.pressed:
			if sliding: sliding=""; game.save_settings()
			return
		for i in items.size():
			var item=items[i]
			if not item[0].has_point(hover): continue
			focus_was_mouse=true
			cursor=i
			if e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
				if item[2].has_area() and item[2].grow(10).has_point(hover):
					sliding=item[1].get_slice("/",1)
					slide_rect=item[2]
					adjust_slide(e.position.x)
				else: activate(item[1],-1 if e.button_index==MOUSE_BUTTON_RIGHT else 1)
			return
		return
	var k=0
	if e is InputEventKey and e.pressed and not e.echo: k=e.keycode
	elif e is InputEventJoypadButton and e.pressed: k={JOY_BUTTON_A:KEY_ENTER,JOY_BUTTON_B:KEY_ESCAPE,JOY_BUTTON_DPAD_UP:KEY_UP,JOY_BUTTON_DPAD_DOWN:KEY_DOWN,JOY_BUTTON_DPAD_LEFT:KEY_LEFT,JOY_BUTTON_DPAD_RIGHT:KEY_RIGHT,JOY_BUTTON_START:KEY_ENTER}.get(e.button_index,0)
	if k==KEY_ESCAPE: back(); return
	if not items or not k: return
	focus_was_mouse=false
	if k in [KEY_DOWN,KEY_TAB,KEY_UP]: cursor=posmod(cursor+(-1 if k==KEY_UP else 1),items.size())
	elif k in [KEY_RIGHT,KEY_LEFT] and items[cursor][1].begins_with("set/"): activate(items[cursor][1],1 if k==KEY_RIGHT else -1)
	elif k in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: activate(items[cursor][1])

func region(r,key,slide=Rect2()):
	items.append([r,key,slide])
	return items.size()-1==cursor

func button(x,y,w,h,txt,key,primary=false,tag=""):
	var hot=region(Rect2(x,y,w,h),key)
	var fill=GOLD if hot else (Color(.1,.19,.26,.85) if primary else Color(.03,.075,.12,.74))
	var fg=DARK if hot else WHITE
	var inset=12.
	draw_colored_polygon([Vector2(x,y),Vector2(x+w,y),Vector2(x+w,y+h-inset),Vector2(x+w-inset,y+h),Vector2(x,y+h)],fill)
	if not hot:
		line(Vector2(x,y+h),Vector2(x+w-inset,y+h),LINE)
		if primary: box(x,y,4,h,GOLD)
	var pad=24 if not hot else 31
	label(x+pad,y+h*.5+8,txt,23,fg)
	if tag: micro(x+w-22,y+h*.5+5,tag,DARK if hot else DIM,15,2)
	else:
		var p=Vector2(x+w-31,y+h*.5)
		draw_polyline([p+Vector2(-4,-7),p+Vector2(3,0),p+Vector2(-4,7)],fg,2.5,true)

func _draw():
	items.clear()
	if not page: return
	if control_screens.owns_page(page): return
	elapsed+=get_process_delta_time()
	var compact=page in ["home","campaign","briefing","hangar"]
	if compact:
		# A single interpolated scrim lets the aircraft and live sky show through.
		var a=Color(.012,.038,.071,.96)
		var b=Color(.023,.059,.097,.0)
		draw_polygon([Vector2(0,0),Vector2(910,0),Vector2(1050,900),Vector2(0,900)],[a,b,b,a])
		if page!="home": box(0,0,683,900,Color(.02,.05,.083,.74))
	else: box(0,0,1600,900,Color(.017,.042,.074,.916))
	draw_polygon([Vector2(0,612),Vector2(1600,612),Vector2(1600,900),Vector2(0,900)],[Color(0,0,0,0),Color(0,0,0,0),SHADE,SHADE])
	crest(Vector2(110,65),28,GOLD)
	micro(157,71,"N O R T H S T A R    /    A I R   W I N G",WHITE,15)
	var p=game.pilot
	box(1185,39,333,53,Color(.023,.06,.095,.78))
	micro(1206,72,p.rank_name().to_upper()+"  ·  %d XP"%p.data.xp,WHITE,16)
	micro(1498,72,"%d CR"%p.data.credits,GOLD,16,2)
	bar(1185,90,333,3,(p.data.xp%500)/500.,GOLD)
	var dy=13.*exp(-elapsed*14.)
	draw_set_transform(Vector2(0,dy))
	match page:
		"home":
			title(72,257,"SKYBREAK",132)
			box(86,286,51,3,GOLD)
			micro(157,293,"COMBAT FLIGHT SIMULATOR",GOLD,18)
			var rows=[["Campaign","campaign","01"],["Dogfight Arena","brief/7","02"],["Free Flight","brief/6","03"],["Flight School","brief/8","04"],["Hangar","hangar","05"],["Settings","settings","06"]]
			for i in rows.size():
				var row=rows[i]
				button(85,353+i*66,384,58,row[0],row[1],i==0,row[2])
			var r=region(Rect2(85,757,140,44),"quit")
			micro(87,785,"EXIT GAME",GOLD if r else DIM,16)
			micro(1506,733,"ACTIVE AIRCRAFT",WHITE,15,2,true)
			title(1506,783,p.data.selected.to_upper(),51,WHITE,2)
			box(1522,720,4,62,GOLD)
		"campaign":
			title(80,191,"CAMPAIGN",76)
			micro(86,231,"ARCHIPELAGO   /   MISSION SELECT",GOLD,17)
			for i in 6:
				var data=game.mission.DATA[i]
				var locked = not game.pilot.campaign.is_unlocked(i)
				button(85,274+i*77,520,68,"0%d     %s"%[i+1,data.name],"brief/"+str(i),i in p.data.cleared,"LOCKED" if locked else ("CLEARED" if i in p.data.cleared else data.kind))
			button(85,756,174,47,"Back","back")
		"briefing":
			var data=game.mission.DATA[choice]
			micro(86,181,"FLIGHT BRIEFING    /    "+data.kind,GOLD,16)
			title(80,266,data.name.to_upper(),73)
			var y=para(86,326,data.brief,514,24)
			micro(86,y+43,"OBJECTIVE",CYAN,16)
			y=para(86,y+82,data.objective,515,22)
			var story_link=game.pilot.campaign.story_link_for(choice)
			if not story_link.is_empty():
				micro(86,y+34,"STORY LINK  /  "+story_link,DIM,14)
			micro(86,y+58,p.data.selected.to_upper()+"   /   "+OPTIONS.difficulty[s.difficulty].to_upper(),DIM,17)
			if choice==7: records(86,600)
			button(85,701,330,66,"Launch flight","fly",true)
			button(431,701,170,66,"Back","back")
		"hangar": hangar()
		"pause","quit","result": modal()
		"help": guide()
		"settings": settings_view()
		"bindings": bindings_hub()
		"bindings_keyboard": bindings_view("key")
		"bindings_gamepad": bindings_view("pad")
		"bindings_system": bindings_system_view()
	draw_set_transform(Vector2.ZERO)
	line(Vector2(85,823),Vector2(1516,823),LINE)
	var status=game.input.status
	var tracked=status=="tracking"
	draw_circle(Vector2(93,856),5,CYAN if tracked else GOLD)
	micro(113,862,"KEYBOARD  +  "+("HANDS ONLINE" if tracked else "TRACKER "+status.to_upper()),WHITE,15)
	micro(1516,862,"F1   CONTROLS      /      F11   FULLSCREEN      /      ENTER   SELECT",WHITE,15,2)
	if game.notice_time>0:
		box(510,761,590,49,SHADE)
		label(805,793,game.notice,20,GOLD,BODY,1)
	if elapsed<.16: box(0,0,1600,900,Color(.01,.03,.05,.36*(1.-elapsed/.16)))

func hangar():
	var p=game.pilot
	title(80,185,"HANGAR",72)
	micro(86,221,"AIRCRAFT    /    BUY OR EQUIP",GOLD,16)
	for i in 4:
		var kind=p.HANGAR[i]
		var price="%d CR"%p.COSTS[i] if kind not in p.data.owned else ("ACTIVE" if kind==p.data.selected else "OWNED")
		button(85,242+i*57,522,50,kind+"   /   "+["Balanced","Agile","Fast","Armored"][i],"buy/"+kind,false,price)
	micro(86,507,"FLEET UPGRADES    /    FOUR LEVELS",GOLD,16)
	var keys=["speed","armor","missiles","flares"]
	for i in 4:
		var k=keys[i]
		var lvl=p.level_of(k)
		button(85,526+i*54,522,46,k.capitalize()+"     "+str(lvl)+" / 4","buy/"+k,false,"MAX" if lvl>=4 else "%d CR"%p.price(k))
	button(85,756,174,47,"Back","back")

func records(x,y):
	micro(x,y,"ARENA    /    PERSONAL BESTS",CYAN,15)
	var a=game.pilot.data.scores
	for i in 5: micro(x+i*102,y+36,"%05d"%a[i] if i<a.size() else "-----",WHITE,18)

func modal():
	var m=game.mission
	match page:
		"quit":
			title(800,367,"EXIT SKYBREAK?",83,WHITE,1)
			button(547,457,245,62,"Stay","back",true)
			button(807,457,245,62,"Exit game","exit")
		"pause":
			micro(800,183,m.full_name().to_upper(),GOLD,18,1)
			title(800,271,"FLIGHT PAUSED",81,WHITE,1)
			var rows=[["Resume","resume"],["Restart","again"],["Settings","settings"],["Controls","help"],["End flight","end"] if m.id in [6,7] else ["Main menu","home"]]
			for i in rows.size(): button(586,327+i*73,428,62,rows[i][0],rows[i][1])
		"result":
			micro(800,193,"DEBRIEF   /   "+m.full_name().to_upper(),GOLD,18,1)
			title(800,302,("FLIGHT COMPLETE" if m.id in [6,7] else "MISSION COMPLETE") if m.won else "AIRCRAFT LOST" if game.flight.hp<=0 or game.flight.crashed else "MISSION FAILED",87,WHITE,1)
			label(800,361,m.result,24,DIM,BODY,1)
			var data=[["SCORE",m.score],["DESTROYED",game.combat.kills],["XP EARNED",game.pilot.payout[0]],["CREDITS",game.pilot.payout[1]]]
			for i in 4:
				var x=460+i*224
				micro(x,450,data[i][0],CYAN,16,1)
				title(x,517,str(data[i][1]),58,WHITE,1)
			if m.id==7: records(570,578)
			var next=m.won and m.id<5
			if next: button(392,662,262,63,"Next mission","next",true)
			button(671 if next else 520,662,262,63,"Fly again","again")
			button(950 if next else 799,662,262,63,"Main menu","home")

func settings_view():
	title(83,185,"SETTINGS",76)
	for i in 3:
		button(518+i*247,127,232,61,["Graphics","Controls","Audio"][i],"section/"+str(i),i==section,"ON" if i==section else "")
	micro(86,254,"SELECT TO CYCLE    /    DRAG TO ADJUST    /    LEFT OR RIGHT ARROW TO FINE-TUNE",DIM,15)
	var fields=FIELDS[section] if section!=1 else FIELDS[1]+CONTROL_FIELDS
	for i in fields.size():
		var field=fields[i]
		var x=85+int(i/8)*735
		var y=280+(i%8)*56
		var k=field[1]
		var slide=Rect2(x+304,y+20,251,12) if k in SLIDERS else Rect2()
		var hot=region(Rect2(x,y,695,55),"set/"+k,slide)
		box(x,y,695,55,Color(.17,.27,.35,.76) if hot else SHADE)
		if hot: box(x,y,4,55,GOLD)
		label(x+20,y+35,field[0],22,WHITE)
		var txt=""
		if k in SLIDERS:
			var v=inverse_lerp(SLIDERS[k][0],SLIDERS[k][1],s[k])
			bar(slide.position.x,y+25,251,4,v,GOLD)
			draw_circle(Vector2(slide.position.x+251*v,y+27),8,WHITE)
			if k in ["dead_zone","shake_strength"]: txt="%d%%"%roundi(s[k]*100)
			elif k=="camera_fov": txt="%d°"%roundi(s[k])
			else: txt="%.2f"%s[k]
		elif k in OPTIONS: txt=str(int(s[k])) if k=="fps" else OPTIONS[k][int(s[k])]
		else: txt="On" if s[k] else "Off"
		micro(x+668,y+35,txt.to_upper(),GOLD if hot else CYAN,19,2)
	if section==1:
		micro(860,658,"TRACKER  /  "+game.input.status.to_upper(),GOLD,16)
		button(820,674,355,59,"Configure bindings","bindings",true)
		button(1190,674,325,59,"Recalibrate","calibrate",false,"J")
	button(85,746,218,56,"Back","back")

func bindings_hub():
	title(83,185,"INPUT BINDINGS",76)
	micro(86,254,"CHOOSE A DEVICE TO CONFIGURE",DIM,16)
	button(85,316,560,76,"Keyboard controls","bindings_keyboard",true)
	button(85,412,560,76,"Gamepad controls","bindings_gamepad")
	para(85,544,"Select a binding, then press a key or move the desired controller control. Escape cancels capture.",650,24)
	button(85,746,218,56,"Back","back")

func bindings_view(device):
	title(83,185,"%s BINDINGS"%["KEYBOARD" if device=="key" else "GAMEPAD"],76)
	button(85,220,210,50,"Keyboard","bindings_keyboard",device=="key")
	button(307,220,210,50,"Gamepad","bindings_gamepad",device=="pad")
	button(529,220,245,50,"System shortcuts","bindings_system")
	micro(86,291,"FLIGHT AXES",GOLD,16)
	micro(840,291,"COMBAT ACTIONS",GOLD,16)
	if device=="key":
		for i in KEY_AXIS_SLOTS.size():
			var slot=KEY_AXIS_SLOTS[i]
			button(85,309+i*51,675,43,KEY_AXIS_LABELS[i],"bind/key/"+slot,false,binding_label("key/"+slot))
	else:
		for i in AXIS_SLOTS.size():
			var slot=AXIS_SLOTS[i]
			button(85,309+i*94,675,60,AXIS_LABELS[i],"bind/pad/"+slot,false,binding_label("pad/"+slot))
	for i in ACTION_SLOTS.size():
		var slot=ACTION_SLOTS[i]
		button(840,309+i*51,675,43,ACTION_LABELS[slot],"bind/%s/%s"%[device,slot],false,binding_label(device+"/"+slot))
	if binding_target:
		var mode="Press a key" if binding_target.begins_with("key/") else "Press a button or move an axis"
		box(524,731,550,45,Color(.03,.12,.18,.95))
		label(799,761,mode+"  /  Esc cancels",20,GOLD,BODY,1)
	else:
		button(840,746,295,56,"Restore defaults","reset_%s"%["keyboard" if device=="key" else "gamepad"])
		button(85,746,218,56,"Back","back")

func bindings_system_view():
	title(83,185,"SYSTEM SHORTCUTS",76)
	button(85,220,210,50,"Keyboard","bindings_keyboard")
	button(307,220,210,50,"Gamepad","bindings_gamepad")
	button(529,220,245,50,"System shortcuts","bindings_system",true)
	micro(105,289,"ACTION",GOLD,16)
	micro(458,289,"KEYBOARD",GOLD,16)
	micro(990,289,"GAMEPAD",GOLD,16)
	for i in SYSTEM_SLOTS.size():
		var slot=SYSTEM_SLOTS[i]
		var y=296+i*39
		box(85,y,340,40,Color(.04,.09,.13,.86))
		label(102,y+27,SYSTEM_LABELS[slot],19,WHITE)
		button(445,y,510,40,binding_label("syskey/"+slot),"bind/syskey/"+slot,false,"KEY")
		button(975,y,540,40,binding_label("syspad/"+slot),"bind/syspad/"+slot,false,"PAD")
	if binding_target:
		var mode="Press a key" if binding_target.begins_with("syskey/") else "Press a gamepad button"
		box(524,746,550,45,Color(.03,.12,.18,.95))
		label(799,776,mode+"  /  Esc cancels",20,GOLD,BODY,1)
	else:
		button(840,746,295,56,"Restore defaults","reset_system")
		button(85,746,218,56,"Back","back")

func guide():
	title(80,183,"FLIGHT CONTROLS",72)
	micro(86,234,"PRIMARY HAND",GOLD,18)
	micro(582,234,"KEYBOARD",GOLD,18)
	micro(974,234,"ACTION",GOLD,18)
	var rows=[["Tilt wrist left / right",binding_label("key/roll_negative")+" / "+binding_label("key/roll_positive"),"Bank left / right"],["Move down / up",binding_label("key/pitch_negative")+" / "+binding_label("key/pitch_positive"),"Nose down / up"],["Move left / right",binding_label("key/yaw_negative")+" / "+binding_label("key/yaw_positive"),"Rudder left / right"],["Open palm / fist",binding_label("key/throttle_positive")+" / "+binding_label("key/throttle_negative"),"Power up / brake"],["Pinch / peace sign",binding_label("key/gun")+" / "+binding_label("key/missile"),"Fire guns / launch when locked"],["Thumbs up / push forward",binding_label("key/gear")+" / "+binding_label("key/boost"),"Landing gear / boost"],["Second hand fist / palm",binding_label("key/lock")+" / "+binding_label("key/flare"),"Select target / flares"],["Second hand swipe",binding_label("key/prev")+" / "+binding_label("key/next"),"Change pinch weapon"],["Camera controls",binding_label("syskey/calibrate")+" / "+binding_label("syskey/preview"),"Recalibrate / show preview"],["Flight views",binding_label("syskey/camera")+" / "+binding_label("syskey/map")+" / "+binding_label("syskey/board"),"Change camera / map / mission"],["Wingman orders",binding_label("syskey/wing_attack")+" / "+binding_label("syskey/wing_cover"),"Attack nearby hostiles / cover your aircraft"],["System","Esc or "+binding_label("syskey/pause"),"Pause / telemetry (F3)"],["Bombing run",binding_label("syskey/bomb"),"Drop over gold objective"]]
	for i in rows.size():
		var y=278+i*38
		if i%2==0: box(82,y-26,1436,37,Color(.48,.7,.9,.072))
		for j in 3: label([96,582,974][j],y,rows[i][j],21,CYAN if j==1 else WHITE)
	button(85,751,226,52,"Back","back")
	micro(358,786,"Hold your hand steady for 3 seconds to calibrate. Level assist starts after 1.5 seconds of hand loss.",DIM,16)
````

### Skybreak/game/ui/panel.gd.uid

````text
uid://dfmthwcfd7cv7
````

## WP9 • Missions and progression

### Skybreak/game/core/mission.gd

````gdscript
extends RefCounted
## One mission state per game. The game owns player death and profile rewards.
## Only live Vector3 coordinates cross from here into HUD and map rendering.

const DATA = [
	{"name":"Glass Harbor", "kind":"ESCORT", "time":600,
	"brief":"Escort Lark across three long legs. She waits at each waypoint until you clear the hunters threatening the route.",
	"objective":"Protect Lark and clear each hunter group at the route markers."},
	{"name":"Ashen Gate", "kind":"BOMBING RUN", "time":600,
	"brief":"Disable four hardened relay sites across the islands. Each needs two accurate payload hits, and its defenders must be cleared before the next site opens.",
	"objective":"Drop two payloads on each relay and clear its defenders."},
	{"name":"First Light", "kind":"INTERCEPT", "time":600,
	"brief":"Control identifies the first unknown group after its scan completes. Clear three hostile groups to reopen the corridor.",
	"objective":"Identify and clear all three intercept groups."},
	{"name":"Iron Veil", "kind":"BASE DEFENSE", "time":600,
	"brief":"Four attack waves are closing on Northstar. Protect the tower and clear each wave before its attackers overwhelm the base.",
	"objective":"Keep Northstar standing and clear all four waves."},
	{"name":"Low Current", "kind":"TERRAIN RUN", "time":600,
	"brief":"Fly three linked courses of six gates. Each leg crosses different terrain and changes altitude.",
	"objective":"Stay low and clear all eighteen gates in order."},
	{"name":"Skyfall", "kind":"BOSS FIGHT", "time":600,
	"brief":"Break two escort screens to expose Leviathan, then finish the carrier after its armor begins to fail.",
	"objective":"Clear both escort screens, then destroy Leviathan."},
	{"name":"Blue Horizon", "kind":"FREE FLIGHT", "time":0,
	"brief":"Explore the islands at your own pace. The runway is marked on your map. Try the cockpit view and practice landing.",
	"objective":"Explore the islands. Return to the runway whenever you like."},
	{"name":"Dogfight Arena", "kind":"SURVIVAL", "time":0,
	"brief":"Survive increasingly large formations. Each cleared wave earns a resupply and a score bonus. The best five runs stay on your pilot record.",
	"objective":"Clear each wave to resupply and build your score."},
	{"name":"Flight School", "kind":"TRAINING", "time":0,
	"brief":"Start with keyboard, then try a gamepad. Flight School includes a mouse-aim exercise. Enable Mouse aim in Controls and move the cursor. Gesture tips appear only with hand input enabled. Exercises are untimed.",
	"objective":"Keyboard: wait 3 seconds. Gamepad: release the stick."}
]
const LESSON_COUNT = 18
const ESCORT_LEGS = 3
const ESCORT_WAYPOINTS = [
	Vector3(6900, 345, -4300), Vector3(-6900, 380, -4800), Vector3(135, 345, 840)
]
const RELAY_POSITIONS = [Vector2(2200, -3500), Vector2(-6500, -4000), Vector2(4000, 6500), Vector2(-7000, 3500)]
const RELAY_HEALTH = 19500.0
const COURSE_POINTS = [
	Vector3(0, 215, -900), Vector3(1100, 245, -2500), Vector3(2300, 190, -4000),
	Vector3(7600, 270, -100), Vector3(7400, 210, 3500), Vector3(5200, 255, 7000),
	Vector3(800, 200, 7900), Vector3(-3200, 240, 7100), Vector3(-6800, 215, 4500),
	Vector3(-7800, 280, 500), Vector3(-6900, 205, -3500), Vector3(-4200, 250, -7300),
	Vector3(-500, 200, -7800), Vector3(3800, 240, -7300), Vector3(7200, 215, -6000),
	Vector3(7800, 285, -2500), Vector3(7000, 210, 1800), Vector3(1500, 200, 7800)
]
const INTERCEPT_GROUPS = [
	["Atlas", "Wasp", "Vector", "Talon"],
	["Talon", "Wasp", "Vector", "Manta"],
	["Atlas", "Talon", "Wasp", "Vector", "Manta"]
]
const INTERCEPT_ANCHORS = [Vector3(-4400, 360, -3600), Vector3(5000, 420, 3600), Vector3(-500, 340, 6500)]
const ESCORT_GROUPS = [
	["Wasp", "Vector", "Talon"],
	["Atlas", "Wasp", "Vector", "Talon"],
	["Manta", "Atlas", "Wasp", "Talon"]
]
const RELAY_GUARDS = [
	["Wasp", "Talon"],
	["Manta", "Wasp", "Talon"],
	["Atlas", "Vector", "Wasp"],
	["Manta", "Atlas", "Talon"]
]
const DEFENSE_GROUPS = [
	["Atlas", "Talon", "Wasp"],
	["Manta", "Talon", "Vector", "Wasp"],
	["Atlas", "Manta", "Wasp", "Vector"],
	["Manta", "Atlas", "Talon", "Vector", "Wasp"]
]
const BOSS_SCREEN_GROUPS = [
	["Talon", "Wasp", "Vector"],
	["Atlas", "Manta", "Talon", "Wasp"]
]
const BOSS_SCREEN_ANCHORS = [Vector3(-4200, 410, -3400), Vector3(5000, 470, 3600)]
const RADIO_OPENERS = [
	"Skybreak, Lark is moving. Keep her clear of the hunters.",
	"Skybreak, mark the relay. Release payloads when the zone lights up.",
	"Three unknown aircraft ahead. Hold fire until control confirms their identity.",
	"Northstar is under attack. Keep the tower standing through all four waves.",
	"Course control, eighteen gates across three legs. Stay low and follow each marker.",
	"Leviathan is closing on the islands. Clear its escorts, then the carrier."
]
var game
var id = 6
var time = 0.0
var stage = 0
var wave = 0
var objective = ""
var protected = {}
var markers = []
var result = ""
var score = 0
var won = false
var limit = 0.0
var elapsed_step = 0.0
var arena_clock = -1.0
var complete = false
var focus = {}
var previous = Vector3.ZERO
var roster = []
var cargo_departure = 0.0
var feedback_stage = 0
var relay_hits = 0
var relay_last_hp = 0.0
var escort_waypoint_index = 0
var relay_index = 0
var cargo_waiting = false
var relay_zone_announced = false

func setup(g):
	game = g

func full_name(): return DATA[id].name
func info(): return DATA[id]

func begin(which):
	id = clampi(int(which), 0, DATA.size() - 1)
	time = 0.0
	stage = 0
	wave = 0
	score = 0
	won = false
	complete = false
	result = ""
	objective = DATA[id].objective
	if id == 8: objective = lesson_text(0)
	feedback_stage = 0
	relay_hits = 0
	relay_last_hp = 0.0
	escort_waypoint_index = 0
	relay_index = 0
	cargo_waiting = false
	protected = {}
	focus = {}
	markers.clear()
	roster.clear()
	elapsed_step = 0.0
	arena_clock = -1.0
	previous = game.flight.pos
	limit = float(DATA[id].time)
	var cfg = game.tuning.mission
	if id in [0, 2, 3]:
		limit = maxf(limit, float(cfg[["escort_time", "", "intercept_time", "defense_time"][id]]))
	if id in [0, 2, 3, 5]:
		var wingman = game.squad.spawn("Kestrel", 1, previous + Vector3(-92, 18, 32))
		wingman.name = "KITE"
		wingman.skill = 1
	match id:
		0:
			protected = game.squad.spawn("Courier", 1, Vector3(135, 345, 840))
			protected.name = "LARK"
			protected.role = "cargo"
			protected.goal = ESCORT_WAYPOINTS[0]
			cargo_departure = protected.pos.z
			markers.assign([protected.pos, protected.goal])
			_spawn_escort_group(0)
		1:
			_start_relay(0)
		2:
			for i in 3:
				var u = game.squad.spawn(["Atlas", "Wasp", "Vector"][i], 2, Vector3([0, -410, 485][i], 420 + 65*i, -2050 + 75*i))
				u.role = "civilian"
				u.goal = Vector3(0, 420, 1200)
				u.vel = Vector3.BACK * 78.0
				roster.append(u)
			markers.append(roster[0].pos)
		3:
			protected = game.squad.spawn("Spire", 1, Vector3(150, game.world.height_at(150, 130) + 5, 130))
			protected.name = "NORTHSTAR"
			protected.role = "objective"
			markers.append(protected.pos)
			_defense_wave()
			stage = 0
		4:
			markers.assign(COURSE_POINTS)
			# Start above the first leg. The pilot still needs to descend and follow all markers.
			game.flight.pos.y = 317.0
			previous = game.flight.pos
		5:
			wave = 1
			_spawn_boss_screen(0)
		6:
			markers.append(Vector3(0, 20, 0))
		7:
			_arena_wave()
		8:
			game.flight.pos.y = 1670.0
			previous = game.flight.pos
	if id < RADIO_OPENERS.size(): _radio(RADIO_OPENERS[id])

func restore_checkpoint(saved_stage: int) -> bool:
	## Rebuild a deterministic mission state from the last campaign milestone.
	## Actor damage, payload count and position are intentionally not serialized.
	if id < 0 or id > 5 or saved_stage <= 0:
		return false
	var max_stage = [ESCORT_LEGS - 1, RELAY_POSITIONS.size() - 1, INTERCEPT_GROUPS.size(), DEFENSE_GROUPS.size(), COURSE_POINTS.size() - 1, 3][id]
	if saved_stage > max_stage: return false
	_clear_hostiles(id == 2)
	match id:
		0:
			if saved_stage >= ESCORT_LEGS: return false
			escort_waypoint_index = saved_stage
			stage = saved_stage
			protected.pos = ESCORT_WAYPOINTS[saved_stage - 1]
			protected.goal = ESCORT_WAYPOINTS[saved_stage]
			protected.model.position = protected.pos
			protected.hp = protected.max_hp
			cargo_waiting = false
			_spawn_escort_group(saved_stage)
			objective = DATA[id].objective
			_radio("Lark is moving to leg %d. Clear the hunters ahead." % (saved_stage + 1))
		1:
			_start_relay(saved_stage)
			game.flight.pos = focus.pos + Vector3.UP * 180.0
			previous = game.flight.pos
			objective = DATA[id].objective
			_radio("Relay %d marked. Clear defenders and land two payloads." % (saved_stage + 1))
		2:
			stage = saved_stage
			wave = saved_stage
			_spawn_intercept_group(saved_stage - 1)
			objective = "Clear group %d of 3 before the timer runs out." % saved_stage
			_radio("Control confirms group %d hostile. Clear the corridor." % saved_stage)
		3:
			wave = saved_stage - 1
			_defense_wave()
			objective = DATA[id].objective
			_radio("Northstar, wave %d is inbound. Hold the tower." % wave)
		4:
			var cleared = clampi(saved_stage, 1, COURSE_POINTS.size() - 1)
			stage = cleared
			markers.assign(COURSE_POINTS.slice(cleared))
			game.flight.pos = COURSE_POINTS[cleared - 1] + (COURSE_POINTS[cleared - 1] - COURSE_POINTS[cleared]).normalized() * 350.0 + Vector3.UP * 100.0
			previous = game.flight.pos
			objective = DATA[id].objective
			_radio("Gate %d clear. Follow the next course marker." % cleared)
		5:
			if saved_stage <= 2:
				wave = saved_stage + 1
				stage = saved_stage
				if saved_stage == 1:
					_spawn_boss_screen(1)
				else:
					_start_boss()
			else:
				_start_boss()
				focus.hp = focus.max_hp * 0.45
				stage = 3
				feedback_stage = 1
				game.squad.reinforcements = true
			if saved_stage == 1:
				objective = "Clear Leviathan's second escort screen."
			elif saved_stage == 2:
				objective = DATA[id].objective
			else:
				objective = "Leviathan below half strength. Keep pressure on the carrier."
				_radio("Leviathan's armor is failing. Finish the carrier.")
	return true

func _radio(line: String) -> void:
	game.sound.say_radio(line)

func _spawn(kind, pos, role="fighter"):
	var unit = game.squad.spawn(kind, 0, pos)
	unit.role = role
	if kind != "Spire":
		var goal = protected.pos if role == "hunter" else game.flight.pos
		unit.vel = pos.direction_to(goal) * 130.0
	return unit

func _clear_hostiles(clear_civilians: bool = false) -> void:
	for u in game.squad.units.duplicate():
		if u.team == 0 or (clear_civilians and u.team == 2):
			game.squad.units.erase(u)
			if is_instance_valid(u.model): u.model.queue_free()
	game.squad.target = {}
	roster.clear()

func _spawn_group(kinds: Array, anchor: Vector3, role: String = "fighter") -> void:
	var offsets = [Vector3(-900, 320, -1600), Vector3(750, 470, -2100), Vector3(-300, 640, -2700), Vector3(1250, 280, -3250), Vector3(-1400, 520, -3500)]
	for i in kinds.size():
		var pos = anchor + offsets[i % offsets.size()]
		pos.y = maxf(pos.y, game.world.height_at(pos.x, pos.z) + 220.0)
		_spawn(kinds[i], pos, role)

func _spawn_escort_group(index: int) -> void:
	_spawn_group(ESCORT_GROUPS[index], protected.pos, "hunter")

func _start_relay(index: int) -> void:
	relay_index = index
	stage = index
	relay_hits = 0
	relay_zone_announced = false
	var p: Vector2 = RELAY_POSITIONS[index]
	var y = game.world.height_at(p.x, p.y)
	focus = _spawn("Spire", Vector3(p.x, y + 4, p.y))
	focus.name = "RELAY %d" % (index + 1)
	focus.hp = RELAY_HEALTH
	focus.max_hp = RELAY_HEALTH
	relay_last_hp = focus.hp
	markers.assign([focus.pos])
	_spawn_group(RELAY_GUARDS[index], focus.pos)
	game.combat.bombs = maxi(int(game.combat.bombs), 2)

func _spawn_intercept_group(index: int) -> void:
	roster.clear()
	var start = game.squad.units.size()
	_spawn_group(INTERCEPT_GROUPS[index], INTERCEPT_ANCHORS[index])
	for i in range(start, game.squad.units.size()): roster.append(game.squad.units[i])
	markers.clear()
	for u in roster: markers.append(u.pos)

func _spawn_boss_screen(index: int) -> void:
	wave = index + 1
	_spawn_group(BOSS_SCREEN_GROUPS[index], BOSS_SCREEN_ANCHORS[index])

func _start_boss() -> void:
	wave = 3
	focus = _spawn("Leviathan", Vector3(100, 530, -1840))
	focus.name = "LEVIATHAN"
	focus.hp = focus.max_hp
	markers.assign([focus.pos])

func _defense_wave() -> void:
	wave += 1
	stage = wave
	if wave > DEFENSE_GROUPS.size(): return
	_spawn_group(DEFENSE_GROUPS[wave - 1], protected.pos, "hunter")
	if wave > 1:
		game.notify("Northstar attack wave %d / %d" % [wave, DEFENSE_GROUPS.size()])

func _arena_wave():
	wave += 1
	arena_clock = -1.0
	game.squad.reinforcements = false
	var size = mini(wave + 1, 8)
	for i in size:
		var offset = Vector3((i - (size - 1)*0.5) * 365, 80 + (i % 3)*115, -1500 - (i % 2)*375)
		var pos = game.flight.pos + Basis(Vector3.UP, -game.flight.heading) * offset
		pos.y = maxf(pos.y, game.world.height_at(pos.x, pos.z) + 230)
		var u = _spawn(["Wasp", "Vector", "Talon", "Atlas"][i % 4], pos)
		u.skill = clampi(int(game.settings.difficulty) - 1 + int((wave + i) / 3), 0, 2)
		u.cool = 2.0 + 0.6*i
	game.notify("Wave %02d inbound" % wave)

func hostile_count():
	var n = 0
	for u in game.squad.units:
		if u.team == 0 and u.hp > 0: n += 1
	return n

func tick(dt):
	if complete or game.state != "playing": return
	time += dt
	elapsed_step += dt
	score = game.combat.score
	var remaining = hostile_count()
	match id:
		0:
			if markers.is_empty(): markers.assign([protected.pos, protected.goal])
			else: markers[0] = protected.pos
			if protected.hp <= 0:
				end(false, "Lark was lost before reaching the beacon.")
			elif protected.pos.distance_to(protected.goal) <= 180.0:
				if remaining > 0:
					protected.pos = protected.goal
					protected.model.position = protected.pos
					protected.vel = Vector3.ZERO
					cargo_waiting = true
				else:
					if stage + 1 >= ESCORT_LEGS:
						if protected.hp >= protected.max_hp * 0.5:
							end(true, "Lark reached the beacon with her crew safe.")
						else:
							end(false, "Lark reached the beacon below half strength.")
					else:
						_clear_hostiles()
						stage += 1
						escort_waypoint_index = stage
						protected.goal = ESCORT_WAYPOINTS[stage]
						cargo_waiting = false
						_spawn_escort_group(stage)
						markers.assign([protected.pos, protected.goal])
						game.notify("Lark cleared leg %d. Next route is open." % stage)
						_radio("Leg %d clear. Lark is moving to the next waypoint." % stage)
			elif time > limit + 18:
				end(false, "Lark missed its pickup window.")
		1:
			var delta = focus.pos - game.flight.pos
			var radius = float(game.tuning.combat.get("drop_radius", 135))
			if Vector2(delta.x, delta.z).length() <= radius:
				objective = "Relay %d/4. Drop %d more payloads." % [relay_index + 1, maxi(0, 2 - relay_hits)]
				if not relay_zone_announced:
					relay_zone_announced = true
					_radio("Relay %d marked. Drop two payloads and clear defenders." % (relay_index + 1))
			else: objective = "Relay %d/4. Clear defenders and drop payloads." % (relay_index + 1)
			var payload_damage = relay_last_hp - focus.hp
			if payload_damage >= 7000.0: relay_hits += 1
			relay_last_hp = focus.hp
			if focus.hp <= 0.0 and relay_hits < 2:
				var relay_pos = focus.pos
				focus = _spawn("Spire", relay_pos)
				focus.name = "RELAY %d" % (relay_index + 1)
				focus.max_hp = RELAY_HEALTH
				focus.hp = RELAY_HEALTH if relay_hits == 0 else 9999.0
				relay_last_hp = focus.hp
			var relay_guards = 0
			for u in game.squad.units:
				if u.team == 0 and u.hp > 0 and u != focus: relay_guards += 1
			if focus.hp <= 0 and relay_hits >= 2 and relay_guards == 0:
				if relay_index + 1 >= RELAY_POSITIONS.size(): end(true, "All four relays are offline. Island communications are restored.")
				else:
					_clear_hostiles()
					_start_relay(relay_index + 1)
					game.notify("Relay %d offline. Payload stock checked for the next site." % relay_index)
					_radio("Relay %d is offline. New coordinates are marked." % relay_index)
			elif time >= limit: end(false, "The relay is still online. The flight window has closed.")
		2:
			if stage == 0:
				if not roster.is_empty(): markers[0] = roster[0].pos
				if time >= 3.5:
					stage = 1
					wave = 1
					_clear_hostiles(true)
					_spawn_intercept_group(0)
					game.notify("Contacts identified. Corridor closed to civilian traffic.")
					_radio("Control confirms group one hostile. Clear the corridor.")
					objective = "Clear group 1 of 3 before the timer runs out."
			else:
				markers.clear()
				for u in roster:
					if u.hp > 0: markers.append(u.pos)
				if remaining == 0:
					if wave >= INTERCEPT_GROUPS.size(): end(true, "All hostile groups are down. The corridor is open.")
					else:
						_clear_hostiles()
						wave += 1
						stage = wave
						_spawn_intercept_group(wave - 1)
						objective = "Clear group %d of 3 before the timer runs out." % wave
						game.notify("Intercept group %d identified." % wave)
						_radio("New hostile group %d. Clear the corridor." % wave)
				elif time >= limit: end(false, "The formation crossed the patrol boundary.")
		3:
			if protected.hp <= 0: end(false, "The Northstar tower fell before relief arrived.")
			elif wave == DEFENSE_GROUPS.size() and remaining == 0:
				end(true, "Northstar is secure. Relief has taken over.")
			elif time >= limit:
				end(false, "Northstar fell below the relief window.")
			elif remaining == 0 and wave < DEFENSE_GROUPS.size():
				_clear_hostiles()
				_defense_wave()
				_radio("Northstar, attack wave %d inbound. Keep the tower standing." % wave)
		4:
			var gate = markers[0]
			var nearest = previous
			if previous.distance_squared_to(game.flight.pos) > 0.0001:
				nearest = Geometry3D.get_closest_point_to_segment(gate, previous, game.flight.pos)
			if nearest.distance_to(gate) <= game.tuning.mission.course_radius and absf(nearest.y - gate.y) <= 140.0:
				stage += 1
				markers.pop_front()
				game.combat.score += 100
				if markers.is_empty(): end(true, "All eighteen gates cleared in order.")
				else:
					game.notify("Gate %d / %d cleared" % [stage, COURSE_POINTS.size()])
					if stage in [6, 12]: _radio("Course leg %d clear. Follow the next terrain line." % (stage / 6 + 1))
			elif time >= limit: end(false, "Time expired at gate %d of 18." % (stage + 1))
		5:
			if stage < 2:
				if time >= limit: end(false, "Leviathan's escorts left the airspace.")
				elif remaining == 0:
					_clear_hostiles()
					if stage == 0:
						_spawn_boss_screen(1)
						stage = 1
						objective = "Clear Leviathan's second escort screen."
						game.notify("Second escort screen inbound.")
						_radio("Second screen inbound. Break it to expose Leviathan.")
					else:
						_start_boss()
						stage = 2
						objective = DATA[id].objective
						game.notify("Leviathan exposed. Weapons free.")
						_radio("Leviathan exposed. Bring down the carrier.")
			elif focus.hp <= 0: end(true, "Leviathan is down. The sky is clear.")
			elif time >= limit: end(false, "Leviathan left the airspace.")
			elif focus.hp <= focus.max_hp * 0.5 and feedback_stage == 0:
				feedback_stage = 1
				stage = 3
				objective = "Leviathan below half strength. Keep pressure on the carrier."
				game.notify("Leviathan is breaking apart. Stay on the carrier.")
				_radio("Leviathan's armor is failing. Finish the carrier.")
		7:
			if remaining == 0:
				if arena_clock < 0:
					arena_clock = float(game.tuning.mission.arena_break)
					game.combat.score += wave * 100
					game.combat.ammo = int(game.tuning.combat.ammo)
					game.combat.missiles = int(game.tuning.combat.missiles) + game.pilot.level_of("missiles")
					game.combat.flares = int(game.tuning.combat.flares) + game.pilot.level_of("flares")
					game.flight.fuel = 1.0
					game.notify("Wave %02d cleared. Resupply complete." % wave)
				arena_clock -= dt
				if arena_clock <= 0: _arena_wave()
		8: _training()
	previous = game.flight.pos
	score = game.combat.score

func _training():
	var c = game.controls
	var ok = false
	match stage:
		0: ok = elapsed_step >= 3.0 and (game.input.status != "calibrating" or elapsed_step >= 6.0)
		1: ok = c.get("roll", 0.0) > 0.22
		2: ok = c.get("roll", 0.0) < -0.22
		3: ok = c.get("pitch", 0.0) > 0.15
		4: ok = c.get("pitch", 0.0) < -0.15
		5: ok = c.get("yaw", 0.0) > 0.18
		6: ok = c.get("yaw", 0.0) < -0.18
		7: ok = c.get("throttle", 0.0) > 0.15
		8: ok = c.get("throttle", 0.0) < -0.15
		9: ok = c.get("boost", false)
		10: ok = c.get("gear", false)
		11: ok = c.get("gun", false)
		12: ok = c.get("lock", false)
		13: ok = c.get("missile", false)
		14: ok = c.get("flare", false)
		15: ok = c.get("next", false) or c.get("prev", false)
		16: ok = bool(game.settings.get("mouse_aim", false)) and (absf(float(c.get("roll", 0.0))) > 0.18 or absf(float(c.get("pitch", 0.0))) > 0.18)
		17: ok = c.get("assist", false) or (elapsed_step >= 2 and game.input.status != "tracking")
	if not ok: return
	stage += 1
	elapsed_step = 0.0
	game.combat.score += 25
	if stage >= LESSON_COUNT:
		end(true, "All flight-school exercises completed.")
		return
	if stage == 12:
		var drone = _spawn("Wasp", game.flight.pos - game.flight.basis.z * 1400, "drone")
		drone.name = "TRAINER"
	game.sound.play_event("click")
	objective = lesson_text(stage)

func lesson_text(index: int) -> String:
	var base := [
		"Wait 3 sec: keyboard / release stick.",
		"Bank right: D / left stick right.",
		"Bank left: A / left stick left.",
		"Nose up: S / left stick up.",
		"Nose down: W / left stick down.",
		"Yaw right: E / right stick right.",
		"Yaw left: Q / right stick left.",
		"Throttle up: Shift / RT.",
		"Throttle down: Ctrl / LT.",
		"Boost: B / RB.",
		"Gear: G / LB.",
		"Guns: Space / A.",
		"Lock: R / X.",
		"Missile: F / B.",
		"Flares: C / Y.",
		"Weapon: [ ] / D-pad.",
		"Mouse aim: enable and move the cursor.",
		"Assist: wait 2 sec / release stick."
	]
	var text: String = base[clampi(index, 0, base.size() - 1)]
	if bool(game.settings.get("gestures", false)) and index != 16:
		var gesture := [
			" Gesture: steady hand.", " Gesture: tilt wrist right.", " Gesture: tilt wrist left.",
			" Gesture: lift hand.", " Gesture: lower hand.", " Gesture: move hand right.",
			" Gesture: move hand left.", " Gesture: open hand.", " Gesture: make a fist.",
			" Gesture: push hand forward.", " Gesture: thumbs-up.", " Gesture: pinch.",
			" Gesture: second-hand fist.", " Gesture: V sign.", " Gesture: open second hand.",
			" Gesture: swipe second hand.", " Gesture: move off center.",
			" Gesture: rest both hands."
		]
		text += gesture[clampi(index, 0, gesture.size() - 1)]
	return text

func end(success, why):
	if complete: return
	complete = true
	won = success
	result = why
	score = game.combat.score
	game.finish(success, why)

func annotate():
	var left = ceili(maxf(0.0, limit - time))
	var timer = "%02d:%02d" % [int(left / 60), left % 60]
	match id:
		0:
			return "LARK %d%%  •  LEG %d/%d" % [ceili(100 * protected.hp / protected.max_hp), stage + 1, ESCORT_LEGS]
		1: return "RELAY %d/4  •  PAYLOAD %d/2  •  %s" % [relay_index + 1, relay_hits, timer]
		2: return "GROUP %d/3  •  CONTACTS %d  •  %s" % [maxi(1, wave), hostile_count(), timer]
		3: return "TOWER %d%%  •  WAVE %d/4  •  %s" % [ceili(100 * protected.hp / protected.max_hp), wave, timer]
		4: return "GATES %d/18   •   %s" % [stage, timer]
		5:
			if stage < 2: return "SCREEN %d/2  •  CONTACTS %d  •  %s" % [wave, hostile_count(), timer]
			return "CARRIER %d%%   •   %s" % [ceili(100 * focus.hp / focus.max_hp), timer]
		7:
			if arena_clock > 0: return "NEXT WAVE IN %ds" % ceili(arena_clock)
			return "WAVE %02d   •   CONTACTS %d" % [wave, hostile_count()]
		8: return "EXERCISE %02d / %02d" % [mini(stage + 1, LESSON_COUNT), LESSON_COUNT]
	return "FLIGHT TIME %02d:%02d" % [int(time / 60), int(time) % 60]
````

### Skybreak/game/core/mission.gd.uid

````text
uid://d24x6f78led2f
````

### Skybreak/game/core/profile.gd

````gdscript
extends RefCounted

const SAVE_VERSION = 2
const SAVE_STORE = preload("res://core/save_store.gd")
const CAMPAIGN = preload("res://core/campaign.gd")
const HANGAR = ["Kestrel","Wasp","Vector","Talon"]
const COSTS = [0,350,750,1200]
const STATS = [[1.0,1.0,1.0],[0.97,1.25,0.94],[1.18,1.08,1.0],[1.12,1.02,1.34]]
const RANKS = ["Cadet","Pilot","Lieutenant","Captain","Major","Commander","Ace"]
var data = {"xp":0,"credits":0,"owned":["Kestrel"],"selected":"Kestrel","upgrades":{"speed":0,"armor":0,"missiles":0,"flares":0},"cleared":[],"scores":[],"campaign":{}}
var campaign = CAMPAIGN.new()
var path = "user://pilot.json"
var payout = [0,0]

func load_profile():
	var result = SAVE_STORE.read_json(path,SAVE_VERSION)
	if not result.found: return
	var v = result.data
	for key in ["xp","credits"]:
		if typeof(v.get(key)) in [TYPE_INT,TYPE_FLOAT]: data[key] = maxi(0,int(v[key]))
	if typeof(v.get("owned"))==TYPE_ARRAY:
		for kind in HANGAR:
			if kind in v.owned and kind not in data.owned: data.owned.append(kind)
	if v.get("selected") in data.owned: data.selected = v.selected
	if typeof(v.get("upgrades"))==TYPE_DICTIONARY:
		for k in data.upgrades:
			if typeof(v.upgrades.get(k)) in [TYPE_INT,TYPE_FLOAT]: data.upgrades[k]=clampi(int(v.upgrades[k]),0,4)
	for key in ["cleared","scores"]:
		if typeof(v.get(key))==TYPE_ARRAY:
			for x in v[key]:
				if typeof(x) in [TYPE_INT,TYPE_FLOAT]: data[key].append(int(x))
	if typeof(v.get("campaign")) == TYPE_DICTIONARY:
		campaign.load_state(v.get("campaign"))
		data.campaign = campaign.to_dict()

func save():
	data.campaign = campaign.to_dict()
	return SAVE_STORE.write_json(path,data,SAVE_VERSION)

func rank_name(): return RANKS[mini(6,int(data.xp/500))]
func level_of(key): return int(data.upgrades.get(key,0))
func price(key): return 125*(1+level_of(key))
func fit(f):
	var stats = STATS[HANGAR.find(data.selected)]
	f.power = stats[0]+0.09*level_of("speed")
	f.agility = stats[1]
	f.armor = stats[2]+0.15*level_of("armor")

func buy(key):
	if key in HANGAR:
		if key not in data.owned:
			var cost = COSTS[HANGAR.find(key)]
			if data.credits<cost: return false
			data.credits -= cost
			data.owned.append(key)
		data.selected = key
	elif key in data.upgrades:
		if level_of(key)>=4 or data.credits<price(key): return false
		data.credits -= price(key)
		data.upgrades[key] += 1
	else: return false
	return save()

func reward(won,id,score):
	payout = [0,0]
	if id==6: return
	if id==7:
		data.scores.append(int(score))
		data.scores.sort()
		data.scores.reverse()
		data.scores = data.scores.slice(0,5)
	# Arena rankings and rewards use points earned in completed play.
	if id==7: won=false
	var first = won and id not in data.cleared
	if first: data.cleared.append(id)
	payout = [int(score*0.42)+(250 if won else 0), int(score*0.24)+(250 if first else (95 if won else 0))]
	data.xp += payout[0]
	data.credits += payout[1]
	if not save(): push_warning("Could not save pilot profile")
````

### Skybreak/game/core/profile.gd.uid

````text
uid://dxo3q2dpsy5cx
````

### Skybreak/game/tests/mission_test.gd

````gdscript
extends SceneTree
# Run in isolation. Use actual mission, flight and squad code with a deterministic
# flat world, silent effects and controlled hits. No pilot file is touched.
var tuning
var settings = {"difficulty":1, "master":1.0, "sfx":1.0, "subtitles":true}
var flight = preload("res://core/flight.gd").new()
var squad = preload("res://core/squad.gd").new()
var mission = preload("res://core/mission.gd").new()
var pilot = preload("res://core/profile.gd").new()
var combat = self
var world = self
var fleet = self
var sound = self
var state = "playing"
var input = {"status":"offline"}
var controls = {}
var slice = 0
var ammo = 0
var bombs = 8
var missiles = 0
var flares = 0
var score = 0
var finishes = 0
var failures = 0
var checks = 0
var radio_lines = []

func _initialize(): call_deferred("run")
func level_of(_key): return 0
func make(_kind,_team): return Node3D.new()
func height_at(_x,_z): return 18.0
func animate(_model,_dt,_c,_gear,_power): return
func play_event(_key): return
func say_radio(line):
	radio_lines.append(line)
	check(line.length() <= 88 and not line.strip_edges().is_empty(), "radio line is concise")
func enemy_attack(_unit,_victim): return
func notify(_text): return
func finish(win, reason):
	state = "result"
	finishes += 1
	mission.won = win
	mission.result = reason

func check(condition, label):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func begin(id):
	state = "playing"
	controls.clear()
	score = 0
	finishes = 0
	radio_lines.clear()
	squad.reset()
	flight.reset()
	mission.begin(id)
	check(mission.id == id and mission.stage == 0, "mode reset %d" % id)
	check(mission.annotate().length() <= 36 and mission.objective.length() <= 70, "display lengths %d" % id)
	check(radio_lines.size() == (1 if id < 6 else 0), "radio opener %d" % id)
	for m in mission.markers: check(typeof(m) == TYPE_VECTOR3, "marker type")

func completed(expected):
	mission.tick(1.0)
	check(state == "result" and mission.won == expected, "mission %d expected %s" % [mission.id, expected])
	check(finishes == 1, "single debrief")

func clear_contacts():
	for u in squad.units:
		if u.team == 0: u.hp = 0

func clear_relay_guards():
	for u in squad.units:
		if u.team == 0 and u != mission.focus: u.hp = 0

func test_checkpoint_restore() -> void:
	begin(0)
	check(mission.restore_checkpoint(1), "escort checkpoint restores")
	check(mission.stage == 1 and mission.protected.pos == mission.ESCORT_WAYPOINTS[0] and mission.protected.goal == mission.ESCORT_WAYPOINTS[1], "escort resumes at next deterministic leg")
	check(mission.hostile_count() == mission.ESCORT_GROUPS[1].size(), "escort checkpoint rebuilds current hunter group")
	begin(1)
	check(mission.restore_checkpoint(1), "relay checkpoint restores")
	check(mission.stage == 1 and mission.relay_index == 1 and Vector2(mission.focus.pos.x - flight.pos.x, mission.focus.pos.z - flight.pos.z).length() <= tuning.combat.drop_radius, "relay checkpoint rebuilds next site in its drop zone")
	check(mission.focus.hp == mission.RELAY_HEALTH and mission.hostile_count() == mission.RELAY_GUARDS[1].size() + 1, "relay checkpoint rebuilds full site and defenders")
	begin(2)
	check(mission.restore_checkpoint(1), "intercept checkpoint restores")
	check(mission.stage == 1 and mission.wave == 1 and mission.hostile_count() == mission.INTERCEPT_GROUPS[0].size(), "intercept checkpoint rebuilds first active group")
	begin(3)
	check(mission.restore_checkpoint(2), "defense second-wave checkpoint restores")
	check(mission.wave == 2 and mission.stage == 2 and mission.hostile_count() == mission.DEFENSE_GROUPS[1].size(), "defense checkpoint has only second wave")
	begin(4)
	check(mission.restore_checkpoint(2), "course checkpoint restores")
	check(mission.stage == 2 and mission.markers.size() == mission.COURSE_POINTS.size() - 2, "course checkpoint removes cleared gates")
	check(flight.pos.distance_to(mission.markers[0]) > tuning.mission.course_radius, "course checkpoint starts before next gate")
	begin(5)
	check(mission.restore_checkpoint(1), "second escort screen checkpoint restores")
	check(mission.stage == 1 and mission.wave == 2 and mission.hostile_count() == mission.BOSS_SCREEN_GROUPS[1].size(), "boss checkpoint rebuilds second screen")
	begin(5)
	check(mission.restore_checkpoint(2), "exposed carrier checkpoint restores")
	check(mission.stage == 2 and mission.wave == 3 and mission.focus.hp == mission.focus.max_hp, "carrier checkpoint rebuilds exposed full-health phase")
	begin(5)
	check(mission.restore_checkpoint(3), "damaged carrier checkpoint restores")
	check(mission.stage == 3 and mission.feedback_stage == 1 and is_equal_approx(mission.focus.hp / mission.focus.max_hp, 0.45), "carrier checkpoint rebuilds below-half phase")
	begin(6)
	check(not mission.restore_checkpoint(1), "non-campaign mode rejects checkpoint restore")

func run():
	tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
	flight.cfg = tuning.flight
	var radio_sound = preload("res://core/sound.gd").new()
	radio_sound.game = self
	radio_sound.say_radio("Flight control test.")
	check(radio_sound.subtitle_line == "Flight control test." and radio_sound.subtitle_timer > 0, "radio cue appears as a subtitle")
	settings.subtitles = false
	radio_sound.say_radio("Hidden subtitle test.")
	check(radio_sound.subtitle_line.is_empty(), "radio cue respects subtitle setting")
	settings.subtitles = true
	radio_sound.free()
	root.add_child(squad)
	squad.setup(self)
	mission.setup(self)
	test_checkpoint_restore()
	begin(0)
	mission.protected.hp = 0
	completed(false)
	begin(0)
	mission.stage = 2
	mission.protected.goal = mission.ESCORT_WAYPOINTS[2]
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.protected.hp = mission.protected.max_hp * 0.49
	completed(false)
	begin(0)
	mission.stage = 2
	mission.protected.goal = mission.ESCORT_WAYPOINTS[2]
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.protected.hp = mission.protected.max_hp * 0.5
	completed(true)
	begin(0)
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 1 and mission.hostile_count() == mission.ESCORT_GROUPS[1].size() and radio_lines.size() == 2, "escort advances after first waypoint group clears")
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 2 and mission.hostile_count() == mission.ESCORT_GROUPS[2].size(), "escort advances through second route leg")
	mission.protected.pos = mission.protected.goal
	clear_contacts()
	completed(true)
	begin(1)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(1)
	flight.pos = mission.focus.pos + Vector3.UP * 200
	mission.tick(0.1)
	check("Drop 2 more" in mission.objective and mission.stage == 0 and radio_lines.size() == 2, "zone prompt and radio callout")
	mission.tick(0.1)
	flight.pos = mission.focus.pos + Vector3.RIGHT * 1000
	mission.tick(0.1)
	flight.pos = mission.focus.pos + Vector3.UP * 200
	mission.tick(0.1)
	check(radio_lines.size() == 2, "drop-zone callout is one-shot")
	mission.focus.hp -= 9999.0
	mission.tick(0.1)
	check(mission.relay_hits == 1 and mission.focus.hp > 0, "relay records first accurate payload hit")
	mission.focus.hp -= 9999.0
	clear_relay_guards()
	mission.tick(0.1)
	check(mission.relay_index == 1 and mission.stage == 1 and mission.hostile_count() > 0 and bombs >= 2, "relay transition requires payload pair and clears defenders")
	begin(2)
	check(mission.hostile_count() == 0 and mission.roster.size() == 3, "unidentified group")
	mission.tick(4)
	check(mission.hostile_count() == mission.INTERCEPT_GROUPS[0].size() and radio_lines.size() == 2, "identification and radio callout")
	mission.tick(0.1)
	check(radio_lines.size() == 2, "identification callout is one-shot")
	clear_contacts()
	mission.tick(0.1)
	check(mission.wave == 2 and mission.hostile_count() == mission.INTERCEPT_GROUPS[1].size(), "intercept opens second group after first clears")
	clear_contacts()
	mission.tick(0.1)
	check(mission.wave == 3 and mission.hostile_count() == mission.INTERCEPT_GROUPS[2].size(), "intercept opens final group after second clears")
	clear_contacts()
	completed(true)
	begin(2)
	mission.tick(4)
	mission.tick(mission.limit)
	completed(false)
	begin(3)
	mission.protected.hp = 0
	completed(false)
	begin(3)
	mission.protected.hp = mission.protected.max_hp * 0.49
	mission.time = mission.limit
	completed(false)
	begin(3)
	clear_contacts()
	mission.tick(0.2)
	check(mission.wave == 2 and mission.stage == 2 and mission.hostile_count() == mission.DEFENSE_GROUPS[1].size() and radio_lines.size() == 2, "defense transitions only after first wave clears")
	mission.tick(0.1)
	check(radio_lines.size() == 2, "reinforcement callout is one-shot")
	for next_wave in range(2, mission.DEFENSE_GROUPS.size()):
		clear_contacts()
		mission.tick(0.1)
		check(mission.wave == next_wave + 1 and mission.hostile_count() == mission.DEFENSE_GROUPS[next_wave].size(), "defense phase %d spawns after previous wave clears" % (next_wave + 1))
	clear_contacts()
	completed(true)
	begin(4)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(4)
	for i in mission.COURSE_POINTS.size():
		flight.pos = mission.markers[0]
		mission.tick(0.016)
		check(mission.stage == i + 1, "gate %d" % i)
		if i == 5: check(radio_lines.size() == 2, "course leg radio callout")
	completed(true)
	begin(5)
	mission.tick(mission.limit + 1)
	completed(false)
	begin(5)
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 1 and mission.hostile_count() == mission.BOSS_SCREEN_GROUPS[1].size(), "boss exposes second escort screen after first clears")
	clear_contacts()
	mission.tick(0.1)
	check(mission.stage == 2 and mission.focus.kind == "Leviathan", "boss exposed after second escort screen")
	mission.focus.hp = 0
	completed(true)
	begin(5)
	clear_contacts()
	mission.tick(0.1)
	clear_contacts()
	mission.tick(0.1)
	mission.focus.hp = mission.focus.max_hp * 0.4
	mission.tick(0.1)
	check("below half strength" in mission.objective and mission.stage == 3 and radio_lines.size() == 4, "carrier damage feedback and radio callout")
	mission.tick(0.1)
	check(mission.feedback_stage == 1 and radio_lines.size() == 4, "carrier damage feedback is one-shot")
	mission.focus.hp = 0
	completed(true)
	begin(6)
	mission.tick(2000)
	check(state == "playing" and squad.units.is_empty(), "free flight stays clear")
	begin(7)
	check(mission.wave == 1 and mission.hostile_count() == 2, "first wave")
	clear_contacts()
	mission.tick(0.1)
	check(ammo > 0 and score > 0, "resupply")
	var saved_score = score
	mission.tick(tuning.mission.arena_break)
	check(mission.wave == 2 and mission.hostile_count() == 3 and score == saved_score, "second wave")
	settings.gestures = false
	begin(8)
	check("Mouse aim" in mission.info().brief, "mouse flight guidance")
	check("GESTURE" not in mission.objective.to_upper() and "KEYBOARD" in mission.objective.to_upper(), "keyboard-first training copy")
	var hidden_gestures = true
	for lesson_index in mission.LESSON_COUNT:
		var lesson_text: String = mission.lesson_text(lesson_index)
		hidden_gestures = hidden_gestures and "GESTURE" not in lesson_text.to_upper() and lesson_text.length() <= 70
	check(hidden_gestures, "all disabled-gesture lessons remain concise")
	settings.gestures = true
	begin(8)
	check("GESTURE" in mission.objective.to_upper(), "gesture training copy when enabled")
	var enabled_gestures = true
	for lesson_index in mission.LESSON_COUNT:
		var lesson_text: String = mission.lesson_text(lesson_index)
		var gesture_optional = lesson_index == 16 # Mouse aim is a cursor lesson, so it has no hand gesture hint.
		enabled_gestures = enabled_gestures and (gesture_optional or "GESTURE" in lesson_text.to_upper()) and lesson_text.length() <= 70
	check(enabled_gestures, "all enabled-gesture lessons remain concise")
	settings.gestures = false
	mission.tick(3.1)
	check(mission.stage == 1, "keyboard start")
	for cmd in [{"roll":1}, {"roll":-1}, {"pitch":1}, {"pitch":-1}, {"yaw":1}, {"yaw":-1},
			{"throttle":1}, {"throttle":-1}, {"boost":true}, {"gear":true}, {"gun":true}, {"lock":true},
			{"missile":true}, {"flare":true}, {"next":true}]:
		var before = mission.stage
		controls = cmd
		mission.tick(0.016)
		check(mission.stage == before + 1 and mission.objective.length() <= 70, "lesson %s" % str(cmd))
	check(mission.stage == 16 and "Mouse aim" in mission.objective, "mouse-aim lesson is explicit")
	controls = {"roll":0.7}
	mission.tick(0.016)
	check(mission.stage == 16, "mouse-aim lesson requires its setting")
	settings.mouse_aim = true
	mission.tick(0.016)
	check(mission.stage == 17 and "Assist" in mission.objective, "mouse-aim lesson accepts cursor steering")
	controls.clear()
	mission.tick(2.1)
	completed(true)
	print("Mission checks ", checks, ", failures = ", failures)
	squad.queue_free()
	await process_frame
	quit(failures)
````

### Skybreak/game/tests/mission_test.gd.uid

````text
uid://dc0hgm02uhwln
````

### Skybreak/game/tests/profile_test.gd

````gdscript
extends SceneTree
var failures=0
func check(ok,label):
	if not ok: failures+=1; printerr("FAIL ",label)
func _initialize():
	var p=preload("res://core/profile.gd").new()
	p.path="user://profile_test.json"
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path+suffix))
	p.data.credits=5000
	check(p.buy("Vector"),"buy aircraft")
	check(p.data.selected=="Vector" and p.data.credits==4250,"aircraft purchase")
	check(p.buy("speed") and p.level_of("speed")==1,"speed upgrade")
	check(p.data.credits==4125,"upgrade charge")
	check(p.save(),"versioned checkpoint")
	var q=preload("res://core/profile.gd").new()
	q.path=p.path
	q.load_profile()
	check(q.data.selected=="Vector" and q.data.upgrades.speed==1,"reload")
	var persisted=JSON.parse_string(FileAccess.get_file_as_string(p.path))
	check(persisted.get("_schema_version")==2,"versioned profile")
	check(FileAccess.file_exists(p.path+".bak"),"profile backup")
	var primary=FileAccess.open(p.path,FileAccess.WRITE)
	primary.store_string("{ damaged profile")
	primary.close()
	var recovered=preload("res://core/profile.gd").new()
	recovered.path=p.path
	recovered.load_profile()
	check(recovered.data.selected=="Vector" and recovered.data.upgrades.speed==1,"backup recovery")
	var xp=q.data.xp
	q.reward(true,0,400)
	check(q.data.xp>xp and 0 in q.data.cleared,"mission award")
	var after=q.data.credits
	q.reward(true,0,100)
	check(q.data.credits>=after,"replay award")
	check(q.rank_name()=="Pilot","rank")
	var old_xp=q.data.xp
	q.reward(true,6,9999)
	check(q.data.xp==old_xp and q.payout==[0,0],"free flight")
	q.reward(true,7,0)
	check(q.data.xp==old_xp and 7 not in q.data.cleared,"no award for leaving an empty arena")
	for score in [12,99,98,101,0,40]: q.reward(false,7,score)
	var r=preload("res://core/profile.gd").new()
	r.path=p.path
	r.load_profile()
	check(r.data.scores==[101,99,98,40,12],"top five arena scores on disk")
	print("Pilot profile checks complete, failures = ",failures)
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path+suffix))
	quit(failures)
````

### Skybreak/game/tests/profile_test.gd.uid

````text
uid://bg1kp45idguc
````

## WP10 • Sound

### Skybreak/game/audio/alarm.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://oab8u2belqks"
path="res://.godot/imported/alarm.wav-3f254b63298b850f534bd07a861b1f0c.sample"

[deps]

source_file="res://audio/alarm.wav"
dest_files=["res://.godot/imported/alarm.wav-3f254b63298b850f534bd07a861b1f0c.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/burst.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://8vca2f78bxsh"
path="res://.godot/imported/burst.wav-699beac7b66dece32e037248a6ea094f.sample"

[deps]

source_file="res://audio/burst.wav"
dest_files=["res://.godot/imported/burst.wav-699beac7b66dece32e037248a6ea094f.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/click.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://vjmv7bmh2bq1"
path="res://.godot/imported/click.wav-fd13f10d6f727710e39f04648321cf68.sample"

[deps]

source_file="res://audio/click.wav"
dest_files=["res://.godot/imported/click.wav-fd13f10d6f727710e39f04648321cf68.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/cockpit.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://c2u647ga6py72"
path="res://.godot/imported/cockpit.wav-bb9f0aa19def7ab7a6d159a5bd724660.sample"

[deps]

source_file="res://audio/cockpit.wav"
dest_files=["res://.godot/imported/cockpit.wav-bb9f0aa19def7ab7a6d159a5bd724660.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/engine.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://dtduv21dpf26u"
path="res://.godot/imported/engine.wav-8f92beec3cab60b2b0a914d99468561f.sample"

[deps]

source_file="res://audio/engine.wav"
dest_files=["res://.godot/imported/engine.wav-8f92beec3cab60b2b0a914d99468561f.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/exhaust.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://ckawupiad38bj"
path="res://.godot/imported/exhaust.wav-5fc1e91e36cc4813d8e3a5c36d7a5f30.sample"

[deps]

source_file="res://audio/exhaust.wav"
dest_files=["res://.godot/imported/exhaust.wav-5fc1e91e36cc4813d8e3a5c36d7a5f30.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/fail.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://cvo2y46hpubu7"
path="res://.godot/imported/fail.wav-2edd74fec4b482b2507b9b99ee101cf9.sample"

[deps]

source_file="res://audio/fail.wav"
dest_files=["res://.godot/imported/fail.wav-2edd74fec4b482b2507b9b99ee101cf9.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/flare.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://sqi3u1xgrt1c"
path="res://.godot/imported/flare.wav-9b1fa7347789a7b469ccd6b4c9b1d479.sample"

[deps]

source_file="res://audio/flare.wav"
dest_files=["res://.godot/imported/flare.wav-9b1fa7347789a7b469ccd6b4c9b1d479.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/gun.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://d3rl3ag37aple"
path="res://.godot/imported/gun.wav-72a629d6c7766e463709687ca9a75d1b.sample"

[deps]

source_file="res://audio/gun.wav"
dest_files=["res://.godot/imported/gun.wav-72a629d6c7766e463709687ca9a75d1b.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/horizon.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://dwxya275ggdwr"
path="res://.godot/imported/horizon.wav-82b8a34fd5ce3f8c308cd8e5a5a019e6.sample"

[deps]

source_file="res://audio/horizon.wav"
dest_files=["res://.godot/imported/horizon.wav-82b8a34fd5ce3f8c308cd8e5a5a019e6.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/launch.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://brl1vri0wai6"
path="res://.godot/imported/launch.wav-9e0985e5508b610e786ecb589462edea.sample"

[deps]

source_file="res://audio/launch.wav"
dest_files=["res://.godot/imported/launch.wav-9e0985e5508b610e786ecb589462edea.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/lock.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://c4lqp6h6exbul"
path="res://.godot/imported/lock.wav-54f227a1e1d5b0f71a349ab40f7bac7e.sample"

[deps]

source_file="res://audio/lock.wav"
dest_files=["res://.godot/imported/lock.wav-54f227a1e1d5b0f71a349ab40f7bac7e.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/pursuit.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://d04v2s0d8ac5w"
path="res://.godot/imported/pursuit.wav-73f1c2c51c4384def7f9f345eb6e0909.sample"

[deps]

source_file="res://audio/pursuit.wav"
dest_files=["res://.godot/imported/pursuit.wav-73f1c2c51c4384def7f9f345eb6e0909.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/radio.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://dfp2pq2tygubi"
path="res://.godot/imported/radio.wav-67ad8dec010586fde63db2ce54313d9f.sample"

[deps]

source_file="res://audio/radio.wav"
dest_files=["res://.godot/imported/radio.wav-67ad8dec010586fde63db2ce54313d9f.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/test_audio.gd

````gdscript
extends SceneTree
## Run via godot --headless --path game --script res://audio/test_audio.gd.

func _initialize():
	call_deferred("run")
	# A failed GDScript assertion stops its coroutine. Also fail the process for CI.
	create_timer(18.0).timeout.connect(func(): quit(1))

func wait_for_samples(capture):
	# Under load, the audio thread can start more than one simulated frame late.
	var deadline = Time.get_ticks_msec() + 4000
	while capture.get_frames_available() < 6144 and Time.get_ticks_msec() < deadline:
		await process_frame

func run():
	var sound = preload("res://core/sound.gd").new()
	root.add_child(sound)
	var g = {"settings":{"master":0.75, "music":0.42, "sfx":0.85}, "state":"menu",
		"flight":{"throttle":0.36, "engine":1, "speed":170, "boost":false, "stall":false, "pos":Vector3.ZERO},
		"mission":{"id":0}, "combat":{"incoming":false,"locked":false}, "camera_mode":0,
		"squad":{"units":[{"team":0, "pos":Vector3(1700, 0, 0)}]}}
	sound.setup(g)
	sound.tick(0.01)
	assert(sound.players.size() == 16)
	for key in sound.BEDS:
		assert(sound.players[key].playing)
		assert(sound.players[key].stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
	assert(sound.players.horizon.stream.get_length() == sound.players.pursuit.stream.get_length())
	assert(sound.players.engine.volume_db <= -79.9)
	g.state = "playing"
	g.camera_mode = 1
	for frame in 120: sound.tick(1.0 / 60.0)
	var cruise = sound.players.engine.pitch_scale
	assert(sound.players.cockpit.volume_db > -60)
	assert(sound.players.pursuit.volume_db > -60)
	g.flight.throttle = 1.0
	g.flight.boost = true
	g.combat.incoming = true
	g.combat.locked = true
	for frame in 60: sound.tick(1.0 / 60.0)
	assert(sound.players.engine.pitch_scale > cruise)
	assert(sound.intensity > 0.9)
	assert(sound.players.exhaust.volume_db > -60)
	assert(sound.players.alarm.playing)
	assert(sound.players.lock.playing)
	for key in sound.GAIN:
		sound.play_event(key)
		assert(sound.players[key].playing)
	var capture = AudioEffectCapture.new()
	capture.buffer_length = 0.45
	var master_bus = AudioServer.get_bus_index("Master")
	assert(master_bus >= 0)
	AudioServer.add_bus_effect(master_bus, capture)
	await wait_for_samples(capture)
	var rendered_frames = capture.get_frames_available()
	var rendered = capture.get_buffer(rendered_frames)
	var rendered_peak = 0.0
	for frame in rendered:
		rendered_peak = maxf(rendered_peak, maxf(absf(frame.x), absf(frame.y)))
	assert(rendered_frames > 0, "Godot audio mixer should render output frames")
	assert(rendered_peak > 0.001, "Synthesized tracks should reach the audio mixer")
	print("Captured audio output peak = ", snappedf(rendered_peak, 0.001), ", frames = ", rendered_frames)
	g.settings.master = 0
	sound.set_volume()
	for player in sound.players.values(): assert(player.volume_db <= -79.9)
	# Let the mixer finish its gain ramp, then sample the muted output separately.
	capture.clear_buffer()
	await wait_for_samples(capture)
	capture.clear_buffer()
	await wait_for_samples(capture)
	var silent_frames = capture.get_frames_available()
	assert(silent_frames > 0)
	for frame in capture.get_buffer(silent_frames):
		assert(absf(frame.x) < 0.003 and absf(frame.y) < 0.003)
	AudioServer.remove_bus_effect(master_bus, AudioServer.get_bus_effect_count(master_bus) - 1)
	g.settings.master = 1
	g.state = "pause"
	sound.tick(0.01)
	assert(sound.players.engine.volume_db <= -79.9)
	assert(sound.players.horizon.volume_db > -60)
	g.state = "menu"
	sound.reset_music()
	assert(sound.intensity == 0.0 and sound.players.pursuit.volume_db <= -79.9)
	print("Audio OK. 16 resources, 6 loops, synchronized lengths, cues, dynamic mix, pause and mute.")
	sound.queue_free()
	await create_timer(0.2).timeout
	quit()

````

### Skybreak/game/audio/test_audio.gd.uid

````text
uid://cxjm1fj8xe1dn
````

### Skybreak/game/audio/win.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://chmrwtdh62bv2"
path="res://.godot/imported/win.wav-a85682759b6fa412fcd878d8f1a6ea9d.sample"

[deps]

source_file="res://audio/win.wav"
dest_files=["res://.godot/imported/win.wav-a85682759b6fa412fcd878d8f1a6ea9d.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/audio/wind.wav.import

````ini
[remap]

importer="wav"
type="AudioStreamWAV"
uid="uid://dhia4388q2mr7"
path="res://.godot/imported/wind.wav-ab73a76a2a5c29a7edc9864f3cea3e56.sample"

[deps]

source_file="res://audio/wind.wav"
dest_files=["res://.godot/imported/wind.wav-ab73a76a2a5c29a7edc9864f3cea3e56.sample"]

[params]

force/8_bit=false
force/mono=false
force/max_rate=false
force/max_rate_hz=44100
edit/trim=false
edit/normalize=false
edit/loop_mode=0
edit/loop_begin=0
edit/loop_end=-1
compress/mode=2
````

### Skybreak/game/core/sound.gd

````gdscript
extends Node
## Original score, continuous aircraft beds and a fixed set of reusable cue players.

const BEDS = ["horizon", "pursuit", "engine", "wind", "cockpit", "exhaust"]
const GAIN = {"gun":0.32, "launch":0.42, "burst":0.54, "flare":0.33, "lock":0.105,
	"alarm":0.19, "radio":0.27, "click":0.15, "win":0.36, "fail":0.35}
const INTERVAL = {"gun":0.04, "burst":0.08, "alarm":0.75, "lock":0.4, "radio":4.0}
const BRIEF = [
	"Skybreak, escort is on station. Keep the convoy in sight.",
	"Skybreak, we have a visual on the island installation.",
	"Flight lead, inbound contacts just crossed the coast.",
	"Tower to Skybreak. The runway is still open.",
	"Course control here. Follow the gate markers through the valley.",
	"Flight lead, Leviathan is on our scopes.",
	"Tower to Skybreak. Clear skies. The airspace is yours.",
	"Arena control. First wave is inbound.",
	"Welcome to flight school. Follow the prompts on your display."
]
const CHATTER = [
	"Two here. I have the coastline in sight.",
	"Control to Skybreak. Telemetry looks good.",
	"Skybreak, this is tower. We have you on radar.",
	"Control, radio check. Reading you loud and clear."
]

var game
var players = {}
var cooldown = {}
var intensity = 0.0
var voice = ""
var speech_timer = 0.0
var chatter_timer = 0.0
var chatter_index = 0
var subtitle_line = ""
var subtitle_timer = 0.0
var started = false
var state_before = ""
var was_locked = false
var transient = 0.0
var pitch = 0.85
var voice_enabled = false

func setup(owner_game):
	game = owner_game
	voice_enabled = DisplayServer.get_name() != "headless" and ProjectSettings.get_setting("audio/general/text_to_speech", false)
	if voice_enabled:
		var voices = DisplayServer.tts_get_voices_for_language("en")
		if not voices.is_empty(): voice = voices[0]
	for key in BEDS + GAIN.keys():
		var path = "res://audio/%s.wav" % key
		if not ResourceLoader.exists(path):
			push_warning("Missing audio asset " + path)
			continue
		var track = load(path) as AudioStreamWAV
		if track == null: continue
		var player = AudioStreamPlayer.new()
		player.name = key
		player.volume_db = -80.0
		player.max_polyphony = 5 if key in ["gun", "burst"] else 2
		player.stream = track
		add_child(player)
		players[key] = player
		if key in BEDS:
			track.loop_mode = AudioStreamWAV.LOOP_FORWARD
			track.loop_begin = 0
			track.loop_end = roundi(track.get_length() * track.mix_rate)
		else:
			cooldown[key] = 0.0
	# Start both stems in the same frame and ride their gains without seeking.
	for key in BEDS:
		if players.has(key): players[key].play()

func level(key, amplitude):
	if players.has(key):
		players[key].volume_db = linear_to_db(maxf(0.0001, amplitude))

func fx_gain():
	return clampf(game.settings.master, 0, 1) * clampf(game.settings.sfx, 0, 1)

func set_volume():
	# Refresh live gain without advancing an audio timer during a settings edit.
	tick(0.0)
	# A short cue may already have finished. Keep idle channels consistent too.
	for key in GAIN: level(key, fx_gain() * GAIN[key])

func reset_music():
	# Both score stems keep their shared clock across scene transitions.
	intensity = 0.0
	transient = 0.0
	chatter_timer = 1.0
	started = false
	was_locked = false
	subtitle_line = ""
	subtitle_timer = 0.0
	for key in cooldown: cooldown[key] = 0.0
	set_volume()

func play_event(key):
	if not GAIN.has(key) or cooldown.get(key, 0) > 0: return
	cooldown[key] = INTERVAL.get(key, 0.0)
	if key in ["gun", "launch", "burst"]: transient = 3.4
	if key == "radio" and game.state == "playing":
		var line = CHATTER[chatter_index % CHATTER.size()]
		if not started:
			line = BRIEF[clampi(game.mission.id, 0, BRIEF.size() - 1)]
			started = true
		else:
			chatter_index += 1
		say_radio(line)
		return
	if fx_gain() < 0.001 or not players.has(key): return
	level(key, fx_gain() * GAIN[key])
	if key in ["gun", "burst", "flare"]: players[key].pitch_scale = randf_range(0.92, 1.06)
	players[key].play()

func say_radio(line: String) -> void:
	if line.strip_edges().is_empty(): return
	started = true
	cooldown.radio = maxf(cooldown.get("radio", 0.0), INTERVAL.radio)
	chatter_timer = 29.0 + 4.0 * (chatter_index % 3)
	if bool(game.settings.get("subtitles", true)) and game.state == "playing":
		subtitle_line = line
		subtitle_timer = 5.8
	else:
		subtitle_line = ""
		subtitle_timer = 0.0
	if fx_gain() > 0.01 and voice != "" and not DisplayServer.tts_is_speaking():
		speech_timer = 3.5
		DisplayServer.tts_speak(line, voice, roundi(56 * fx_gain()), 0.93, 1.13)
	if fx_gain() > 0.001 and players.has("radio"):
		level("radio", fx_gain() * GAIN["radio"])
		players.radio.play()

func tick(dt):
	var active = game.state == "playing"
	if not active or not bool(game.settings.get("subtitles", true)):
		subtitle_line = ""
		subtitle_timer = 0.0
	else:
		subtitle_timer = maxf(0.0, subtitle_timer - dt)
		if subtitle_timer <= 0.0: subtitle_line = ""
	var f = game.flight
	var fx = fx_gain()
	var music = clampf(game.settings.master, 0, 1) * clampf(game.settings.music, 0, 1)
	if game.state in ["result", "menu"] and state_before != game.state:
		started = false
		chatter_timer = 1.0
		cooldown.radio = 0.0
		transient = 0.0
		was_locked = false
	if not active or fx < 0.001:
		if voice != "" and speech_timer > 0: DisplayServer.tts_stop()
		speech_timer = 0.0
	state_before = game.state
	for key in cooldown:
		cooldown[key] = maxf(0.0, cooldown[key] - dt)
		if players.has(key) and players[key].playing: level(key, fx * GAIN[key])
	var pressure = 0.0
	var power = 0.0
	var air = 0.0
	var cabin = false
	var boost = false
	var in_flight = 0.0
	if active:
		in_flight = 1.0
		power = clampf(f.throttle * f.engine, 0, 1)
		air = clampf(f.speed / 300.0, 0, 1.4)
		cabin = game.camera_mode == 1
		boost = f.boost
		chatter_timer -= dt
		if chatter_timer <= 0: play_event("radio")
		if game.combat.locked and not was_locked: play_event("lock")
		was_locked = game.combat.locked
		if game.combat.incoming or f.stall: play_event("alarm")
		if transient > 0 or game.combat.incoming:
			pressure = 1.0
		else:
			for unit in game.squad.units:
				if unit.team == 0:
					pressure = maxf(pressure, clampf((3200 - f.pos.distance_to(unit.pos)) / 2100, 0, 1))
	transient = maxf(0, transient - dt)
	speech_timer = maxf(0, speech_timer - dt)
	intensity = move_toward(intensity, pressure, dt * (0.92 if pressure > intensity else 0.32))
	pitch = lerpf(pitch, 0.68 + power * 0.66 + float(boost) * 0.11, 1.0 - exp(-3.8 * dt))
	if players.has("engine"): players.engine.pitch_scale = pitch
	if players.has("wind"): players.wind.pitch_scale = 0.73 + air * 0.40
	if game.state == "pause": music *= 0.45
	if speech_timer > 0: music *= 0.60
	level("horizon", music * (0.28 - 0.07 * intensity))
	level("pursuit", music * 0.39 * intensity if active else 0.0)
	var outside = in_flight * fx * (0.44 if cabin else 1.0)
	level("engine", outside * (0.095 + 0.24 * power))
	level("wind", outside * 0.21 * pow(air, 1.55))
	level("cockpit", fx * (0.12 + 0.07 * power) if cabin else 0.0)
	level("exhaust", outside * (0.31 if boost else maxf(0.0, power - 0.91) * 1.75))

func _exit_tree():
	if voice != "" and speech_timer > 0: DisplayServer.tts_stop()
	for player in players.values():
		player.stop()
		player.stream = null
	players.clear()
````

### Skybreak/game/core/sound.gd.uid

````text
uid://bhu3jos3cj8f7
````

### Skybreak/tools/audio.py

````python
"""Render original Skybreak PCM sound effects and two phase-matched music stems.

All oscillators, envelopes, notes and filters in this file are original. No sample
packs, downloads, recordings, network services or external synthesizers are used.
"""
from pathlib import Path
import wave

import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "game" / "audio"
RATE = 24000
TAU = 2 * np.pi
RNG = np.random.default_rng(2044)


def timeline(seconds):
    return np.arange(round(RATE * seconds)) / RATE


def tone(t, hz, phase=0):
    return np.sin(TAU * hz * t + phase)


def glide(t, start, end, decay):
    return np.sin(TAU * (t * end + (start - end) * decay * (1 - np.exp(-t / decay))))


def noise(t, low, high):
    # Filter a periodic block of white noise in the frequency domain. The two
    # endpoints remain continuous when Godot repeats the block.
    freq = np.fft.rfftfreq(t.size, 1 / RATE)
    band = (1 - np.exp(-(freq / low) ** 4)) * np.exp(-(freq / high) ** 2)
    signal = np.fft.irfft(np.fft.rfft(RNG.normal(size=t.size)) * band, t.size)
    return signal / max(1e-9, signal.std())


def contour(t, attack, release):
    return np.minimum(1, t / attack) * np.minimum(1, (t[-1] - t) / release)


def hit(t, decay, attack=0.003):
    return contour(t, attack, 0.02) * np.exp(-t / decay)


def mix(output, time, data):
    # Wrap tails at loop boundaries for reverb and syncopated pickups.
    start = int(round(time * RATE)) % output.shape[0]
    length = min(len(data), len(output) - start)
    output[start:start + length] += data[:length]
    if length < len(data):
        output[:len(data) - length] += data[length:]


def pan(x, amount=0.50):
    return np.column_stack([x * np.sqrt(1 - amount), x * np.sqrt(amount)])


def master(name, data, drive=1.1):
    data = data - np.mean(data, axis=0)
    data = np.tanh(data * drive / max(np.abs(data).max(), 1e-9))
    data *= 0.85 / np.abs(data).max()
    assert np.isfinite(data).all() and np.std(data) > 0.01
    pcm = np.round(np.clip(data, -1, 1) * 32767).astype("<i2")
    with wave.open(str(ROOT / f"{name}.wav"), "wb") as f:
        f.setnchannels(1 if data.ndim == 1 else data.shape[1])
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(pcm.tobytes())
    print(f"{name:12} {len(data)/RATE:6.2f}s   RMS {np.std(data):.3f}   Boundary {np.max(np.abs(data[0]-data[-1])):.3f}")


def flight():
    t = timeline(5)
    growl = 0.75 * noise(t, 26, 140) + 0.44 * noise(t, 155, 530)
    turbine = (0.31 * tone(t, 83, 0.15 * tone(t, 2)) + 0.12 * tone(t, 168.4)
               + 0.08 * tone(t, 453.6, 0.6 * tone(t, 0.6)) + 0.05 * tone(t, 911.4))
    pressure = 0.26 * noise(t, 550, 2350) + 0.13 * noise(t, 2200, 7300)
    engine = (growl + pressure) * (1 + 0.07 * tone(t, 0.6) + 0.05 * tone(t, 27)) + turbine
    master("engine", engine, 1.8)
    wind = noise(t, 60, 380) * (1 + 0.20 * tone(t, 0.4) + 0.15 * tone(t, 1.2))
    master("wind", pan(wind) + np.column_stack([0.27 * noise(t, 350, 3400) for _ in range(2)]))
    cabin = noise(t, 42, 200) * 0.76 + tone(t, 109) * 0.39 + 0.09 * tone(t, 436)
    cabin += noise(t, 390, 1690) * 0.27 + 0.04 * tone(t, 1600, 0.6 * tone(t, 0.4))
    master("cockpit", cabin, 1.4)
    exhaust = noise(t, 45, 195) * 0.74 + 0.5 * noise(t, 235, 1800)
    master("exhaust", exhaust * (1 + 0.16 * tone(t, 17.4)), 2.1)


def cues():
    t = timeline(0.18)
    snap = 0.72 * noise(t, 240, 6200) * hit(t, 0.022, 0.0007)
    body = (glide(t, 360, 62, 0.013) + noise(t, 95, 580) * 0.7) * hit(t, 0.046, 0.001)
    master("gun", snap + body, 2.4)
    t = timeline(1.35)
    launch = (0.6 * noise(t, 60, 670) + 0.46 * noise(t, 690, 5600)) * hit(t, 0.33, 0.05)
    launch += 0.54 * hit(t, 0.39, 0.12) * glide(t, 1050, 103, 0.24)
    master("launch", launch, 1.7)
    t = timeline(2.6)
    impact = (glide(t, 130, 32, 0.1) * 0.87 + noise(t, 39, 160)) * hit(t, 0.56)
    debris = noise(t, 180, 2800) * hit(t, 0.28) * (0.62 + 0.3 * tone(t, 19))
    sonic = (impact + debris) * (1 + np.exp(-((t - 0.17) / 0.08) ** 2))
    master("burst", sonic + np.roll(sonic, int(0.21 * RATE)) * 0.25, 2.3)
    t = timeline(0.8)
    flare = noise(t, 2000, 7400) * hit(t, 0.19) + 0.77 * glide(t, 1250, 300, 0.016) * hit(t, 0.06)
    master("flare", flare + 0.65 * np.roll(flare, int(0.12 * RATE)))
    t = timeline(0.54)
    gate = np.exp(-((t - 0.07) / 0.047) ** 4) + 0.85 * np.exp(-((t - 0.25) / 0.04) ** 4)
    master("alarm", gate * (tone(t, 760) + 0.32 * tone(t, 1520)))
    t = timeline(0.23)
    master("lock", contour(t, 0.009, 0.04) * (tone(t, 1100) + 0.24 * tone(t, 1650)))
    t = timeline(0.10)
    master("click", (tone(t, 830.61) + tone(t, 1244.5) * 0.32) * hit(t, 0.018))
    t = timeline(0.46)
    master("radio", noise(t, 640, 4780) * hit(t, 0.097, 0.003) * 0.5 +
           tone(t, 1290) * np.exp(-((t - 0.092) / 0.023) ** 4) * 0.32)
    for outcome, chord in (("win", (50, 57, 62, 64, 69)), ("fail", (53, 52, 48, 45, 38))):
        track = np.zeros(len(timeline(2.6)))
        t = timeline(1.6)
        for i, note in enumerate(chord):
            freq = midi(note)
            bell = (tone(t, freq) + 0.31 * tone(t, freq * 2.003) + 0.08 * tone(t, freq * 4.17))
            mix(track, 0.18 * i, bell * hit(t, 0.42, 0.02))
        master(outcome, track)


def midi(key):
    return 440 * 2 ** ((key - 69) / 12)


def score():
    # 16 bars at 112.5 BPM. A D minor / F major progression with extensions,
    # octave pedals and a quarter-note pickup at the end of every fourth bar.
    beat = 8 / 15
    pad = np.zeros((round(64 * beat * RATE), 2))
    pulse = np.zeros_like(pad)
    harmony = [
        (38, 45, 53, 60, 64), (38, 45, 53, 60, 65),
        (34, 41, 50, 57, 62), (34, 41, 50, 57, 60),
        (41, 48, 53, 57, 64), (40, 48, 53, 57, 60),
        (36, 43, 52, 55, 62), (36, 43, 48, 55, 64),
        (38, 45, 53, 60, 65), (38, 45, 53, 57, 64),
        (34, 41, 50, 60, 65), (34, 41, 50, 57, 62),
        (31, 38, 50, 58, 65), (31, 38, 53, 58, 62),
        (36, 43, 52, 55, 62), (33, 40, 52, 57, 64),
    ]
    for b, chord in enumerate(harmony):
        start = 4 * b * beat
        t = timeline(beat * 6)
        for i, note in enumerate(chord):
            f = midi(note)
            layer = (tone(t, f) + 0.46 * tone(t, f * 1.002) + 0.20 * tone(t, f * 2.001)
                     + 0.09 * tone(t, f * 2.994 + 0.03, 0.4 * tone(t, 0.33)))
            shape = np.sin(np.pi * t / (beat * 6)) ** 1.3
            mix(pad, start - beat, pan(shape * layer * (0.8 if i < 2 else 0.42), (0.45, 0.58, 0.28, 0.72, 0.38)[i]))
        for j in (0, 1.5, 2.5, 3.75):
            f = midi(chord[(4, 3, 2, 3)[int(j)]] + 12)
            t = timeline(beat * 3.8)
            signal = (tone(t, f, 0.4 * np.exp(-9 * t) * tone(t, f * 2.001)) + 0.12 * tone(t, f * 2))
            signal *= hit(t, 0.58, 0.023) * (0.52 if j == 0 else 0.26)
            mix(pad, start + beat * j, pan(signal, 0.3 if j < 2 else 0.7))
        for j in range(8):
            t = timeline(beat * 0.95)
            f = midi(chord[(0, 1, 2, 1, 0, 3, 2, 1)[j]])
            staccato = sum(tone(t, f * h) / h for h in range(1, 8))
            mix(pulse, start + beat * j / 2, pan(staccato * hit(t, 0.12, 0.016) * 0.80, 0.58 if j % 2 else 0.42))
            t = timeline(0.092)
            hat = noise(t, 4200, 8100) * hit(t, 0.025) * (0.12 if j % 2 else 0.07)
            mix(pulse, start + beat * j / 2, pan(hat, 0.72 if j % 2 else 0.3))
        for j in ((0, 1.5, 2, 3.5) if b % 2 else (0, 0.75, 2.5)):
            t = timeline(0.68)
            drum = glide(t, 134, 46, 0.036) * hit(t, 0.16) + noise(t, 120, 690) * hit(t, 0.039) * 0.34
            mix(pulse, start + beat * j, pan(drum * 1.45))
        for j in ((1, 3, 3.75) if b % 4 == 3 else (1, 3)):
            t = timeline(0.44)
            crack = (0.32 * noise(t, 400, 4400) + glide(t, 283, 149, 0.02) * 0.36) * hit(t, 0.085)
            mix(pulse, start + beat * j, pan(crack))
    # Short reflections widen the two layers without changing their length.
    for track, name in ((pad, "horizon"), (pulse, "pursuit")):
        for delay, gain in ((0.068, 0.10), (0.153, 0.09), (beat * 0.75, 0.16), (beat * 1.5, 0.08)):
            track += np.roll(track[:, ::-1], int(delay * RATE), axis=0) * gain
        master(name, track, 1.25)


if __name__ == "__main__":
    ROOT.mkdir(parents=True, exist_ok=True)
    flight()
    cues()
    score()
````

## WP11 • Rendering

### Skybreak/game/core/graphics.gd

````gdscript
extends RefCounted
var game
var mat = ShaderMaterial.new()
const ADAPTER_TYPE_OTHER = 0
const ADAPTER_TYPE_INTEGRATED = 1
const ADAPTER_TYPE_DISCRETE = 2
const ADAPTER_TYPE_CPU = 4

static func recommend_quality(adapter_type: int, processor_count: int, physical_memory_bytes: int) -> int:
	# Keep integrated and unknown hardware conservative. Owners can always raise the preset.
	var cores = maxi(1, processor_count)
	var has_eight_gib = physical_memory_bytes >= 8 * 1024 * 1024 * 1024
	var has_sixteen_gib = physical_memory_bytes >= 16 * 1024 * 1024 * 1024
	if adapter_type == ADAPTER_TYPE_DISCRETE:
		return 2 if cores >= 4 and has_eight_gib else 1
	if adapter_type == ADAPTER_TYPE_INTEGRATED:
		return 1 if cores >= 6 and has_sixteen_gib else 0
	if adapter_type == ADAPTER_TYPE_OTHER:
		return 1 if cores >= 8 and has_sixteen_gib else 0
	if adapter_type == ADAPTER_TYPE_CPU:
		return 0
	return 0

static func detect_first_run_quality() -> int:
	var memory = OS.get_memory_info()
	return recommend_quality(
		RenderingServer.get_video_adapter_type(),
		OS.get_processor_count(),
		int(memory.get("physical", 0))
	)

func setup(g):
	game=g
	mat.shader=preload("res://ui/post.gdshader")
	var rect=ColorRect.new()
	rect.material=mat
	rect.mouse_filter=Control.MOUSE_FILTER_IGNORE
	game.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	apply()

func preset(index):
	var s=game.settings
	s.quality=index
	s.scale=[.56,.74,.90,1.0][index]
	s.shadows=index>0
	s.ssao=index>=2
	s.bloom=index>0
	s.grain=index>=2
	s.blur=index>=2
	s.lens=index>0

func apply():
	var s=game.settings
	var view=game.get_viewport()
	view.scaling_3d_scale=clampf(s.scale,0.45,1)
	view.scaling_3d_mode=[Viewport.SCALING_3D_MODE_BILINEAR,Viewport.SCALING_3D_MODE_FSR,Viewport.SCALING_3D_MODE_FSR2][clampi(int(s.upscaler),0,2)]
	view.fsr_sharpness=0.16
	view.screen_space_aa=[Viewport.SCREEN_SPACE_AA_DISABLED,Viewport.SCREEN_SPACE_AA_FXAA,Viewport.SCREEN_SPACE_AA_SMAA][clampi(int(s.antialiasing),0,2)]
	view.use_occlusion_culling=true
	Engine.max_fps=int(s.fps)
	game.world.configure(s)
	var env=game.world.env
	env.ssao_enabled=s.ssao
	env.glow_enabled=s.bloom
	env.glow_intensity=.41
	env.glow_bloom=.025
	env.glow_hdr_threshold=1.35
	env.tonemap_mode=Environment.TONE_MAPPER_ACES if s.tonemap else Environment.TONE_MAPPER_LINEAR
	game.world.sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if s.quality>=2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	mat.set_shader_parameter("grain",.022 if s.grain else 0.)

func tick(_dt):
	var cam=game.camera
	var f=game.flight
	var u=game.world.sun.global_basis.z
	var on=game.state=="playing"
	var rush=float(on and f.boost)
	var flare=0.
	if game.settings.lens and -cam.global_basis.z.dot(u)>.56:
		var uv=cam.unproject_position(cam.global_position+u*10000.)/game.get_viewport().get_visible_rect().size
		mat.set_shader_parameter("sun",uv)
		flare=clampf((.67-uv.distance_to(Vector2(.5,.5)))*2.,0.,1.)*game.world.sun.light_energy*.19
	mat.set_shader_parameter("flare",0.0 if game.settings.get("reduce_flashing",false) else flare)
	mat.set_shader_parameter("rush",rush)
	var flash_limit=0.32 if game.settings.get("reduce_flashing",false) else 0.74
	mat.set_shader_parameter("stress",clampf((f.g-4.)*.135,0,flash_limit) if on else 0.)
	mat.set_shader_parameter("redout",clampf((-f.g-1.)*.16+game.combat.hurt*.58,0,flash_limit) if on else 0.)
	mat.set_shader_parameter("blur",(rush*.9+absf(f.rates.y)*.23) if on and game.settings.blur else 0.)
	var heat_uv=Vector2(2.,2.)
	var heat=0.
	if on and game.camera_mode==0 and is_instance_valid(game.player) and game.player.visible:
		var exhausts=game.player.get_meta("exhausts",PackedVector3Array())
		var size=game.get_viewport().get_visible_rect().size
		var center=Vector2.ZERO
		var count=0
		for exhaust in exhausts:
			var point=game.player.global_transform*exhaust
			if game.camera.is_position_behind(point): continue
			center+=game.camera.unproject_position(point)
			count+=1
		if count>0 and size.x>0. and size.y>0:
			heat_uv=(center/float(count))/size
			heat=clampf(pow(float(f.throttle),3.)*.22+float(f.boost)*.48,0.,.68)
	mat.set_shader_parameter("heat_uv",heat_uv)
	mat.set_shader_parameter("heat",heat)
	var canopy_rain=game.state=="playing" and game.camera_mode==1 and game.settings.weather in [2,4]
	mat.set_shader_parameter("canopy_rain",.72 if canopy_rain else 0.)
````

### Skybreak/game/core/graphics.gd.uid

````text
uid://dkockbn6rhsvs
````

### Skybreak/game/ui/post.gdshader

````glsl
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear;
uniform float grain;
uniform float blur;
uniform vec2 sun;
uniform float flare;
uniform float stress;
uniform float redout;
uniform float rush;
uniform vec2 heat_uv;
uniform float heat;
uniform float canopy_rain;
float hash(vec2 p){ return fract(52.982*fract(dot(p,vec2(0.06711,0.005837)))); }
void fragment(){
 vec2 q=SCREEN_UV-.5;
 float r=length(q);
 vec2 uv=SCREEN_UV;
 float heat_radius=length((SCREEN_UV-heat_uv)*vec2(1.77,1.));
 float heat_mask=heat*exp(-heat_radius*17.);
 uv.x+=sin((SCREEN_UV.y+TIME*.075)*82.)*heat_mask*.0016;
 uv.y+=cos((SCREEN_UV.x-TIME*.062)*57.)*heat_mask*.0011;
 vec3 c=texture(scene,clamp(uv,vec2(0.),vec2(1.))).rgb;
 if(blur>.001){
  for(int i=1;i<=4;i++){ c+=texture(scene,SCREEN_UV-q*float(i)*.012*blur*r).rgb; }
  c*=.2;
 }
 if(flare>.001){
  vec2 d=(sun-.5);
  float i=length((q-d)*vec2(1.77,1.));
  c+=vec3(1.,.65,.29)*flare*(.02/(i+.03)+.04*exp(-abs(q.y-d.y)*100.));
  c+=vec3(.21,.59,.87)*flare*.14*(1.-smoothstep(.044,.046,length((q+d*.86)*vec2(1.77,1.))));
 }
 if(rush>.01){
  float streak=hash(vec2(floor(atan(q.y,q.x)*150.),floor(TIME*24.)));
  c+=rush*step(.951,streak)*smoothstep(.3,.72,r)*.65;
 }
 c+=vec3((hash(FRAGCOORD.xy+fract(TIME*5.)*132.)-.5)*grain);
 if(canopy_rain>.001){
  vec2 grid=SCREEN_UV*vec2(75.,44.);
  vec2 id=floor(grid);
  vec2 cell=fract(grid);
  float seed=hash(id);
  float track=step(.77,seed);
  float fall=fract(TIME*(.14+seed*.1)+seed*8.);
  float x=fract(seed*19.13+sin(TIME*.31+seed*22.)*.018);
  float streak=(1.-smoothstep(.006,.026,abs(cell.x-x)))*step(cell.y,fall)*step(fall-.15,cell.y);
  float rim=(1.-smoothstep(.2,.7,SCREEN_UV.y))*smoothstep(.02,.12,SCREEN_UV.y);
  float drop=streak*track*rim*canopy_rain*.19;
  c=mix(c,c+vec3(.21,.29,.35),drop);
 }
 c*=1.-smoothstep(.19,.76,r)*.17;
 float edge=smoothstep(.12,.59,r);
 c=mix(c,vec3(.22,.006,.002),edge*redout);
 c*=1.-stress*(.28+.72*edge);
 COLOR=vec4(c,1.);
}
````

### Skybreak/game/ui/post.gdshader.uid

````text
uid://bdkihke8thvh1
````

## WP12 • Release and tests

### Skybreak/.gitignore

````text
.tools/
.venv/
**/.godot/
**/__pycache__/
*.log
build/
*.tmp
game/world/.qa/
````

### Skybreak/Fly with hands.cmd

````bat
@echo off
setlocal
cd /d "%~dp0"
if not exist "build\Skybreak.exe" (
  echo Run tools\build.ps1 to create the game first.
  pause
  exit /b 1
)
if not exist ".venv\Scripts\python.exe" goto setup
if not exist "gesture\hand_landmarker.task" goto setup
".venv\Scripts\python.exe" -c "import mediapipe, cv2, numpy" >nul 2>&1
if not errorlevel 1 goto ready
:setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "tools\setup_tracker.ps1"
if errorlevel 1 (
  echo Tracker setup failed. You can still play with the keyboard from build\Skybreak.exe.
  pause
  exit /b 1
)
:ready
echo Hold a relaxed hand steady for three seconds. Press Q in the camera window to stop tracking.
start "Skybreak" "build\Skybreak.exe"
".venv\Scripts\python.exe" "gesture\server.py"
if errorlevel 1 pause
````

### Skybreak/game/core/campaign.gd

````gdscript
extends RefCounted
## Serializable story progression for the six fixed campaign sorties.
## Only mission IDs, outcome codes, and boolean story flags are persisted.
const MISSION_IDS = [0, 1, 2, 3, 4, 5]
const FLAG_BY_MISSION = {
	0: "lark_safe",
	1: "relay_disabled",
	2: "corridor_clear",
	3: "northstar_secure",
	4: "course_complete",
	5: "leviathan_defeated"
}
const STORY_LINKS = [
	"Lark's safe arrival gives Northstar the relay's last known location.",
	"The disabled relay exposes the spoofed patrol traffic ahead.",
	"Control can route the hostile formation away from Northstar.",
	"Northstar's relief crew clears the channel for the low-level route.",
	"The cleared route brings Kite within range of Leviathan.",
	"The archipelago is secure."
]
const DEFAULT_STATE = {
	"checkpoint": 0,
	"checkpoint_stage": 0,
	"active_mission": -1,
	"outcomes": {},
	"flags": {}
}
var state: Dictionary = DEFAULT_STATE.duplicate(true)

func reset() -> void:
	state = DEFAULT_STATE.duplicate(true)

func load_state(value: Variant) -> void:
	reset()
	if typeof(value) != TYPE_DICTIONARY:
		return
	var checkpoint_value = value.get("checkpoint", 0)
	if typeof(checkpoint_value) in [TYPE_INT, TYPE_FLOAT]:
		state.checkpoint = clampi(int(checkpoint_value), 0, MISSION_IDS.size())
	var stage_value = value.get("checkpoint_stage", 0)
	if typeof(stage_value) in [TYPE_INT, TYPE_FLOAT]:
		state.checkpoint_stage = maxi(0, int(stage_value))
	var active_value = value.get("active_mission", -1)
	if typeof(active_value) in [TYPE_INT, TYPE_FLOAT]:
		var active = int(active_value)
		if active in MISSION_IDS and active <= state.checkpoint:
			state.active_mission = active
	var outcomes_value = value.get("outcomes", {})
	if typeof(outcomes_value) == TYPE_DICTIONARY:
		for mission_id in MISSION_IDS:
			var result = outcomes_value.get(str(mission_id), "")
			if result in ["won", "failed"]:
				state.outcomes[str(mission_id)] = result
	var flags_value = value.get("flags", {})
	if typeof(flags_value) == TYPE_DICTIONARY:
		for mission_id in MISSION_IDS:
			var flag_name: String = FLAG_BY_MISSION[mission_id]
			if bool(flags_value.get(flag_name, false)):
				state.flags[flag_name] = true

func to_dict() -> Dictionary:
	return state.duplicate(true)

func is_story_mission(mission_id: int) -> bool:
	return mission_id in MISSION_IDS

func is_unlocked(mission_id: int) -> bool:
	return is_story_mission(mission_id) and mission_id <= int(state.checkpoint)

func resume_mission() -> int:
	var active = int(state.active_mission)
	if active in MISSION_IDS and active <= int(state.checkpoint):
		return active
	return mini(int(state.checkpoint), MISSION_IDS.size() - 1)

func is_complete() -> bool:
	return int(state.checkpoint) >= MISSION_IDS.size()

func begin_sortie(mission_id: int, resume_checkpoint: bool = false) -> bool:
	if not is_unlocked(mission_id):
		return false
	var saved_stage = int(state.checkpoint_stage) if resume_checkpoint and int(state.active_mission) == mission_id else 0
	state.active_mission = mission_id
	state.checkpoint_stage = saved_stage
	state.outcomes[str(mission_id)] = "in_progress"
	return true

func record_stage(mission_id: int, stage: int) -> bool:
	if not is_story_mission(mission_id) or int(state.active_mission) != mission_id:
		return false
	var next_stage = maxi(0, int(stage))
	if next_stage <= int(state.checkpoint_stage):
		return false
	state.checkpoint_stage = next_stage
	return true

func finish_sortie(mission_id: int, won: bool) -> bool:
	if not is_story_mission(mission_id):
		return false
	var result = "won" if won else "failed"
	state.outcomes[str(mission_id)] = result
	if won:
		state.flags[FLAG_BY_MISSION[mission_id]] = true
		if mission_id == int(state.checkpoint):
			state.checkpoint = mini(mission_id + 1, MISSION_IDS.size())
		state.checkpoint_stage = 0
		state.active_mission = -1
	else:
		state.active_mission = mission_id
	return true

func story_link_for(mission_id: int) -> String:
	if not is_story_mission(mission_id):
		return ""
	if mission_id == 0:
		return ""
	var previous_flag: String = FLAG_BY_MISSION[mission_id - 1]
	if bool(state.flags.get(previous_flag, false)):
		return STORY_LINKS[mission_id - 1]
	return ""
````

### Skybreak/game/core/campaign.gd.uid

````text
uid://buaciq3g5toas
````

### Skybreak/game/core/save_store.gd

````gdscript
extends RefCounted

## Reads JSON save files with a previous-good-copy fallback and writes a
## versioned temporary file before replacing the primary.
static func read_json(path: String, current_version: int) -> Dictionary:
	for candidate in [path, path+".bak"]:
		if not FileAccess.file_exists(candidate): continue
		var parser = JSON.new()
		if parser.parse(FileAccess.get_file_as_string(candidate))!=OK: continue
		var parsed = parser.data
		if typeof(parsed)!=TYPE_DICTIONARY: continue
		var version = parsed.get("_schema_version",1)
		if typeof(version) not in [TYPE_INT,TYPE_FLOAT] or int(version)<1 or int(version)>current_version: continue
		var recovered = candidate!=path
		if recovered:
			var absolute_path = ProjectSettings.globalize_path(path)
			var absolute_backup = ProjectSettings.globalize_path(candidate)
			DirAccess.remove_absolute(absolute_path)
			if DirAccess.copy_absolute(absolute_backup,absolute_path)!=OK:
				push_warning("Loaded backup save but could not restore primary file: "+path)
			else:
				print("Recovered save from backup: "+path)
		return {"found":true,"recovered":recovered,"data":parsed}
	return {"found":false,"recovered":false,"data":{}}

static func write_json(path: String, data: Dictionary, current_version: int) -> bool:
	var payload = data.duplicate(true)
	payload["_schema_version"] = current_version
	var temp_path = path+".tmp"
	var file = FileAccess.open(temp_path,FileAccess.WRITE)
	if file==null:
		push_warning("Could not open temporary save file: "+temp_path)
		return false
	file.store_string(JSON.stringify(payload,"  "))
	file.flush()
	file.close()
	var absolute_path = ProjectSettings.globalize_path(path)
	var absolute_temp = ProjectSettings.globalize_path(temp_path)
	var absolute_backup = ProjectSettings.globalize_path(path+".bak")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(absolute_backup)
		if DirAccess.copy_absolute(absolute_path,absolute_backup)!=OK:
			DirAccess.remove_absolute(absolute_temp)
			push_warning("Could not preserve previous save as backup: "+path)
			return false
		DirAccess.remove_absolute(absolute_path)
	var result = DirAccess.rename_absolute(absolute_temp,absolute_path)
	if result!=OK:
		DirAccess.remove_absolute(absolute_temp)
		push_warning("Could not replace save file: "+path)
	return result==OK
````

### Skybreak/game/core/save_store.gd.uid

````text
uid://cme3odmoqxmli
````

### Skybreak/game/export_presets.cfg

````ini
[preset.0]

name="Windows Desktop"
platform="Windows Desktop"
runnable=true
export_filter="all_resources"
include_filter="*.json"
exclude_filter="tests/*,art/fleet_test.gd,art/check_combat.gd,audio/test_audio.gd,world/.qa/*"
export_path="../build/Skybreak.exe"
script_export_mode=2

[preset.0.options]

custom_template/debug=""
custom_template/release="res://../.tools/templates/windows_release_x86_64.exe"
debug/export_console_wrapper=0
binary_format/embed_pck=true
binary_format/architecture="x86_64"
application/modify_resources=true
application/icon="res://icon.svg"
application/file_version="1.2.1.0"
application/product_version="1.2.1.0"
application/product_name="Skybreak"
application/file_description="Skybreak | Flight over Northstar"
application/export_angle=2
application/export_d3d12=2
````

### Skybreak/game/tests/airframe_damage_test.gd

````gdscript
extends SceneTree

const Fleet = preload("res://art/fleet.gd")
const Damage = preload("res://art/airframe_damage.gd")
var checks = 0
var failures = 0

func _initialize(): run.call_deferred()

func check(value: bool, label: String):
	checks += 1
	if not value:
		failures += 1
		printerr("FAIL ",label)

func run():
	var fleet = Fleet.new()
	for kind in Fleet.TYPES + ["Unknown"]:
		var damaged = fleet.make(kind,1)
		var pristine = fleet.make(kind,1)
		Damage.apply(pristine,1.0)
		for health in [1.0,0.7,0.25,0.0,2.0,-1.0,1.0]:
			Damage.apply(damaged,health)
			var expected = 1.0-clampf(health,0.0,1.0)
			check(is_equal_approx(damaged.get_meta("airframe_damage"),expected),kind+" damage clamps and resets")
			for part in damaged.get_children():
				if part.name.begins_with("Plume") or part.name.begins_with("HeatHaze"): continue
				check(is_equal_approx(float(part.get_instance_shader_parameter("damage_amount")),expected),kind+" part receives its own damage state")
				var peer = pristine.get_child(part.get_index()) as MeshInstance3D
				check(is_zero_approx(float(peer.get_instance_shader_parameter("damage_amount"))),kind+" sibling remains pristine")
				check(part.mesh==peer.mesh,kind+" damage retains shared meshes")
				check(part.material_override==null,kind+" damage avoids material duplication")
		pristine.free()
		damaged.free()
	var game = load("res://main.tscn").instantiate()
	game.testing = true
	game.settings.master = 0.0
	root.add_child(game)
	game.start(0)
	game.flight.hp = 28.0
	game._physics_process(1.0/60.0)
	check(is_equal_approx(game.player.get_meta("airframe_damage"),0.72),"Production flight updates player damage")
	var unit = game.squad.units[0]
	unit.hp = unit.max_hp*0.4
	game.squad.tick(1.0/60.0)
	check(is_equal_approx(unit.model.get_meta("airframe_damage"),0.6),"Production squad updates unit damage")
	game.start(0)
	game._physics_process(1.0/60.0)
	check(is_zero_approx(game.player.get_meta("airframe_damage")),"New sortie restores pristine player")
	game.queue_free()
	for i in 5: await process_frame
	print("Airframe damage checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
````

### Skybreak/game/tests/airframe_damage_test.gd.uid

````text
uid://ehhdi56k3r3g
````

### Skybreak/game/tests/benchmark.gd

````gdscript
extends SceneTree
func _initialize(): measure.call_deferred()
func measure():
	var g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	root.add_child(g)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	g.start(0)
	for quality in [2,1,0,3]:
		g.graphics.preset(quality)
		g.graphics.apply()
		Engine.max_fps=0
		g.start(0)
		for i in 180: await process_frame
		var duration=[]
		var stamp=Time.get_ticks_usec()
		var start=stamp
		for i in 300:
			await process_frame
			var now=Time.get_ticks_usec()
			duration.append((now-stamp)*.001)
			stamp=now
		duration.sort()
		print("Preset ",quality," scale ",g.settings.scale," viewport ",root.size," frames 300 fps ",snappedf(300e6/(stamp-start),.1)," p50 ms ",duration[150]," p95 ms ",duration[284]," draw calls ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," tris ",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	g.shutdown()
````

### Skybreak/game/tests/benchmark.gd.uid

````text
uid://d2agehu1l65ae
````

### Skybreak/game/tests/campaign_test.gd

````gdscript
extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	var Campaign = preload("res://core/campaign.gd")
	var campaign = Campaign.new()
	check(campaign.resume_mission() == 0, "fresh campaign resumes first mission")
	check(campaign.is_unlocked(0) and not campaign.is_unlocked(1), "only first mission unlocked")
	check(campaign.begin_sortie(0), "start first mission")
	check(campaign.to_dict()["active_mission"] == 0, "active mission checkpoint")
	check(campaign.record_stage(0, 1), "record sortie stage")
	check(campaign.to_dict()["checkpoint_stage"] == 1, "stage checkpoint persists in memory")
	check(campaign.finish_sortie(0, false), "record failed sortie")
	check(campaign.resume_mission() == 0 and not campaign.is_unlocked(1), "failed sortie stays available")
	var failed_save = campaign.to_dict()
	var retry = Campaign.new()
	retry.load_state(failed_save)
	check(retry.resume_mission() == 0 and retry.to_dict()["checkpoint_stage"] == 1, "failed stage survives profile reload")
	check(retry.begin_sortie(0, true), "begin failed sortie from saved checkpoint")
	check(retry.to_dict()["checkpoint_stage"] == 1, "resume keeps saved stage")
	check(retry.to_dict()["outcomes"]["0"] == "in_progress", "resume marks sortie in progress")
	check(retry.begin_sortie(0), "explicit fresh start remains available")
	check(retry.to_dict()["checkpoint_stage"] == 0, "fresh start clears saved stage")
	check(retry.record_stage(0, 2), "fresh sortie can reach a later stage")
	check(retry.finish_sortie(0, true), "record successful sortie")
	check(retry.is_unlocked(1) and retry.resume_mission() == 1, "success unlocks next mission")
	check(retry.to_dict()["checkpoint_stage"] == 0 and retry.to_dict()["active_mission"] == -1, "success clears active checkpoint")
	check(retry.story_link_for(1).contains("Lark"), "story link follows prior outcome")
	var persisted = retry.to_dict()
	var restored = Campaign.new()
	restored.load_state(persisted)
	check(restored.is_unlocked(1) and restored.to_dict()["flags"].get("lark_safe", false), "checkpoint restores flags")
	restored.load_state({"checkpoint": 99, "active_mission": 5, "outcomes": {"5": "won"}, "flags": {"leviathan_defeated": true}})
	check(restored.is_complete() and restored.resume_mission() == 5, "completed campaign clamps restore")
	print("Campaign checks complete, failures = ", failures)
	quit(failures)
````

### Skybreak/game/tests/campaign_test.gd.uid

````text
uid://hftx57rp2sa7
````

### Skybreak/game/tests/graphics_test.gd

````gdscript
extends SceneTree

var failures = 0

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", label)

func _initialize() -> void:
	var graphics = preload("res://core/graphics.gd")
	var gib = 1024 * 1024 * 1024
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 8, 16 * gib) == 2, "strong discrete PC starts at High")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 4, 8 * gib) == 2, "GTX 1650 class PC can start at High")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_DISCRETE, 4, 4 * gib) == 1, "memory-limited discrete PC starts at Medium")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_INTEGRATED, 8, 16 * gib) == 1, "strong integrated PC starts at Medium")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_INTEGRATED, 4, 8 * gib) == 0, "basic integrated PC starts at Low")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_OTHER, 8, 16 * gib) == 1, "unknown adapter stays conservative")
	check(graphics.recommend_quality(graphics.ADAPTER_TYPE_CPU, 32, 64 * gib) == 0, "software renderer starts at Low")
	check(graphics.detect_first_run_quality() in [0, 1, 2], "live adapter detection returns a supported preset")
	print("Graphics preset checks complete, failures = ", failures)
	quit(failures)
````

### Skybreak/game/tests/graphics_test.gd.uid

````text
uid://rclsrcjtinvn
````

### Skybreak/game/tests/hud_control_test.gd

````gdscript
extends SceneTree

const HUD_CONTROLS = preload("res://ui/hud_controls.gd")
const CONTROL_SCREENS = preload("res://ui/control_screens.gd")

class FakeFlight:
	var speed := 190.0
	var pos := Vector3(0, 1200, 0)
	var heading := 0.0
	var hp := 100.0
	var throttle := 0.7
	var fuel := 0.85
	var grounded := true
	var gear := false
	var stall := false
	var vel := Vector3.ZERO
	var engine := 1.0
	var wing := 1.0
	var reserve := 1.0

class FakeMission:
	var markers: Array[Vector3] = []
	var result := ""
	var objective := "Protect the flight and reach the island beacon."
	var time := 12.0
	func info() -> Dictionary: return {"kind": "Escort"}
	func annotate() -> String: return "STAGE 1 / 4"
	func full_name() -> String: return "Glass Harbor"

class FakeCombat:
	var ammo := 240
	var missiles := 4
	var flares := 6
	var score := 450
	var hurt := 0.0
	var incoming := false
	var locked := false
	var lock_progress := 0.0
	var kills := 2

class FakeSquad:
	var units: Array = []
	var target: Dictionary = {}
	var wingman_order := "cover"
	var wingmen := false
	func has_wingmen() -> bool: return wingmen

class FakeInput:
	var status := "offline"
	var packet := {"light": true}
	var preview
	var last_video := 0

class FakeSound:
	var subtitle_line := ""

class FakeWorld:
	func height_at(_x: float, _z: float) -> float: return 0.0

class FakePanel:
	var s := {}
	var control_screens: Control
	var labels := {
		"key/lock": "Q", "key/missile": "M", "key/flare": "Z",
		"syskey/camera": "V", "syskey/help": "F1",
		"syskey/wing_attack": "F5", "syskey/wing_cover": "F6",
		"pad/lock": "X", "pad/missile": "B", "pad/flare": "Y",
		"syspad/camera": "BACK", "syspad/help": "START",
		"syspad/wing_attack": "LS", "syspad/wing_cover": "RS"
	}
	func binding_label(action: String) -> String: return str(labels.get(action, "UNBOUND"))

class FakeGame:
	var state := "playing"
	var settings := {"hud_mode": 0, "subtitles": true, "preview": false, "gestures": false, "colorblind": 0}
	var flight := FakeFlight.new()
	var mission := FakeMission.new()
	var combat := FakeCombat.new()
	var squad := FakeSquad.new()
	var input := FakeInput.new()
	var sound := FakeSound.new()
	var world := FakeWorld.new()
	var controls := {}
	var notice := ""
	var notice_time := 0.0
	var panel := FakePanel.new()
	var hud

var checks := 0
var failures := 0
var viewport: SubViewport
var fake_game: FakeGame
var hud

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func fits(control: Control, viewport_size: Vector2i) -> bool:
	var rect := control.get_global_rect()
	return rect.size.x > 0 and rect.size.y > 0 and rect.position.x >= -1 and rect.position.y >= -1 and rect.end.x <= viewport_size.x + 1 and rect.end.y <= viewport_size.y + 1

func _run() -> void:
	fake_game = FakeGame.new()
	viewport = SubViewport.new()
	viewport.size = Vector2i(1600, 900)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var control_screens := CONTROL_SCREENS.new()
	viewport.add_child(control_screens)
	fake_game.panel.control_screens = control_screens
	hud = HUD_CONTROLS.new()
	viewport.add_child(hud)
	fake_game.hud = {"map_open": false, "board_open": false, "team_color": func(_team: int) -> Color: return Color.WHITE}
	hud.setup(fake_game)
	fake_game.squad.wingmen = true
	control_screens._input(InputEventKey.new())
	hud.refresh_state()
	check(control_screens.input_device == "KEYBOARD", "Keyboard activity is recognized by the shared device tracker")
	check(hud.prompt_text.text == "Q TARGET    M MISSILE    Z FLARE    V VIEW    F1 HELP", "Full HUD uses customized keyboard action bindings")
	check(hud.wingman_text.text == "WINGMAN  COVER   /   F5 ATTACK   ·   F6 COVER", "Wingman prompt uses customized keyboard system bindings")
	var pad_activity := InputEventJoypadButton.new()
	pad_activity.pressed = true
	control_screens._input(pad_activity)
	hud.refresh_state()
	check(control_screens.input_device == "GAMEPAD", "Gamepad activity is recognized by the shared device tracker")
	check(hud.prompt_text.text == "X TARGET    B MISSILE    Y FLARE    BACK VIEW    START HELP", "Full HUD changes to customized gamepad action bindings")
	check(hud.wingman_text.text == "WINGMAN  COVER   /   LS ATTACK   ·   RS COVER", "Wingman prompt changes to customized gamepad system bindings")
	control_screens._input(InputEventKey.new())
	hud.refresh_state()
	check(hud.prompt_text.text == "Q TARGET    M MISSILE    Z FLARE    V VIEW    F1 HELP", "Full HUD returns to keyboard prompts after keyboard activity")
	var sizes: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1600, 1000), Vector2i(2560, 1080), Vector2i(3840, 2160)]
	for viewport_size in sizes:
		viewport.size = viewport_size
		for frame in 2: await process_frame
		check(viewport.size == viewport_size, "HUD viewport applies %s" % viewport_size)
		check(hud.get_rect().size.is_equal_approx(Vector2(viewport_size)), "Native flight HUD fills %s" % viewport_size)
		for mode in 3:
			fake_game.settings.hud_mode = mode
			hud.refresh_state()
			for frame in 2: await process_frame
			check(hud.full_group.visible == (mode == 0), "Full HUD group follows mode %d at %s" % [mode, viewport_size])
			check(hud.minimal_group.visible == (mode == 1), "Minimal HUD group follows mode %d at %s" % [mode, viewport_size])
			check(hud.off_objective_title.visible == (mode == 2), "Objective remains visible in Off mode at %s" % viewport_size)
			check(fits(hud.full_group, viewport_size), "Full HUD group fits %s" % viewport_size)
			check(fits(hud.minimal_group, viewport_size), "Minimal HUD group fits %s" % viewport_size)
			check(fits(hud.vital_group, viewport_size), "Status HUD group fits %s" % viewport_size)
		fake_game.hud.map_open = true
		fake_game.settings.hud_mode = 0
		hud.refresh_state()
		for frame in 2: await process_frame
		check(hud.map_panel.visible, "Sector map is available in Full HUD mode at %s" % viewport_size)
		check(fits(hud.map_panel, viewport_size), "Sector map panel stays in bounds at %s" % viewport_size)
		fake_game.hud.map_open = false
		fake_game.hud.board_open = true
		hud.refresh_state()
		for frame in 2: await process_frame
		check(hud.board_panel.visible, "Mission board is available at %s" % viewport_size)
		check(fits(hud.board_panel, viewport_size), "Mission board stays in bounds at %s" % viewport_size)
		fake_game.hud.board_open = false
	print("HUD Control checks %d failures %d" % [checks, failures])
	hud.free()
	viewport.free()
	await process_frame
	quit(0 if failures == 0 else 1)
````

### Skybreak/game/tests/hud_control_test.gd.uid

````text
uid://bkedlqj17qqrk
````

### Skybreak/game/tests/input_test.gd

````gdscript
extends SceneTree

var checks=0
var failures=0

func check(value,label):
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func _initialize():
	var input=preload("res://core/input.gd").new()
	input.settings={"dead_zone":0.2,"response_curve":2.0}
	input.bindings=input.DEFAULT_BINDINGS.duplicate(true)
	check(input.bindings.pad_axes.pitch==[JOY_AXIS_LEFT_Y,-1.0],"left stick up commands nose up by default")
	check(input.bindings.system_keys.wing_attack==KEY_F5 and input.bindings.system_keys.wing_cover==KEY_F6,"wingman orders have distinct keyboard defaults")
	check(input.bindings.system_pad.wing_attack==JOY_BUTTON_LEFT_STICK and input.bindings.system_pad.wing_cover==JOY_BUTTON_RIGHT_STICK,"wingman orders have distinct gamepad defaults")
	check(is_equal_approx(input.shape_axis(0.1),0.0),"controller axis stays inside the dead zone")
	check(is_equal_approx(input.shape_axis(0.6),0.25),"response curve applies after dead zone")
	check(is_equal_approx(input.shape_axis(-0.6),-0.25),"response curve preserves negative direction")

	var custom={
		"keyboard_axes":{"pitch":[KEY_UP,KEY_DOWN]},
		"keyboard_actions":{"gun":KEY_X},
		"system_keys":{"pause":KEY_O},
		"system_pad":{"camera":JOY_BUTTON_Y},
		"pad_axes":{"roll":[JOY_AXIS_RIGHT_Y,-1.0]}
	}
	input.merge_bindings(custom)
	check(input.bindings.keyboard_axes.pitch==[KEY_UP,KEY_DOWN],"keyboard flight axis rebind")
	check(input.bindings.keyboard_actions.gun==KEY_X,"keyboard action rebind")
	check(input.bindings.system_keys.pause==KEY_O,"system shortcut rebind")
	check(input.bindings.system_pad.camera==JOY_BUTTON_Y,"gamepad system shortcut rebind")
	check(input.bindings.pad_axes.roll==[JOY_AXIS_RIGHT_Y,-1.0],"signed controller axis rebind")

	var key_event=InputEventKey.new()
	key_event.pressed=true
	key_event.physical_keycode=KEY_O
	check(input.matches_system_action("pause",key_event),"configured keyboard shortcut matches event")
	key_event.physical_keycode=KEY_P
	check(not input.matches_system_action("pause",key_event),"old shortcut stops matching after rebind")
	var pad_event=InputEventJoypadButton.new()
	pad_event.pressed=true
	pad_event.button_index=JOY_BUTTON_Y
	check(input.matches_system_action("camera",pad_event),"configured gamepad system shortcut matches event")
	key_event.physical_keycode=KEY_F5
	check(input.matches_system_action("wing_attack",key_event),"wingman attack keyboard shortcut matches")
	pad_event.button_index=JOY_BUTTON_RIGHT_STICK
	check(input.matches_system_action("wing_cover",pad_event),"wingman cover gamepad shortcut matches")

	var saved=JSON.parse_string(JSON.stringify({"bindings":input.bindings})).bindings
	var restored=preload("res://core/input.gd").new()
	restored.settings={}
	restored.bindings=restored.DEFAULT_BINDINGS.duplicate(true)
	restored.merge_bindings(saved)
	check(restored.bindings.system_keys.pause==KEY_O and restored.bindings.system_pad.camera==JOY_BUTTON_Y,"binding schema survives JSON save and reload")
	check(restored.bindings.system_keys.wing_attack==KEY_F5 and restored.bindings.system_pad.wing_cover==JOY_BUTTON_RIGHT_STICK,"wingman order defaults survive JSON save and reload")
	check(restored.bindings.keyboard_axes.pitch==[KEY_UP,KEY_DOWN],"saved axis binding survives JSON reload")
	check(restored.bindings.keyboard_actions.missile==KEY_F,"missing saved fields retain defaults")
	print("Input checks complete, checks = ",checks,", failures = ",failures)
	quit(failures)
````

### Skybreak/game/tests/input_test.gd.uid

````text
uid://dxuoudoshiiet
````

### Skybreak/game/tests/link_test.gd

````gdscript
extends SceneTree
# Run alongside the tracker demo for a real loopback integration check.
var receiver = preload("res://core/input.gd").new()
var plane = preload("res://core/flight.gd").new()
var start_time
var samples = []
var observed = {}
var max_bank = 0
var assist_seen = false
var preview_seen = false
var demo_complete = false
func _initialize():
	var config = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
	receiver.setup(config.defaults,config.input)
	plane.cfg = config.flight
	plane.reset()
	plane.pos.y = 3500
	var stage = Node3D.new()
	root.add_child(stage)
	var eye = Camera3D.new()
	stage.add_child(eye)
	var env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = ProceduralSkyMaterial.new()
	eye.environment = env
	var ship = preload("res://art/fleet.gd").new().make("Kestrel",1)
	stage.add_child(ship)
	ship.name = "Player"
	start_time = Time.get_ticks_msec()

func _physics_process(dt):
	var c = receiver.poll()
	plane.step(dt,c,0)
	var stage = root.get_child(0)
	stage.get_node("Player").transform = Transform3D(plane.basis,plane.pos)
	stage.get_child(0).transform = Transform3D(plane.basis,plane.pos+plane.basis*Vector3(0,5,22))
	max_bank = maxf(max_bank,absf(plane.roll))
	if receiver.preview: preview_seen = true
	if c.assist: assist_seen = true
	if receiver.status == "tracking":
		if assist_seen: demo_complete = true
		observed[receiver.packet.gesture] = true
		if receiver.packet.seq != observed.get("last",0):
			observed.last = receiver.packet.seq
			samples.append(receiver.latency)
	if demo_complete or Time.get_ticks_msec()-start_time>27000:
		samples.sort()
		print("Tracker samples ",samples.size()," median ms ",samples[samples.size()/2] if samples else -1," p95 ms ",samples[int(samples.size()*0.95)] if samples else -1," max bank ",max_bank," preview ",preview_seen," assist ",assist_seen," recovered ",demo_complete," gestures ",observed)
		quit(0 if samples.size()>120 and max_bank>0.1 and preview_seen and demo_complete else 1)
	return false
````

### Skybreak/game/tests/link_test.gd.uid

````text
uid://ehv6sl0rsjxb
````

### Skybreak/game/tests/save_store_test.gd

````gdscript
extends SceneTree

const SAVE_STORE = preload("res://core/save_store.gd")
var failures = 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ",label)

func _initialize() -> void:
	var path = "user://settings_recovery_test.json"
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	check(SAVE_STORE.write_json(path,{"master":0.8,"subtitles":true},2),"initial settings write")
	check(SAVE_STORE.write_json(path,{"master":0.4,"subtitles":false},2),"settings update")
	check(FileAccess.file_exists(path+".bak"),"settings previous version backed up")
	var damaged = FileAccess.open(path,FileAccess.WRITE)
	damaged.store_string("{ corrupt settings")
	damaged.close()
	var recovered = SAVE_STORE.read_json(path,2)
	check(recovered.found and recovered.recovered,"corrupt settings recover")
	check(is_equal_approx(float(recovered.data.master),0.8) and recovered.data.subtitles,"backup restores previous settings")
	check(SAVE_STORE.read_json(path,2).found,"recovered primary restored")
	var future = FileAccess.open(path,FileAccess.WRITE)
	future.store_string(JSON.stringify({"_schema_version":99,"master":0.1}))
	future.close()
	var future_recovery = SAVE_STORE.read_json(path,2)
	check(future_recovery.found and future_recovery.recovered,"unsupported future version recovers backup")
	var missing = SAVE_STORE.read_json("user://settings_recovery_missing.json",2)
	check(not missing.found,"missing settings use defaults")
	for suffix in ["",".bak",".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path+suffix))
	print("Save recovery checks complete, failures = ",failures)
	quit(failures)
````

### Skybreak/game/tests/save_store_test.gd.uid

````text
uid://dm0j4tvkysfkv
````

### Skybreak/game/tests/smoke.gd

````gdscript
extends SceneTree
# Exercise the integrated game without opening a camera or touching the pilot save.
var g
var checks=0
var failed=0
func _initialize(): run.call_deferred()
func verify(ok, description):
	checks+=1
	if not ok:
		failed+=1
		push_error(description)
func key(code):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=true
	g._input(e)
func hold(code, pressed):
	var e=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func joy_button(button, pressed=true):
	var e=InputEventJoypadButton.new()
	e.button_index=button
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	root.add_child(g)
	await process_frame
	verify(g.state=="menu" and g.panel.page=="home","Menu boot")
	var original_missile_button=int(g.settings.bindings.pad_actions.missile)
	g.panel.activate("bind/pad/missile")
	joy_button(JOY_BUTTON_BACK)
	verify(g.panel.binding_target.is_empty(),"Gamepad B cancels an armed gamepad binding")
	verify(int(g.settings.bindings.pad_actions.missile)==original_missile_button,"Cancel leaves gamepad binding unchanged")
	var original_pause_key=int(g.settings.bindings.system_keys.pause)
	g.panel.activate("bind/syskey/pause")
	joy_button(JOY_BUTTON_BACK)
	verify(g.panel.binding_target.is_empty(),"Gamepad B cancels an armed system-key binding")
	verify(int(g.settings.bindings.system_keys.pause)==original_pause_key,"Cancel leaves system binding unchanged")
	g.panel.activate("bind/pad/flare")
	joy_button(JOY_BUTTON_X)
	verify(int(g.settings.bindings.pad_actions.flare)==JOY_BUTTON_X and g.panel.binding_target.is_empty(),"Gamepad binding capture still accepts a button")
	g.settings.bindings.pad_actions.flare=int(g.input.DEFAULT_BINDINGS.pad_actions.flare)
	for id in 9:
		if id<6: g.panel.activate("campaign")
		g.panel.activate("brief/"+str(id))
		verify(g.panel.page=="briefing" and g.panel.choice==id,"Briefing %s"%id)
		g.panel.activate("fly")
		for frame in 60:
			await process_frame
			if g.state=="playing": break
		verify(g.state=="playing" and g.mission.id==id and g.elapsed>0.,"Start %s"%id)
		verify(g.flight.pos.is_finite() and g.player.visible,"Aircraft %s"%id)
		if id==6: verify(g.squad.units.is_empty(),"Empty free flight")
		key(KEY_P)
		var at=g.elapsed
		await physics_frame
		verify(g.state=="pause" and g.elapsed==at,"Pause %s"%id)
		g.panel.activate("resume")
		key(KEY_F1)
		verify(g.state=="pause" and g.panel.page=="help","Help %s"%id)
		key(KEY_F1)
		verify(g.state=="playing","Close help %s"%id)
		key(KEY_M)
		verify(g.hud.map_open,"Map")
		key(KEY_TAB)
		verify(g.hud.board_open and not g.hud.map_open,"Score")
		key(KEY_ESCAPE)
		verify(not g.hud.board_open and g.state=="playing","Overlay close")
		for k in [1,2,3,0]:
			key(KEY_V)
			g.update_camera(.017)
			verify(g.camera_mode==k and g.player.visible==(k!=1) and g.camera.transform.is_finite(),"View %s"%k)
		if id in [6,7]:
			key(KEY_P)
			g.panel.activate("end")
			verify(g.mission.won and g.state=="result","End flight from pause")
		else: g.finish(id%2==0,"Test return")
		verify(g.panel.page=="result","Result")
		g.panel.activate("again")
		verify(g.elapsed==0 and g.mission.id==id and g.flight.hp==100,"Restart")
		g.panel.activate("home")
		verify(g.state=="menu" and g.squad.units.is_empty(),"Home cleanup")
	g.start(6)
	key(KEY_F3)
	verify(g.hud.debug,"Telemetry")
	var time=Time.get_unix_time_from_system()*1000.
	var p={"v":1,"seq":1,"t_ms":time,"cal":1,"status":"tracking","gesture":"tilt","confidence":1.,"actions":["gear"],"roll":-.5,"pitch":.35,"yaw":.25,"throttle":.5}
	g.input.accept(p,time,Time.get_ticks_msec())
	hold(KEY_D,true)
	hold(KEY_CTRL,true)
	var c=g.input.poll()
	verify(c.roll==1. and c.throttle==-1. and c.yaw==.25 and c.gear,"Keys override two axes while tracking")
	hold(KEY_D,false)
	hold(KEY_CTRL,false)
	c=g.input.poll()
	verify(c.roll==-.5 and c.throttle==.5 and not c.gear,"Releasing keys restores gesture axes without repeating an edge")
	var bad=p.duplicate(true)
	bad.t_ms=time-5000
	bad.actions=["gun"]
	g.input.accept(bad,time,Time.get_ticks_msec())
	verify(not g.input.poll().gun,"Discard expired input")
	g.input.last_received=-1000
	g.input.last_good=0
	verify(g.input.poll().roll==0.,"No stale steering")
	for quality in 4:
		g.graphics.preset(quality)
		for sky in 5:
			for weather in 5:
				g.settings.time=sky
				g.settings.weather=weather
				g.graphics.apply()
				var phase=g.world.phase
				g.world.tick(.27,g.camera)
				verify(g.world.weather==weather and g.world.sun.transform.is_finite() and ((g.world.phase!=phase)==(sky==4)),"Sky combination")
				if DisplayServer.get_name()!="headless": await process_frame
	print("Smoke checks ",checks," failures ",failed)
	g.shutdown(1 if failed>0 else 0)
````

### Skybreak/game/tests/smoke.gd.uid

````text
uid://d0ujn4ftsxjfq
````

### Skybreak/game/tests/soak.gd

````gdscript
extends SceneTree

## Run a real-time gameplay soak. Defaults to one hour. Short validation runs can
## pass `-- --seconds=5`, or set SKYBREAK_SOAK_SECONDS for the same override.
const SAVE_STORE = preload("res://core/save_store.gd")
const SAVE_PATH = "user://skybreak-soak-profile.json"
class PhysicsActionRunner extends Node:
	var pending_action: Callable
	func _physics_process(_delta: float) -> void:
		if not pending_action.is_valid(): return
		var action = pending_action
		pending_action = Callable()
		action.call()
var game
var runner
var failures = 0
var checks = 0
var save_checks = 0
var baseline_memory = 0.0
var peak_memory = 0.0
var baseline_objects = 0
var peak_objects = 0
var started_ms = 0
var duration_seconds = 3600.0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("Soak check failed: " + message)

func requested_duration() -> float:
	var env_value = OS.get_environment("SKYBREAK_SOAK_SECONDS")
	if not env_value.is_empty() and env_value.is_valid_float():
		return maxf(1.0, env_value.to_float())
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			var value = arg.get_slice("=", 1)
			if value.is_valid_float():
				return maxf(1.0, value.to_float())
	return 3600.0

func clear_probe_files() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH + suffix))

func memory_mib() -> float:
	return float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0

func checkpoint_save() -> void:
	save_checks += 1
	var payload = {"sequence": save_checks, "credits": 125 + save_checks, "mission": game.mission.id}
	var wrote = SAVE_STORE.write_json(SAVE_PATH, payload, 2)
	var current = SAVE_STORE.read_json(SAVE_PATH, 2)
	check(wrote and current.found and not current.recovered, "profile probe writes and reads")
	check(int(current.data.get("sequence", -1)) == save_checks, "profile probe preserves the newest sequence")
	if save_checks > 1:
		var previous = SAVE_STORE.read_json(SAVE_PATH + ".bak", 2)
		check(previous.found and int(previous.data.get("sequence", -1)) == save_checks - 1, "profile probe retains the previous-good backup")

func sample_runtime(elapsed: float) -> void:
	var mem = memory_mib()
	var objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	if peak_memory < mem: peak_memory = mem
	if peak_objects < objects: peak_objects = objects
	check(mem > 0.0 and is_finite(mem), "memory monitor stays valid")
	check(game.flight.pos.is_finite() and game.flight.basis.is_finite(), "flight transform stays finite")
	check(game.camera.global_transform.is_finite(), "camera transform stays finite")
	check(game.mission.id >= 0 and game.mission.id <= 7, "mission state stays in range")
	print("SOAK elapsed=%.1f/%.1fs mission=%d state=%s memory=%.1fMiB objects=%d" % [elapsed, duration_seconds, game.mission.id, game.state, mem, objects])

func stress_scene(mission_id: int) -> void:
	game.start(mission_id)
	var wingman = game.squad.spawn("Wasp", 1, game.flight.pos + Vector3(-90, 15, 50))
	var hostile = game.squad.spawn("Talon", 0, game.flight.pos + Vector3(0, 35, -950))
	game.squad.issue_wingman_order("attack" if mission_id % 2 == 0 else "cover")
	game.squad.target = hostile
	game.effects.flare(game.flight.pos + Vector3.UP * 3.0, game.flight.basis)
	game.effects.explode(game.flight.pos + Vector3(30, 18, -120), "aircraft", 0.7)
	check(wingman.hp > 0.0 and hostile.hp > 0.0 and game.state == "playing", "stress scene initializes")

func run_in_physics(action: Callable) -> void:
	runner.pending_action = action
	while runner.pending_action.is_valid():
		await physics_frame

func run() -> void:
	duration_seconds = requested_duration()
	clear_probe_files()
	game = load("res://main.tscn").instantiate()
	game.testing = true
	game.settings.master = 0.0
	game.settings.gestures = false
	game.settings.mouse_aim = false
	game.pilot.path = SAVE_PATH
	root.add_child(game)
	await process_frame
	check(game.state == "menu" and is_instance_valid(game.player), "game starts at the menu")
	runner = PhysicsActionRunner.new()
	root.add_child(runner)
	await run_in_physics(Callable(self, "stress_scene").bind(0))
	baseline_memory = memory_mib()
	peak_memory = baseline_memory
	baseline_objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	peak_objects = baseline_objects
	started_ms = Time.get_ticks_msec()
	var next_sample = 10.0
	var next_save = 60.0
	var next_scene = 45.0
	var scene_index = 1
	var last_report = 0.0
	while true:
		await process_frame
		var elapsed = float(Time.get_ticks_msec() - started_ms) / 1000.0
		if elapsed >= duration_seconds: break
		if elapsed >= next_sample:
			sample_runtime(elapsed)
			next_sample += 10.0
		if elapsed >= next_save:
			checkpoint_save()
			next_save += 60.0
		if elapsed >= next_scene:
			await run_in_physics(Callable(self, "stress_scene").bind(scene_index % 8))
			scene_index += 1
			next_scene += 45.0
		if elapsed - last_report >= 300.0:
			print("SOAK progress %.1f minutes, peak memory %.1f MiB, peak objects %d" % [elapsed / 60.0, peak_memory, peak_objects])
			last_report = elapsed
	checkpoint_save()
	check(game.flight.pos.is_finite() and game.camera.global_transform.is_finite(), "final transforms stay finite")
	var final_memory = memory_mib()
	var final_objects = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	print("SOAK complete duration=%.1fs checks=%d failures=%d saves=%d memory=%.1f/%.1f/%.1fMiB objects=%d/%d/%d" % [duration_seconds, checks, failures, save_checks, baseline_memory, peak_memory, final_memory, baseline_objects, peak_objects, final_objects])
	clear_probe_files()
	game.shutdown(1 if failures > 0 else 0)
````

### Skybreak/game/tests/soak.gd.uid

````text
uid://cqmna4m234qdr
````

### Skybreak/game/tests/training.gd

````gdscript
extends SceneTree
# Send real engine key events through the full training loop. The verifier
# uses a fresh profile in memory and disables live gestures for this run.
var g
var failures=0
func _initialize(): run.call_deferred()
func check(ok, message):
	if not ok:
		failures+=1
		push_error(message)
func send_key(code, pressed):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
func send_mouse_motion(position):
	var event=InputEventMouseMotion.new()
	event.position=position
	event.global_position=position
	g.controls={"roll":0.0,"pitch":0.0}
	g.apply_mouse_aim(event.position)
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.settings.master=0
	g.settings.gestures=false
	root.add_child(g)
	g.panel.activate("brief/8")
	g.panel.activate("fly")
	for frame in 60:
		await process_frame
		if g.state=="playing": break
	check(g.state=="playing", "Flight School launch")
	var taps=[KEY_D,KEY_A,KEY_S,KEY_W,KEY_E,KEY_Q,KEY_SHIFT,KEY_CTRL,KEY_B,KEY_G,KEY_SPACE,KEY_R,KEY_F,KEY_C,KEY_BRACKETRIGHT]
	var start=Time.get_ticks_msec()
	var times=[]
	var last=Time.get_ticks_usec()
	var count=0
	var mouse_done=false
	while g.state=="playing" and Time.get_ticks_msec()-start<18000:
		await process_frame
		var stamp=Time.get_ticks_usec()
		if g.elapsed>1.0: times.append((stamp-last)/1000.)
		last=stamp
		if g.mission.stage==count+1 and count<taps.size():
			var code=taps[count]
			send_key(code,true)
			for j in 3: await physics_frame
			send_key(code,false)
			count+=1
			check(g.mission.stage==count+1,"Exercise input "+str(count))
		elif g.mission.stage==16 and count==taps.size() and not mouse_done:
			mouse_done=true
			var size=g.get_viewport().get_visible_rect().size
			g.settings.mouse_aim=true
			send_mouse_motion(size*0.5)
			g.mission.tick(0.0)
			check(g.mission.stage==16 and absf(g.controls.roll)<0.18 and absf(g.controls.pitch)<0.18,"Centered mouse does not complete the lesson")
			g.controls={"roll":0.5,"pitch":-0.25}
			g.apply_mouse_aim(Vector2(20000,20000))
			check(is_equal_approx(g.controls.roll,0.5) and is_equal_approx(g.controls.pitch,-0.25),"Out-of-bounds mouse preserves keyboard axes")
			send_mouse_motion(Vector2(20000,20000))
			g.mission.tick(0.0)
			check(g.mission.stage==16 and absf(g.controls.roll)<0.18 and absf(g.controls.pitch)<0.18,"Out-of-bounds mouse is ignored")
			send_mouse_motion(size*Vector2(0.72,0.40))
			check(g.controls.roll>0.18,"Off-center mouse steers the aircraft")
			g.mission.tick(0.016)
			check(g.mission.stage==17,"Mouse aim exercise input")
	check(g.state=="result" and g.mission.won and g.mission.stage==18,"Flight School completion")
	check(g.combat.score>=425,"Exercise score")
	print("Flight School ",g.mission.stage,"/18 | ",g.combat.score," points | failures ",failures)
	if times.size()>20:
		times.sort()
		print("Training frames, including key waits ",times.size()," median ms ",times[times.size()/2]," p95 ms ",times[int(.95*times.size())])
	g.shutdown(1 if failures else 0)
````

### Skybreak/game/tests/training.gd.uid

````text
uid://cyk3bn5hxwcxg
````

### Skybreak/game/tests/ui_control_test.gd

````gdscript
extends SceneTree

const CONTROL_SCREENS = preload("res://ui/control_screens.gd")
const PANEL_SCRIPT = preload("res://ui/panel.gd")
const MISSION_SCRIPT = preload("res://core/mission.gd")
const INPUT_SCRIPT = preload("res://core/input.gd")

class FakeCampaign extends RefCounted:
	func is_unlocked(mission_id: int) -> bool:
		return mission_id < 2
	func story_link_for(_mission_id: int) -> String:
		return ""

class FakePilot extends RefCounted:
	const HANGAR := ["Kestrel", "Wasp", "Vector", "Talon"]
	const COSTS := [0, 350, 750, 1200]
	const STATS := [[1.0, 1.0, 1.0], [0.97, 1.25, 0.94], [1.18, 1.0, 0.9], [1.0, 1.05, 1.2]]
	var data := {"xp": 80, "credits": 120, "selected": "Kestrel", "cleared": [], "scores": [], "owned": ["Kestrel"], "upgrades": {}}
	var payout := [0, 0]
	var campaign := FakeCampaign.new()
	func rank_name() -> String:
		return "Cadet"
	func level_of(_key: String) -> int:
		return 1
	func price(_key: String) -> int:
		return 25

class FakeMission extends RefCounted:
	var DATA = MISSION_SCRIPT.DATA
	var id := 0
	var won := true
	var result := "Objective complete"
	var score := 250
	func info() -> Dictionary:
		return DATA[id]
	func full_name() -> String:
		return DATA[id].name

class FakeFlight extends RefCounted:
	var hp := 100.0
	var crashed := false

class FakeCombat extends RefCounted:
	var kills := 2

class FakeInput extends RefCounted:
	var status := "offline"

class FakeSound extends RefCounted:
	func play_event(_event: String) -> void:
		pass

class FakeFleet extends RefCounted:
	func make(_kind: String, _team: int) -> Node3D:
		return Node3D.new()

class FakeGame extends Node:
	var settings: Dictionary = {}
	var pilot := FakePilot.new()
	var mission := FakeMission.new()
	var flight := FakeFlight.new()
	var combat := FakeCombat.new()
	var input := FakeInput.new()
	var sound := FakeSound.new()
	var fleet := FakeFleet.new()
	var testing := true
	var state := "menu"
	var retry_count := 0
	func _init() -> void:
		var tuning = JSON.parse_string(FileAccess.get_file_as_string("res://data/tuning.json"))
		settings = tuning.defaults.duplicate(true)
		settings.bindings = INPUT_SCRIPT.DEFAULT_BINDINGS.duplicate(true)
	func retry_sortie() -> void:
		retry_count += 1

var checks := 0
var failures := 0
var game: FakeGame
var panel

func _initialize() -> void:
	_run_and_finish.call_deferred()

func _run_and_finish() -> void:
	await run()
	await process_frame
	quit(0 if failures == 0 else 1)

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func controls_below(node: Node) -> Array[Control]:
	var result: Array[Control] = []
	for child in node.get_children():
		if child is Control:
			result.append(child)
		result.append_array(controls_below(child))
	return result

func is_inside_scroll_container(node: Node, stop_at: Node) -> bool:
	var ancestor := node.get_parent()
	while ancestor != null and ancestor != stop_at:
		if ancestor is ScrollContainer:
			return true
		ancestor = ancestor.get_parent()
	return false

func control_fits_viewport(control: Control, viewport_size: Vector2i) -> bool:
	var rect := control.get_global_rect()
	return rect.size.x > 0.0 and rect.size.y > 0.0 and rect.position.x >= -0.5 and rect.position.y >= -0.5 and rect.end.x <= float(viewport_size.x) + 0.5 and rect.end.y <= float(viewport_size.y) + 0.5

func check_page_basics(screens: Control, page: String) -> void:
	check(screens.current_page == page, "Native UI did not build page %s" % page)
	check(screens.theme != null, "Shared UI theme missing on %s" % page)
	var buttons: Array[Button] = []
	var home_preview: SubViewportContainer
	for control in controls_below(screens):
		if control is Button:
			buttons.append(control)
		if page == "home" and control is SubViewportContainer:
			home_preview = control
	check(not buttons.is_empty(), "Page %s has no native Button" % page)
	var focusable := false
	for button in buttons:
		if button.focus_mode != Control.FOCUS_NONE and button.is_visible_in_tree():
			focusable = true
	check(focusable, "Page %s has no keyboard/gamepad focus target" % page)
	if page == "home":
		check(home_preview != null, "Home screen is missing its live aircraft preview")
		if home_preview != null:
			check(home_preview.get("kind") == game.pilot.data.selected, "Home aircraft preview matches the selected airframe")
			check(home_preview.get("viewport") != null, "Home aircraft preview creates its 3D viewport")
			check(home_preview.get("model") != null, "Home aircraft preview creates the selected aircraft model")

func check_page_bounds(screens: Control, page: String, viewport_size: Vector2i) -> void:
	var visible_buttons := 0
	for control in controls_below(screens):
		if control is Button and control.is_visible_in_tree() and not is_inside_scroll_container(control, screens):
			visible_buttons += 1
			check(control_fits_viewport(control, viewport_size), "Button '%s' on %s stays inside %s viewport" % [control.text, page, viewport_size])
	check(visible_buttons > 0, "Page %s has a representative unclipped action at %s" % [page, viewport_size])

func count_locked_missions(screens: Control) -> int:
	var locked_count := 0
	for control in controls_below(screens):
		if control is Button and control.text.contains("LOCKED"):
			locked_count += 1
			check(control.disabled, "Locked campaign mission is presented as disabled")
	return locked_count

func run() -> void:
	game = FakeGame.new()
	root.add_child(game)
	var layout_viewport := SubViewport.new()
	layout_viewport.size = Vector2i(1600, 900)
	layout_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(layout_viewport)
	panel = PANEL_SCRIPT.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_viewport.add_child(panel)
	panel.game = game
	panel.setup(game)
	var screens = panel.control_screens
	var expected_pages: Array[String] = ["splash", "home", "campaign", "briefing", "loadout", "hangar", "loading", "pause", "quit", "result", "settings", "credits", "help", "bindings", "bindings_keyboard", "bindings_gamepad", "bindings_system"]
	for page in expected_pages:
		check(screens.owns_page(page), "Native Control layer does not own %s" % page)
	for page in ["home", "campaign", "briefing", "pause", "quit", "result", "settings", "credits"]:
		panel.show_page(page)
		for i in 2:
			await process_frame
		check_page_basics(screens, page)
	var viewport_sizes: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 1000), Vector2i(2560, 1080), Vector2i(3840, 2160)]
	for viewport_size in viewport_sizes:
		layout_viewport.size = viewport_size
		for i in 2:
			await process_frame
		check(layout_viewport.size == viewport_size, "Offscreen viewport applies requested size %s (got %s)" % [viewport_size, layout_viewport.size])
		check(panel.get_rect().size.is_equal_approx(Vector2(viewport_size)), "UI overlay fills %s root viewport" % viewport_size)
		for page in expected_pages:
			panel.show_page(page)
			for i in 2:
				await process_frame
			check_page_bounds(screens, page, viewport_size)
	game.settings.ui_scale = 1.3
	screens._apply_ui_scale()
	check(is_equal_approx(screens.theme.default_base_scale, 1.3), "UI scale preference did not reach the shared theme")
	check(screens.scale == Vector2.ONE, "UI scaling changed the full-screen overlay transform")
	game.settings.bindings = {"system_keys": {"fullscreen": KEY_F12}, "system_pad": {"pause": 9}}
	var keyboard_prompt: String = screens._prompt_text("KEYBOARD")
	var gamepad_prompt: String = screens._prompt_text("GAMEPAD")
	check(keyboard_prompt.contains("F12 FULLSCREEN"), "Keyboard prompt follows the active fullscreen binding")
	check(gamepad_prompt.contains("LB PAUSE"), "Gamepad prompt follows the active pause binding")
	screens._input(InputEventJoypadButton.new())
	check(screens.input_device == "GAMEPAD", "Gamepad activity changes the visible prompt device")
	screens._input(InputEventMouseMotion.new())
	check(screens.input_device == "MOUSE", "Mouse activity changes the visible prompt device")
	panel.show_page("campaign")
	for i in 2:
		await process_frame
	var locked_count := count_locked_missions(screens)
	check(locked_count == 4, "Campaign list identifies all locked missions")
	panel.activate("retry")
	check(game.retry_count == 1, "Fly Again retry action did not reach the game flow")
	print("UI Control checks %d failures %d" % [checks, failures])
	panel.show_page("")
	var focused_control := layout_viewport.gui_get_focus_owner()
	if focused_control != null:
		focused_control.release_focus()
	focused_control = null
	for i in 2:
		await process_frame
	screens.theme = null
	panel.free()
	game.free()
	layout_viewport.free()
	panel = null
	game = null
	screens = null
	layout_viewport = null
	for i in 3:
		await process_frame
````

### Skybreak/game/tests/ui_control_test.gd.uid

````text
uid://oigeqhwc45na
````

### Skybreak/game/tests/visual.gd

````gdscript
extends SceneTree
var g
func _initialize(): run.call_deferred()
func snap(tag,frames=16):
	for i in frames: await process_frame
	await RenderingServer.frame_post_draw
	var img=root.get_texture().get_image()
	img.save_png("user://"+tag+".png")
	print(tag,"  ",img.get_size(),"  FPS ",Engine.get_frames_per_second())
func run():
	g=load("res://main.tscn").instantiate()
	g.testing=true
	g.tuning.defaults.master=0
	g.settings.master=0
	root.add_child(g)
	await snap("sky_home",40)
	g.panel.activate("campaign")
	await snap("sky_missions",21)
	g.panel.activate("brief/0")
	await snap("sky_brief",20)
	g.panel.activate("fly")
	await snap("sky_flight",55)
	g.squad.cycle()
	await snap("sky_target",75)
	g.hud.map_open=true
	await snap("sky_map",5)
	g.hud.reset()
	g.pause_game()
	g.panel.activate("settings")
	await snap("sky_settings",20)
	g.panel.activate("section/1")
	await snap("sky_controls")
	g.resume_game()
	g.start(4)
	await snap("sky_gates",36)
	g.start(7)
	g.camera_mode=1
	await snap("sky_cockpit",30)
	g.finish(true,"Sortie ended by pilot")
	await snap("sky_done",21)
	g.home()
	g.panel.activate("help")
	await snap("sky_help",24)
	g.panel.activate("hangar")
	await snap("sky_hangar",24)
	g.shutdown()
````

### Skybreak/game/tests/visual.gd.uid

````text
uid://cnj2xql1ybdfb
````

### Skybreak/game/tests/wingman_command_test.gd

````gdscript
extends SceneTree

var game
var checks=0
var failures=0

func _initialize(): run.call_deferred()

func check(value,label):
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func send_key(code):
	var event=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=true
	game._input(event)

func send_pad(button_id):
	var event=InputEventJoypadButton.new()
	event.button_index=button_id
	event.pressed=true
	game._input(event)

func run():
	game=load("res://main.tscn").instantiate()
	game.testing=true
	game.settings.master=0.0
	root.add_child(game)
	await process_frame
	game.start(0)
	var wingman={}
	for unit in game.squad.units:
		if unit.team==1 and unit.role=="fighter": wingman=unit
	check(not wingman.is_empty() and game.squad.has_wingmen(),"Campaign mission with Kite exposes a commandable wingman")
	check(wingman.get("command","")=="attack","Wingman starts in the default attack order")
	send_key(KEY_F6)
	check(game.squad.wingman_order=="cover" and wingman.command=="cover","Keyboard changes the wingman order to cover")
	send_pad(JOY_BUTTON_LEFT_STICK)
	check(game.squad.wingman_order=="attack" and wingman.command=="attack","Gamepad changes the wingman order back to attack")
	game.start(1)
	check(not game.squad.has_wingmen(),"Mission without an active wingman reports no available wingman")
	send_key(KEY_F6)
	check(game.squad.wingman_order=="attack" and game.notice=="No wingman available","Order request without a wingman is safe and reported")
	print("Wingman command checks complete, checks = ",checks,", failures = ",failures)
	game.squad.reset()
	game.queue_free()
	for _i in 5: await process_frame
	quit(failures)
````

### Skybreak/game/tests/wingman_command_test.gd.uid

````text
uid://dblefq7jj38vi
````

### Skybreak/Play Skybreak.cmd

````bat
@echo off
cd /d "%~dp0"
if not exist "build\Skybreak.exe" (
  echo Run tools\build.ps1 to create the game first.
  pause
  exit /b 1
)
start "Skybreak" "build\Skybreak.exe"
````

### Skybreak/tools/build.ps1

````powershell
# Build Skybreak using the Windows Standard editor and its matching release template.
param([switch]$Check)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$local = Join-Path $root '.tools'
$game = Join-Path $root 'game'
$output = Join-Path $root 'build'
$editor = Join-Path $local 'godot.exe'
$template = Join-Path $local 'templates/windows_release_x86_64.exe'
$exe = Join-Path $output 'Skybreak.exe'
New-Item -ItemType Directory -Path $local,$output -Force | Out-Null
function Test-SkybreakFile([string]$File, [string]$Expected) {
    if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "Missing $File. See the setup steps in README.md." }
    if ((Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash -ne $Expected) { throw "Unexpected version of $File. Use Godot 4.8 stable Standard for Windows x64." }
}
Test-SkybreakFile $editor '8C7728414C31641C0CE9411DC0E00F2F06915890D7FBF94E63B6592379EE491C'
Test-SkybreakFile $template '582330ED96D4981BC408E6DB5CF2C46033C5E46C43254F229A6AB1EE1711F9EB'
function Invoke-SkybreakGodot([string]$Name, [string[]]$Options) {
    $log = Join-Path $local ($Name + '.log')
    $err = Join-Path $local ($Name + '.err')
    Write-Host "Running $Name. Log at $log"
    # The editor binary supports headless export on every supported Windows build.
    # Prefer it here because some Windows hosts reject the console-subsystem copy
    # with CreateProcess error 193 even though the editor binary runs normally.
    Remove-Item -LiteralPath $log,$err -Force -ErrorAction SilentlyContinue
    $arguments = @('--headless','--path','game') + $Options
    $argument_string = ($arguments | ForEach-Object { if ($_ -match '[\s]') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $process = Start-Process -FilePath $editor -ArgumentList $argument_string -WorkingDirectory $root -Wait -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
    $combined = @((Get-Content -LiteralPath $log -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $err -ErrorAction SilentlyContinue))
    if ($process.ExitCode -ne 0 -or ($combined -match 'ERROR:|Parse Error|SCRIPT ERROR')) {
        Get-Content -LiteralPath $log -Tail 30
        Get-Content -LiteralPath $err -Tail 30
        throw "Godot $Name failed. Review $log"
    }
}
Invoke-SkybreakGodot 'import' @('--editor','--import')
Invoke-SkybreakGodot 'export' @('--export-release','Windows Desktop',$exe)
if (-not (Test-Path -LiteralPath $exe)) { throw 'Export did not create the executable.' }
if ($Check) {
    $result = Join-Path $local 'export-self-test.log'
    $errors = Join-Path $local 'export-self-test.err'
    Remove-Item -LiteralPath $result,$errors -Force -ErrorAction SilentlyContinue
    $app = Start-Process -FilePath $exe -ArgumentList '-- --self-test' -WorkingDirectory $root -Wait -WindowStyle Hidden -PassThru -RedirectStandardOutput $result -RedirectStandardError $errors
    $combined = @((Get-Content -LiteralPath $result -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $errors -ErrorAction SilentlyContinue))
    if ($app.ExitCode -ne 0 -or -not ($combined -match 'Skybreak self-test PASS') -or ($combined -match 'ERROR:|SCRIPT ERROR|Parse Error')) {
        Get-Content -LiteralPath $result -Tail 40 -ErrorAction SilentlyContinue
        Get-Content -LiteralPath $errors -Tail 40 -ErrorAction SilentlyContinue
        throw "Self-test failed. Review $result"
    }
    Get-Content -LiteralPath $result -Tail 4
}
Write-Output "Ready at $exe"
````

### Skybreak/tools/package.py

````python
"""Create a portable source listing and Windows ZIP with an integrity manifest."""
from __future__ import annotations

from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
LISTING = ROOT / 'docs/Source.md'
OUTPUT = ROOT / 'build/Skybreak-Windows.zip'
START = ['README.md', 'LICENSE.txt', 'requirements.txt', 'Play Skybreak.cmd', 'Fly with hands.cmd',
         'build/Skybreak.exe', '.gitignore']
LANGUAGES = {'.gd': 'gdscript', '.gdshader': 'glsl', '.godot': 'ini', '.cfg': 'ini',
             '.tscn': 'ini', '.py': 'python', '.ps1': 'powershell', '.cmd': 'bat',
             '.json': 'json', '.svg': 'xml', '.import': 'ini', '.uid': 'text', '.nsi': 'nsis'}
GROUPS = ['Hands', 'Client', 'Flight', 'Aircraft', 'Archipelago', 'Combat', 'Squadrons',
          'Interface', 'Missions and progression', 'Sound', 'Rendering', 'Release and tests']


def files():
    items = [ROOT / p for p in START]
    for folder in ['game', 'gesture', 'tools', 'docs']:
        for file in sorted((ROOT / folder).rglob('*')):
            if any(p.startswith('.') or p == '__pycache__' for p in file.relative_to(ROOT).parts):
                continue
            if not file.is_file() or file.suffix in {'.log', '.pyc', '.tmp', '.download'}:
                continue
            if file != LISTING:
                items.append(file)
    return items


def group(path):
    rel = path.relative_to(ROOT).as_posix()
    if rel.startswith('gesture/') or path.name in ('requirements.txt', 'setup_tracker.ps1'):
        return 1
    for pattern, index in [('ui/post.', 11), ('art/check_combat.', 6), ('world/', 5),
                           ('art/', 4), ('fonts/', 8), ('ui/', 8), ('audio/', 10),
                           ('flight_test.', 3), ('profile_test.', 9), ('mission_test.', 9),
                           ('/core/flight.', 3), ('/core/input.', 2), ('/core/combat.', 6),
                           ('/core/effects.', 6), ('/core/squad.', 7), ('/core/sound.', 10),
                           ('/core/graphics.', 11), ('/core/profile.', 9), ('/core/mission.', 9),
                           ('tools/audio.py', 10), ('game/data/', 2), ('game/main.', 2),
                           ('game/project.godot', 2), ('game/icon.svg', 8)]:
        if pattern in rel:
            return index
    return 12


def make_listing(items):
    code = [p for p in items if p.suffix in LANGUAGES or p.name in ('requirements.txt', '.gitignore')]
    fence = chr(96) * 4
    with LISTING.open('w', encoding='utf-8', newline='\n') as book:
        book.write('# Skybreak • Complete source by work package\n\n')
        book.write('Paths start at the extracted Skybreak project root. Each listing contains one whole file. ')
        book.write('The project includes the binaries, media and licenses listed in [Assets](Assets.md). ')
        book.write('For setup and controls see the [Windows guide](../README.md).\n')
        for n, name in enumerate(GROUPS, 1):
            book.write(f'\n## WP{n} • {name}\n')
            for path in sorted(p for p in code if group(p) == n):
                relative = path.relative_to(ROOT).as_posix()
                lang = LANGUAGES.get(path.suffix, 'text')
                source = path.read_text(encoding='utf-8-sig')
                assert fence not in source
                book.write(f'\n### Skybreak/{relative}\n\n{fence}{lang}\n')
                book.write(source if source.endswith('\n') else source + '\n')
                book.write(fence + '\n')
    print(len(code), 'complete text files in', LISTING.name)


def package():
    items = files()
    make_listing(items)
    items.append(LISTING)
    manifest = []
    with ZipFile(OUTPUT, 'w', compression=ZIP_DEFLATED, compresslevel=6) as archive:
        for item in items:
            relative = item.relative_to(ROOT).as_posix()
            data = item.read_bytes()
            manifest.append(f'{sha256(data).hexdigest()}  {relative}\n')
            archive.writestr('Skybreak/' + relative, data)
        archive.writestr('Skybreak/SHA256SUMS.txt', ''.join(manifest))
    with ZipFile(OUTPUT) as archive:
        assert len(archive.namelist()) == len(set(archive.namelist())) == len(items) + 1
        for line in manifest:
            expected, name = line.rstrip().split('  ', 1)
            if sha256(archive.read('Skybreak/' + name)).hexdigest() != expected:
                raise ValueError(name)
    print('Verified', len(items), 'files in', OUTPUT.name, OUTPUT.stat().st_size, 'bytes')


if __name__ == '__main__':
    package()
````

### Skybreak/tools/SkybreakInstaller.nsi

````nsis
Unicode true
RequestExecutionLevel user

!include "MUI2.nsh"
!define MUI_ICON "..\game\icon.ico"
!define MUI_UNICON "..\game\icon.ico"
!define PRODUCT_NAME "Skybreak"
!define PRODUCT_VERSION "1.2.1"
!define PRODUCT_KEY "Software\Skybreak"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Skybreak"

Name "${PRODUCT_NAME} ${PRODUCT_VERSION}"
OutFile "..\build\Skybreak-Setup.exe"
VIProductVersion "1.2.1.0"
VIAddVersionKey "ProductName" "${PRODUCT_NAME}"
VIAddVersionKey "ProductVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileVersion" "1.2.1.0"
VIAddVersionKey "FileDescription" "Skybreak Windows Installer"
VIAddVersionKey "LegalCopyright" "Project originals all rights reserved. See LICENSE.txt."
InstallDir "$LOCALAPPDATA\Programs\Skybreak"
InstallDirRegKey HKCU "${PRODUCT_KEY}" "InstallDir"
ShowInstDetails show
ShowUnInstDetails show
SetCompressor /SOLID lzma
SetDatablockOptimize on

!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\Skybreak.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Launch Skybreak"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Section "Skybreak" SEC_GAME
  SectionIn RO
  SetOutPath "$INSTDIR"
  File "..\build\Skybreak.exe"
  File "..\docs\Installed-Guide.txt"
  File "..\LICENSE.txt"

  CreateDirectory "$INSTDIR\docs"
  SetOutPath "$INSTDIR\docs"
  File "..\docs\Third-Party-Notices.txt"
  File "..\docs\Godot-LICENSE.txt"
  File "..\docs\Godot-COPYRIGHT.txt"
  File "..\game\fonts\Barlow-OFL.txt"
  File "..\game\fonts\Body-OFL.txt"
  File "..\game\fonts\Mono-OFL.txt"

  CreateDirectory "$SMPROGRAMS\Skybreak"
  CreateShortcut "$SMPROGRAMS\Skybreak\Skybreak.lnk" "$INSTDIR\Skybreak.exe" "" "$INSTDIR\Skybreak.exe" 0
  CreateShortcut "$SMPROGRAMS\Skybreak\Getting started.lnk" "$INSTDIR\Installed-Guide.txt"
  CreateShortcut "$SMPROGRAMS\Skybreak\Uninstall Skybreak.lnk" "$INSTDIR\Uninstall.exe"

  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${PRODUCT_KEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "Skybreak"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${PRODUCT_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Skybreak project"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
SectionEnd

Section "Uninstall"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
  DeleteRegKey HKCU "${PRODUCT_KEY}"
  Delete "$SMPROGRAMS\Skybreak\Skybreak.lnk"
  Delete "$SMPROGRAMS\Skybreak\Getting started.lnk"
  Delete "$SMPROGRAMS\Skybreak\Uninstall Skybreak.lnk"
  RMDir "$SMPROGRAMS\Skybreak"
  Delete "$INSTDIR\docs\Third-Party-Notices.txt"
  Delete "$INSTDIR\docs\Godot-LICENSE.txt"
  Delete "$INSTDIR\docs\Godot-COPYRIGHT.txt"
  Delete "$INSTDIR\docs\Barlow-OFL.txt"
  Delete "$INSTDIR\docs\Body-OFL.txt"
  Delete "$INSTDIR\docs\Mono-OFL.txt"
  RMDir "$INSTDIR\docs"
  Delete "$INSTDIR\Installed-Guide.txt"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\Skybreak.exe"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
````

### Skybreak/tools/verify.ps1

````powershell
# No physical camera or interactive gameplay is required for this suite.
param([switch]$Graphics)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$python = Join-Path $root '.venv/Scripts/python.exe'
$editor = Join-Path $root '.tools/godot.exe'
Push-Location -LiteralPath $root
try {
    & $python -m unittest discover -s gesture -v
    if ($LASTEXITCODE -ne 0) { throw 'Gesture unit tests failed.' }
    function Invoke-FlightTest([string]$File, [switch]$Render) {
        $log = Join-Path $root ('.tools/test-' + [IO.Path]::GetFileNameWithoutExtension($File) + '.log')
        $err = $log + '.err'
        $options = '--headless'
        if ($Render) { $options = '--audio-driver Dummy' }
        $process = Start-Process -FilePath $editor -ArgumentList "$options --path game --script res://$File" -WorkingDirectory $root -Wait -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
        $combined = @((Get-Content -LiteralPath $log -ErrorAction SilentlyContinue),(Get-Content -LiteralPath $err -ErrorAction SilentlyContinue))
        if ($process.ExitCode -ne 0 -or ($combined -match 'ERROR:|SCRIPT ERROR|Parse Error')) {
            Get-Content -LiteralPath $log -Tail 24
            Get-Content -LiteralPath $err -Tail 24
            throw "Failed $File"
        }
        Write-Host $File (Get-Content -LiteralPath $log -Tail 1)
    }
    foreach ($case in @('tests/flight_test.gd','tests/input_test.gd','tests/wingman_command_test.gd','tests/graphics_test.gd','tests/profile_test.gd','tests/save_store_test.gd','tests/campaign_test.gd','tests/mission_test.gd','tests/ui_control_test.gd','tests/hud_control_test.gd','tests/airframe_damage_test.gd','art/fleet_test.gd','art/check_combat.gd','audio/test_audio.gd','tests/smoke.gd','tests/training.gd')) {
        Invoke-FlightTest $case
    }
    if ($Graphics) { Invoke-FlightTest 'tests/smoke.gd' -Render }
    $sender = Start-Process -FilePath $python -ArgumentList @('gesture/server.py','--demo','--no-window','--seconds','23') -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput '.tools/demo.txt' -RedirectStandardError '.tools/demo.err'
    # Keep the native process handle alive until Windows PowerShell reads the exit code.
    $null = $sender.Handle
    Invoke-FlightTest 'tests/link_test.gd'
    $sender.WaitForExit()
    if ($sender.ExitCode -ne 0) { throw 'Demo failed. Check .tools/demo.err.' }
    Write-Host 'Skybreak checks passed.'
} finally {
    Pop-Location
}
````
