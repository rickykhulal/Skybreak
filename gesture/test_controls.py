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
