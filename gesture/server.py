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
