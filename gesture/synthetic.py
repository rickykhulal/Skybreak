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
