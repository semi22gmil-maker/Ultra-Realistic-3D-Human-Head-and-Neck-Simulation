#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""محرك الرسوم المتحركة للفيديو التقني التفاعلي."""
import math
import os
import numpy as np
try:
    import trimesh
except ImportError:  # غير مطلوب للمشاهد الجديدة
    trimesh = None
from PIL import Image, ImageDraw, ImageFilter, ImageFont
import arabic_reshaper
from bidi.algorithm import get_display

W, H = 1920, 1080
FPS = 30
FONT_DIR = os.environ.get("FONT_DIR", os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts"))
MODEL = os.environ.get("HEAD_MODEL", os.path.join(os.path.dirname(os.path.abspath(__file__)), "head.glb"))

NAVY = (10, 20, 40)
NAVY2 = (14, 28, 52)
CYAN = (0, 229, 255)
BLUE = (46, 107, 255)
WHITE = (255, 255, 255)
GRAY = (165, 180, 200)
DIM = (110, 128, 150)
RED = (255, 90, 90)
GREEN = (90, 230, 160)
AMBER = (255, 190, 90)

_fonts = {}


def font(size, bold=True):
    key = (size, bold)
    if key not in _fonts:
        p = os.path.join(FONT_DIR, "Amiri-Bold.ttf" if bold else "Amiri-Regular.ttf")
        _fonts[key] = ImageFont.truetype(p, size)
    return _fonts[key]


def ar(s):
    return get_display(arabic_reshaper.reshape(s))


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease(x):
    x = clamp(x)
    return 1 - (1 - x) ** 3


def ease_io(x):
    x = clamp(x)
    return 3 * x * x - 2 * x * x * x


def lerp(a, b, t):
    return a + (b - a) * t


def seg(t, a, b):
    """تقدم 0..1 بين زمنين."""
    if b <= a:
        return 1.0 if t >= b else 0.0
    return clamp((t - a) / (b - a))


def make_bg(top=(8, 16, 32), bottom=(3, 8, 18), grid=True, grid_step=96, grid_col=(20, 36, 60)):
    y = np.linspace(0, 1, H, dtype=np.float32)[:, None, None]
    arr = np.array(top, dtype=np.float32)[None, None, :] * (1 - y) + \
        np.array(bottom, dtype=np.float32)[None, None, :] * y
    arr = np.repeat(arr, W, axis=1)
    img = Image.fromarray(arr.astype(np.uint8))
    if grid:
        d = ImageDraw.Draw(img)
        for x in range(0, W, grid_step):
            d.line([(x, 0), (x, H)], fill=grid_col, width=1)
        for yy in range(0, H, grid_step):
            d.line([(0, yy), (W, yy)], fill=grid_col, width=1)
    # vignette
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx, cy = W / 2, H / 2
    r = np.sqrt(((xx - cx) / (W * 0.62)) ** 2 + ((yy - cy) / (H * 0.62)) ** 2)
    v = np.clip(1.15 - 0.55 * r ** 2, 0.35, 1.0)
    a = np.asarray(img).astype(np.float32) * v[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


class Canvas:
    def __init__(self, bg=None):
        self.im = bg.copy() if bg is not None else Image.new("RGB", (W, H), NAVY)
        self.d = ImageDraw.Draw(self.im)
        self._glow = Image.new("L", (W // 4, H // 4), 0)
        self._gd = ImageDraw.Draw(self._glow)

    # ---- primitives -------------------------------------------------
    def text(self, xy, s, size=54, fill=WHITE, anchor="mm", bold=True):
        if s:
            self.d.text(xy, ar(s), font=font(size, bold), fill=fill, anchor=anchor)

    def text_raw(self, xy, s, size=54, fill=WHITE, anchor="lm", bold=False):
        self.d.text(xy, s, font=font(size, bold), fill=fill, anchor=anchor)

    def rect(self, box, outline=None, fill=None, width=2, radius=14):
        self.d.rounded_rectangle(box, radius=radius, outline=outline, fill=fill, width=width)

    def line(self, pts, fill=CYAN, width=2):
        if len(pts) > 1:
            self.d.line(pts, fill=fill, width=width, joint="curve")

    def circle(self, xy, r, fill=None, outline=None, width=2):
        self.d.ellipse([xy[0] - r, xy[1] - r, xy[0] + r, xy[1] + r],
                       fill=fill, outline=outline, width=width)

    def poly(self, pts, fill=None, outline=None):
        self.d.polygon(pts, fill=fill, outline=outline)

    # ---- glow -------------------------------------------------------
    def gdot(self, xy, r, inten=255):
        x, y = xy[0] / 4, xy[1] / 4
        rr = max(1, r / 4)
        self._gd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=int(inten))

    def gline(self, pts, width=3, inten=200):
        self._gd.line([(p[0] / 4, p[1] / 4) for p in pts], fill=int(inten),
                      width=max(1, width // 4))

    def flush(self, color=CYAN, radius=7, gain=1.0):
        g = self._glow.filter(ImageFilter.GaussianBlur(radius)).resize((W, H), Image.BICUBIC)
        m = (np.asarray(g).astype(np.float32) / 255.0)[..., None] * gain
        arr = np.asarray(self.im).astype(np.float32)
        arr = arr + m * np.array(color, dtype=np.float32)[None, None, :]
        self.im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
        self.d = ImageDraw.Draw(self.im)
        self._glow = Image.new("L", (W // 4, H // 4), 0)
        self._gd = ImageDraw.Draw(self._glow)

    # ---- composite helpers -----------------------------------------
    def panel(self, box, title=None, accent=CYAN, fill=(12, 26, 48), alpha=255):
        self.rect(box, outline=accent, fill=fill, width=2, radius=16)
        if title:
            x0, y0, x1, y1 = box
            self.text(((x0 + x1) / 2, y0 + 34), title, 46, accent)

    def tag(self, s, color=CYAN, xy=(60, 60)):
        """بطاقة صغيرة أعلى اليسار."""
        f = font(40, True)
        w = self.d.textlength(ar(s), font=f)
        box = (xy[0], xy[1], xy[0] + w + 40, xy[1] + 52)
        self.rect(box, outline=color, fill=(10, 22, 42), width=2, radius=10)
        self.text((xy[0] + 20 + w / 2, xy[1] + 26), s, 40, color)

    def chapter(self, num, s):
        """عنوان المشهد أعلى اليمين."""
        self.text((W - 60, 56), s, 44, GRAY, anchor="rm")
        self.text_raw((W - 60, 96), f"{num:02d}", 40, CYAN, anchor="rm", bold=True)

    def arrow(self, p0, p1, color=CYAN, width=3, head=16, glow=False):
        self.line([p0, p1], color, width)
        ang = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
        a1 = ang + math.radians(150)
        a2 = ang - math.radians(150)
        pts = [p1,
               (p1[0] + head * math.cos(a1), p1[1] + head * math.sin(a1)),
               (p1[0] + head * math.cos(a2), p1[1] + head * math.sin(a2))]
        self.poly(pts, fill=color)
        if glow:
            self.gline([p0, p1], width + 2, 160)


# ----------------------------------------------------------------------
# النموذج ثلاثي الأبعاد
# ----------------------------------------------------------------------
class Head3D:
    def __init__(self, path=MODEL):
        sc = trimesh.load(path)
        g = sc.to_geometry() if hasattr(sc, "to_geometry") else sc.dump(concatenate=True)
        v = np.array(g.vertices, dtype=np.float64)
        f = np.array(g.faces)
        v -= v.mean(0)
        self.scale = 1.0 / np.abs(v).max()
        self.v = v
        e = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
        e = np.unique(np.sort(e, axis=1), axis=0)
        self.e = e[::3]
        self.nv = len(self.v)
        self.ne = len(self.e)
        # نقاط مرجعية (تقريبية) على النموذج: عينان/أنف/ذقن
        self.landmarks = {}

    def project(self, yaw=0.0, pitch=0.0, roll=0.0, dist=3.4, fov=1.35, cy=None, cx=None):
        cyw, syw = math.cos(yaw), math.sin(yaw)
        cpt, spt = math.cos(pitch), math.sin(pitch)
        crl, srl = math.cos(roll), math.sin(roll)
        Ry = np.array([[cyw, 0, syw], [0, 1, 0], [-syw, 0, cyw]])
        Rx = np.array([[1, 0, 0], [0, cpt, -spt], [0, spt, cpt]])
        Rz = np.array([[crl, -srl, 0], [srl, crl, 0], [0, 0, 1]])
        R = Rz @ Rx @ Ry
        p = (self.v * self.scale) @ R.T
        z = p[:, 2] + dist
        z = np.maximum(z, 0.05)
        f = fov * H
        ycen = H * 0.5 if cy is None else cy
        xcen = W / 2 if cx is None else cx
        x = xcen + f * p[:, 0] / z
        y = ycen - f * p[:, 1] / z
        return np.stack([x, y], axis=1), z

    def draw(self, cv, yaw=0.0, pitch=0.0, roll=0.0, dist=4.6, alpha=1.0,
             pts=True, edges=True, color=CYAN, size=1.5, glow_gain=0.55, cy=None, cx=None):
        xy, z = self.project(yaw, pitch, roll, dist, cy=cy, cx=cx)
        if edges:
            step = 2
            e = self.e[::step]
            dim = (int(color[0] * 0.42), int(color[1] * 0.42), int(color[2] * 0.42))
            for a, b in e:
                cv.line([tuple(xy[a]), tuple(xy[b])], dim, 1)
        if pts:
            step = 2
            pts_list = [(float(xy[i, 0]), float(xy[i, 1])) for i in range(0, self.nv, step)]
            cv._gd.point([(p[0] / 4, p[1] / 4) for p in pts_list], fill=190)
            cv.d.point(pts_list, fill=(int(color[0] * 0.75), int(color[1] * 0.85),
                                       int(color[2] * 0.9)))
        cv.flush(color, 6, glow_gain * alpha)
        return xy, z


def blend(a, b, t):
    """مزج صورتين."""
    if t <= 0:
        return a
    if t >= 1:
        return b
    return Image.blend(a, b, t)
