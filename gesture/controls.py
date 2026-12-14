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
