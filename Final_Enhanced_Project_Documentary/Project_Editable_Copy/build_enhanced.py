#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
UltraRealistic — النسخة المُطوّرة (Final Enhanced)
يحافظ على مشاهد الفيلم الأصلي كما هي (ملفات MP4 المُصيَّرة سابقًا) ويُضيف أربعة
مشاهد جديدة مبنية على مواد حقيقية من Google Drive:
  1) التطبيق الفعلي على الهاتف (تسجيل شاشة حقيقي داخل إطار هاتف)
  2) المكونات الإلكترونية الفعلية (صور حقيقية + تسميات)
  3) الكرسي المتحرك (صور حقيقية + حركة كاميرا خفيفة)
  4) التشغيل الفعلي (فيديو الكرسي + شاشة مقسومة مع تسجيل التطبيق)

التشغيل:  /tmp/pdfenv/bin/python build_enhanced.py [--only 7,8,9,10]
"""
import os
import subprocess
import sys
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import engine as E
from engine import (W, H, CYAN, BLUE, WHITE, GRAY, DIM, GREEN, AMBER, Canvas,
                    clamp, ease, ease_io, lerp, seg, font, ar)

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.environ.get("RAW_DIR", os.path.join(HERE, "raw"))
ASSETS = os.path.join(HERE, "assets")
VO = os.path.join(HERE, "vo")
OUT = os.path.join(HERE, "out")
TMP = os.path.join(HERE, "_tmp")
ORIG_TMP = os.environ.get(
    "ORIG_TMP", os.path.join(HERE, "original_scenes"))
FF = open("/tmp/ffpath").read().strip() if os.path.exists("/tmp/ffpath") else "ffmpeg"
FPS = 30
FADE = 0.6
XF = 0.7
MUSIC_VOL = 0.055
WHOOSH_VOL = 0.10

# ---------------------------------------------------------------- مواد
APP_VIDEO = os.path.join(RAW, "YouCut_٢٠٢٦١٢١٤_١٢١٨٥٦٤٣٤.mp4")   # تسجيل التطبيق
CHAIR_VIDEO = os.path.join(RAW, "YouCut_٢٠٢٦١٢١٤_١٧٣٠٠١٠٠٩.mp4")  # تشغيل الكرسي

PHOTO_WIDE = os.path.join(ASSETS, "chair_chassis_wide.jpg")
PHOTO_FRONT = os.path.join(ASSETS, "chair_electronics_front.jpg")
PHOTO_SIDE = os.path.join(ASSETS, "chair_chassis_side.jpg")
PHOTO_CHAIR = os.path.join(ASSETS, "chair_side_clean.jpg")
PHOTO_SEAT = os.path.join(ASSETS, "chair_seat_clean.jpg")
PHOTO_PANEL = os.path.join(ASSETS, "chair_panel_clean.jpg")
APP_STILL = os.path.join(ASSETS, "app_screen_still.jpg")

# ---------------------------------------------------------------- المشاهد الأصلية
# (الاسم، المسار، المدة) — تُستخدم كما هي دون إعادة تصيير
ORIGINAL = [
    ("01_INTRO", "00_SCENE_01_INTRO.mp4", 38.0),
    ("02_PROBLEM", "01_SCENE_02_PROBLEM.mp4", 37.0),
    ("03_ARCH", "02_SCENE_03_ARCHITECTURE.mp4", 61.0),
    ("04_EYE", "03_SCENE_04_EYE_TRACKING.mp4", 60.0),
    ("05_HEAD", "04_SCENE_05_HEAD_TRACKING.mp4", 48.0),
    ("06_SIM", "05_SCENE_06_3D_SIMULATION.mp4", 58.0),
]

# ---------------------------------------------------------------- نصوص التعليق
VO_TEXT = {
    "VO_APP.mp3": [
        "ننتقل الآن من المحاكاة إلى التطبيق الفعلي على الهاتف.",
        "يعرض التطبيق النموذج ثلاثي الأبعاد، وتظهر بجانبه معاينة الكاميرا مع تتبع الوجه والعين.",
        "وفي أعلى الشاشة تظهر حالة الاتصال بوحدة التحكم، مع عنوان الشبكة والمنافذ المستخدمة.",
        "أما شريط الأوامر في أسفل الشاشة، فيُظهر كل أمر في لحظة إرساله: التقدّم، والارتداد، والانعطاف، والتوقف.",
        "وبهذا تتحول إشارات المستخدم إلى أوامر فعلية تُرسل إلى وحدة التحكم.",
    ],
    "VO_ELEC2.mp3": [
        "وهذه صور حقيقية للمكونات داخل الكرسي.",
        "درايفر المحركات L298N، وخلايا ليثيوم من نوع 18650 بجهد 3.7 فولت.",
        "ولوحة ESP32 التي تُولّد إشارات التحكم وترسلها إلى المحركات.",
        "وكل توصيلات الطاقة والإشارة تظهر هنا كما هي في النموذج المُجمّع.",
    ],
    "VO_CHAIR2.mp3": [
        "يمثّل الكرسي المتحرك الجانب التطبيقي من المشروع.",
        "هيكل خفيف، ومقعد، وعجلات، ولوحة تحكم تحمل زر الطوارئ.",
        "وفوقه وحدة الإلكترونيات التي تربط التطبيق بالمحركات.",
    ],
    "VO_OP2.mp3": [
        "وهنا ننتقل إلى التجربة العملية.",
        "يظهر التسجيل الكرسي أثناء التشغيل الفعلي على الأرض.",
        "يتقدّم ويرتدّ وينعطف، ثم يتوقف قرب المستخدم.",
        "ولربط الصورة بالأمر، نعرض التسجيلين معًا: ما يراه المستخدم في التطبيق، وما يحدث على الأرض.",
        "وبهذا يكتمل المسار، من إشارة المستخدم، إلى الأمر، إلى حركة الكرسي.",
    ],
}


# ================================================================ أدوات
def mp3_dur(path):
    r = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-ac", "1",
                        "-ar", "48000", "-"], capture_output=True)
    return len(r.stdout) / 4 / 48000.0


def decode_vo(path):
    r = subprocess.run([FF, "-v", "error", "-i", path, "-f", "f32le", "-ac", "1",
                        "-ar", "48000", "-"], capture_output=True)
    return np.frombuffer(r.stdout, dtype=np.float32)


def vo_cues(vo_file, vo_dur, offset=2.0):
    lines = VO_TEXT[vo_file]
    total = sum(len(x) for x in lines)
    t = offset
    cues = []
    for ln in lines:
        d = vo_dur * len(ln) / total
        cues.append((t, t + d, ln))
        t += d
    return cues


class Pipe:
    """قارئ إطارات تسلسلي من ملف فيديو."""

    def __init__(self, path, ss, dur, size):
        self.w, self.h = size
        cmd = [FF, "-v", "error", "-ss", f"{ss:.3f}", "-t", f"{dur:.3f}", "-i", path,
               "-vf", f"fps={FPS},scale={self.w}:{self.h}:flags=lanczos",
               "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
        self.p = subprocess.Popen(cmd, stdout=subprocess.PIPE, bufsize=10 ** 8)
        self.n = self.w * self.h * 3
        self.last = None

    def frame(self):
        b = self.p.stdout.read(self.n)
        if len(b) < self.n:
            return self.last
        self.last = np.frombuffer(b, dtype=np.uint8).reshape(self.h, self.w, 3)
        return self.last

    def close(self):
        try:
            self.p.stdout.close()
            self.p.kill()
        except Exception:
            pass


def fit(img, box, mode="cover"):
    """إرجاع صورة بحجم box مع قص/تكييف."""
    bw, bh = box[2] - box[0], box[3] - box[1]
    iw, ih = img.size
    s = max(bw / iw, bh / ih) if mode == "cover" else min(bw / iw, bh / ih)
    nw, nh = int(iw * s + 0.5), int(ih * s + 0.5)
    im = img.resize((nw, nh), Image.LANCZOS)
    x = (nw - bw) // 2
    y = (nh - bh) // 2
    return im.crop((x, y, x + bw, y + bh))


def paste_round(cv, img, box, radius=18, border=None, bw=2):
    im = fit(img, box)
    x0, y0 = box[0], box[1]
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.size[0] - 1, im.size[1] - 1],
                                           radius=radius, fill=255)
    cv.im.paste(im, (x0, y0), mask)
    if border:
        cv.rect((x0, y0, x0 + im.size[0], y0 + im.size[1]), outline=border,
                width=bw, radius=radius)


def phone(cv, frame, box, glow=0.0):
    """إطار هاتف احترافي: جسم + شاشة + نوتش."""
    x0, y0, x1, y1 = box
    pad = 16
    cv.rect((x0 - pad, y0 - pad, x1 + pad, y1 + pad), outline=(58, 84, 120),
            fill=(9, 13, 22), width=3, radius=54)
    if glow > 0:
        cv.gline([(x0 - pad, y0 - pad), (x1 + pad, y0 - pad)], 6, int(150 * glow))
        cv.gline([(x0 - pad, y1 + pad), (x1 + pad, y1 + pad)], 6, int(150 * glow))
        cv.flush(CYAN, 10, 0.8 * glow)
    im = Image.fromarray(frame)
    paste_round(cv, im, box, radius=40)
    # نوتش
    cx = (x0 + x1) // 2
    cv.rect((cx - 46, y0 + 6, cx + 46, y0 + 26), fill=(9, 13, 22), radius=10)


def callout(cv, frame, src_frac, x, y, maxw, maxh, label=None, alpha=1.0,
            accent=CYAN):
    """لوحة تكبير: منطقة من إطار الهاتف معروضة داخل مساحة محددة دون قص."""
    if alpha <= 0.01 or frame is None:
        return None
    im = Image.fromarray(frame)
    w, h = im.size
    sx0, sy0, sx1, sy1 = src_frac
    crop = im.crop((int(sx0 * w), int(sy0 * h), int(sx1 * w), int(sy1 * h)))
    ar = crop.size[0] / crop.size[1]
    bw = maxw
    bh = bw / ar
    if bh > maxh:
        bh = maxh
        bw = bh * ar
    box = (int(x), int(y), int(x + bw), int(y + bh))
    zoom = crop.resize((int(bw), int(bh)), Image.LANCZOS)
    if alpha < 0.999:
        zoom = Image.blend(Image.new("RGB", zoom.size, (6, 10, 20)), zoom, alpha)
    cv.rect((box[0] - 10, box[1] - 10, box[2] + 10, box[3] + 10),
            fill=(8, 14, 26), radius=16)
    mask = Image.new("L", zoom.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, zoom.size[0] - 1, zoom.size[1] - 1],
                                           radius=10, fill=int(255 * alpha))
    cv.im.paste(zoom, (box[0], box[1]), mask)
    oc = tuple(int(v * alpha + 10 * (1 - alpha)) for v in accent)
    cv.rect(box, outline=oc, width=2, radius=10)
    if label:
        cv.text((box[0], box[1] - 16), label, 24, oc, anchor="lm")
    return box


def leader(cv, p0, p1, alpha=1.0, color=CYAN, dot=True):
    if alpha <= 0.01:
        return
    c = tuple(int(v * alpha + 8 * (1 - alpha)) for v in color)
    cv.line([p0, p1], c, 2)
    if dot:
        cv.circle(p1, 5, fill=c)


def label_card(cv, xy, title, sub="", color=CYAN, alpha=1.0, anchor="rm"):
    """بطاقة تسمية بخلفية داكنة شبه شفافة لضمان الوضوح فوق الصور."""
    if alpha <= 0.01:
        return
    x, y = xy
    f1, f2 = font(32, True), font(23, False)
    t1 = ar(title)
    t2 = ar(sub) if sub else ""
    tw = max(cv.d.textlength(t1, font=f1),
             cv.d.textlength(t2, font=f2) if t2 else 0)
    left = x - tw if anchor.startswith("r") else x
    pad_x, pad_y = 16, 10
    top = y - 24
    hgt = 30 + (30 if sub else 0)
    box = (left - pad_x, top - pad_y, left + tw + pad_x, top + hgt + pad_y)
    ov = Image.new("RGBA", cv.im.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    d.rounded_rectangle(box, radius=12, fill=(6, 12, 22, int(212 * alpha)),
                        outline=tuple(color) + (int(190 * alpha),), width=2)
    d.text((x, top + 16), t1, font=f1, fill=tuple(WHITE) + (int(255 * alpha),),
           anchor=anchor)
    if sub:
        d.text((x, top + 54), t2, font=f2, fill=tuple(color) + (int(255 * alpha),),
               anchor=anchor)
    cv.im.paste(Image.alpha_composite(cv.im.convert("RGBA"), ov).convert(cv.im.mode),
                (0, 0))


def subtitle(cv, text):
    if not text:
        return
    f = font(30, True)
    s = ar(text)
    tw = cv.d.textlength(s, font=f)
    x, y = W // 2, H - 115
    cv.d.text((x + 2, y + 2), s, font=f, fill=(0, 0, 0), anchor="mm")
    cv.d.text((x, y), s, font=f, fill=(255, 255, 255), anchor="mm",
              stroke_width=2, stroke_fill=(0, 0, 0))


def bg_dark():
    return E.make_bg(top=(7, 14, 28), bottom=(3, 7, 16), grid=False)


def blurred_fill(cv, frame, darken=0.55):
    im = Image.fromarray(frame).resize((W // 6, H // 6), Image.BILINEAR)
    im = im.filter(ImageFilter.GaussianBlur(14)).resize((W, H), Image.BILINEAR)
    a = np.asarray(im).astype(np.float32) * (1 - darken)
    cv.im.paste(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), (0, 0))
    cv.d = ImageDraw.Draw(cv.im)


# ================================================================ مشهد: التطبيق
def scene_app(cv, t, dur, app_pipe):
    hud_title(cv, "التطبيق الفعلي على الهاتف", "تسجيل شاشة من التطبيق أثناء التشغيل", t)
    fr = app_pipe.frame()
    pw, ph = 405, 900
    px0, py0 = 1258, 88
    phone(cv, fr, (px0, py0, px0 + pw, py0 + ph), glow=ease(seg(t, 0, 1.2)))

    def sx(f):
        return (px0 + f[0] * pw, py0 + f[1] * ph, px0 + f[2] * pw, py0 + f[3] * ph)

    cards = [
        (2.0, 10.2, "معاينة الكاميرا وتتبع الوجه", "ML Kit · إطار مباشر من الكاميرا",
         (0.55, 0.075, 1.0, 0.315)),
        (10.2, 19.0, "حالة الاتصال بوحدة التحكم", "ESP32 · TCP 192.168.4.1:81 · HTTP 80",
         (0.0, 0.042, 1.0, 0.132)),
        (19.0, 28.0, "شريط الأوامر لحظة الإرسال", "تقدّم · ارتداد · انعطاف · توقف",
         (0.02, 0.560, 0.99, 0.680)),
        (28.0, 37.0, "النموذج ثلاثي الأبعاد", "يتبع زوايا الرأس وإشارات العين",
         (0.04, 0.195, 0.96, 0.575)),
    ]
    for i, (a, b, title, sub, src) in enumerate(cards):
        al = ease(seg(t, a, a + 0.7)) * (1 - ease(seg(t, b, b + 0.5)))
        if al <= 0.01:
            continue
        # التسمية فوق لوحة التكبير
        tc = tuple(int(v * al + 10 * (1 - al)) for v in WHITE)
        sc = tuple(int(v * al + 10 * (1 - al)) for v in CYAN)
        cv.text((620, 250), title, 36, tc, anchor="lm")
        cv.text((620, 292), sub, 26, sc, anchor="lm")
        cv.line([(620, 316), (620 + 300 * al, 316)], sc, 2)
        # لوحة التكبير
        box = callout(cv, fr, src, 620, 336, 500, 470, None, al * 0.97)
        b1 = sx(src)
        col = tuple(int(v * al + 10 * (1 - al)) for v in CYAN)
        cv.rect(b1, outline=col, width=2, radius=10)
        if box:
            leader(cv, (box[2] + 14, (box[1] + box[3]) / 2),
                   ((b1[0] + b1[2]) / 2, (b1[1] + b1[3]) / 2), al)
    # سطر ختامي
    if t > 37:
        al = ease(seg(t, 37, 38))
        cv.text((620, 250), "من إشارة المستخدم إلى الأمر", 36,
                tuple(int(v * al) for v in WHITE), anchor="lm")
        cv.text((620, 292), "ثم إلى وحدة التحكم", 26,
                tuple(int(v * al) for v in CYAN), anchor="lm")


def hud_title(cv, title, sub, t):
    al = ease(seg(t, 0.2, 1.2))
    cv.text((120, 96), title, 52, tuple(int(v * al + 10 * (1 - al)) for v in WHITE),
            anchor="lm")
    cv.text((122, 146), sub, 28, tuple(int(v * al + 10 * (1 - al)) for v in CYAN),
            anchor="lm")
    cv.line([(122, 176), (122 + 420 * al, 176)], CYAN, 3)


# ================================================================ مشهد: المكونات
def kenburns(img, box, t, dur, z0=1.0, z1=1.14, pan=(0.0, 0.0), xf=False):
    bw, bh = box[2] - box[0], box[3] - box[1]
    iw, ih = img.size
    base = max(bw / iw, bh / ih) * max(z0, z1)
    im = img.resize((int(iw * base), int(ih * base)), Image.LANCZOS)
    p = ease_io(seg(t, 0, dur))
    z = lerp(z0, z1, p)
    cw, ch = bw / z, bh / z
    cx = im.size[0] / 2 + pan[0] * (im.size[0] - cw) / 2
    cy = im.size[1] / 2 + pan[1] * (im.size[1] - ch) / 2
    x0 = clamp(cx - cw / 2, 0, im.size[0] - cw)
    y0 = clamp(cy - ch / 2, 0, im.size[1] - ch)
    crop = im.crop((int(x0), int(y0), int(x0 + cw), int(y0 + ch)))
    out = crop.resize((bw, bh), Image.LANCZOS)
    if xf:
        return out, (base, x0, y0, cw, ch, bw, bh, iw, ih)
    return out


def photo_frame(cv, img, box, t, dur, labels=(), zoom=(1.02, 1.16), pan=(0, 0),
                t_off=0.0):
    """يعرض صورة بحركة كاميرا خفيفة، والتسميات مثبّتة على محتوى الصورة."""
    im, (base, x0, y0, cw, ch, bw, bh, iw, ih) = kenburns(
        img, box, t, dur, zoom[0], zoom[1], pan, xf=True)
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, im.size[0] - 1, im.size[1] - 1],
                                           radius=16, fill=255)
    arr = np.asarray(im).astype(np.float32) * 0.92
    hh = arr.shape[0]
    grad = np.clip((np.arange(hh) - hh * 0.60) / (hh * 0.40), 0, 1)[:, None, None] * 0.50
    arr = arr * (1 - grad)
    im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    cv.im.paste(im, (box[0], box[1]), mask)
    cv.rect(box, outline=(48, 76, 110), width=2, radius=16)

    def to_screen(u, v):
        sx = box[0] + (u * iw * base - x0) * bw / cw
        sy = box[1] + (v * ih * base - y0) * bh / ch
        return sx, sy

    for (a, b, u, v, txt, sub, col) in labels:
        tt = t + t_off
        al = ease(seg(tt, a, a + 0.6)) * (1 - ease(seg(tt, b, b + 0.4)))
        if al <= 0.01:
            continue
        px, py = to_screen(u, v)
        if not (box[0] + 8 < px < box[2] - 8 and box[1] + 8 < py < box[3] - 8):
            continue
        cv.circle((px, py), 7, fill=tuple(int(c * al) for c in col))
        cv.circle((px, py), 15, outline=tuple(int(c * al) for c in col), width=2)
        # موضع البطاقة: يسار النقطة إن كانت في النصف الأيمن من الإطار
        right_half = px > (box[0] + box[2]) / 2
        tx = px - 46 if right_half else px + 46
        anchor = "rm" if right_half else "lm"
        label_card(cv, (tx, py - 18), txt, sub, col, al, anchor=anchor)
        leader(cv, (px, py), (tx, py - 18), al, col)


def chapter_list(cv, items, active, x=118, y=330, alpha=1.0):
    """قائمة فصول عمودية تُبرز الجزء الحالي."""
    for i, label in enumerate(items):
        on = (i == active)
        a = alpha * (1.0 if on else 0.42)
        yy = y + i * 74
        col = tuple(int(c * a) for c in (CYAN if on else GRAY))
        cv.circle((x + 8, yy), 6 if on else 4, fill=col)
        cv.text((x + 30, yy), label, 27 if on else 23,
                tuple(int(c * a) for c in (WHITE if on else GRAY)), anchor="lm")
        if on:
            cv.line([(x + 30, yy + 27), (x + 30 + 200, yy + 27)],
                    tuple(int(c * a * 0.8) for c in CYAN), 2)


def scene_electronics(cv, t, dur, p_bay, p_wide, p_dup):
    """صور حقيقية للمكونات: اللوحة الأمامية ثم صورة الهيكل الواسعة."""
    hud_title(cv, "المكونات الفعلية داخل الكرسي", "صور من النموذج المُجمّع", t)
    box = (120, 205, 1800, 915)
    if t < 15.0:
        labels = [
            (2.0, 15.0, 0.445, 0.330, "درايفر المحركات L298N", "يحوّل إشارة PWM إلى تيار للمحرك", AMBER),
            (3.2, 15.0, 0.310, 0.430, "خلايا ليثيوم 18650", "3.7 فولت — مصدر التغذية", GREEN),
            (4.6, 15.0, 0.505, 0.800, "بلوك التوصيل", "نقطة تجميع أسلاك الطاقة", CYAN),
        ]
        photo_frame(cv, p_bay, box, t, 15.0, labels, zoom=(1.04, 1.14), pan=(0.0, 0.05))
    elif t < 28.0:
        labels = [
            (15.0, 28.0, 0.285, 0.420, "العجلة والمحرك", "محرك تيار مستمر مع صندوق تخفيض", AMBER),
            (16.2, 28.0, 0.565, 0.200, "درايفر المحركات", "استقبال الأمر وتغذية المحرك", AMBER),
            (17.4, 28.0, 0.735, 0.340, "حزمة الخلايا", "تغذية وحدة التحكم والمحركات", GREEN),
        ]
        photo_frame(cv, p_wide, box, t - 15.0, 13.0, labels, zoom=(1.03, 1.15),
                    pan=(-0.25, 0.0), t_off=15.0)
    else:
        labels = [
            (28.0, 39.8, 0.445, 0.330, "درايفر المحركات", "مدخل الطاقة وخرج المحركين", AMBER),
            (29.0, 39.8, 0.505, 0.800, "بلوك التوصيل", "توصيلات الطاقة والإشارة", CYAN),
            (30.0, 39.8, 0.360, 0.640, "أسلاك الإشارة", "بين المتحكم والدرايفر", GREEN),
        ]
        photo_frame(cv, p_bay, box, t - 28.0, 11.8, labels, zoom=(1.22, 1.34),
                    pan=(0.10, -0.10), t_off=28.0)


# ================================================================ مشهد: الكرسي
def scene_chair(cv, t, dur, c_side, c_seat, c_panel):
    hud_title(cv, "الكرسي المتحرك", "الجانب التطبيقي من المشروع", t)
    chapter_list(cv, ["الهيكل والمقعد", "المقعد ولوحة التحكم", "لوحة التحكم"],
                 0 if t < 7.0 else (1 if t < 12.0 else 2),
                 alpha=ease(seg(t, 0.6, 1.4)))
    if t < 7.0:
        box = (250, 185, 1670, 945)
        labels = [
            (1.4, 7.0, 0.300, 0.560, "الهيكل", "إطار أبيض يحمل المقعد", CYAN),
            (2.6, 7.0, 0.640, 0.640, "المقعد", "مقعد ومسند للظهر", GREEN),
            (3.8, 7.0, 0.830, 0.370, "ذراع التحكم", "مفتاح تشغيل وإيقاف", AMBER),
        ]
        photo_frame(cv, c_side, box, t, 7.0, labels, zoom=(1.02, 1.12), pan=(0.1, 0.0))
    elif t < 12.0:
        box = (560, 140, 1540, 1047)
        labels = [
            (7.0, 12.0, 0.350, 0.660, "المقعد ومسند الظهر", "جلسة مستقرة للمستخدم", GREEN),
            (8.0, 12.0, 0.560, 0.505, "لوحة التحكم العلوية", "زر الطوارئ ومؤشرات الحالة", AMBER),
        ]
        photo_frame(cv, c_seat, box, t - 7.0, 5.0, labels, zoom=(1.12, 1.04),
                    pan=(-0.15, 0.0), t_off=7.0)
    else:
        box = (560, 140, 1540, 1047)
        labels = [
            (12.0, 17.4, 0.570, 0.300, "زر الإيقاف الطارئ", "يقطع الحركة فورًا", AMBER),
            (12.8, 17.4, 0.670, 0.490, "مفتاح التشغيل", "تغذية الدائرة", CYAN),
            (13.6, 17.4, 0.860, 0.360, "منافذ التغذية", "مدخل الطاقة والتوصيل", GREEN),
        ]
        photo_frame(cv, c_panel, box, t - 12.0, 5.4, labels, zoom=(1.02, 1.10),
                    pan=(0.0, 0.0), t_off=12.0)


# ================================================================ مشهد: التشغيل
def scene_operation(cv, t, dur, chair_pipe, app_pipe):
    hud_title(cv, "التشغيل الفعلي", "تسجيل حقيقي للكرسي أثناء العمل", t)
    cf = chair_pipe.frame()
    blurred_fill(cv, cf, darken=0.62)

    if t < 17.0:
        # الكرسي في منتصف الشاشة
        pw, ph = 506, 900
        x0 = (W - pw) // 2
        box = (x0, 100, x0 + pw, 100 + ph)
        paste_round(cv, Image.fromarray(cf), box, radius=26, border=(60, 90, 126), bw=2)
        al = ease(seg(t, 0.6, 1.4))
        cv.text((960, 70), "الكرسي أثناء التشغيل الفعلي", 34,
                tuple(int(v * al) for v in WHITE))
        if t > 6:
            a2 = ease(seg(t, 6, 7))
            cv.text((122, 1030), "تسجيل منفصل للتجربة على الأرض", 26,
                    tuple(int(v * a2) for v in DIM), anchor="lm")
    else:
        # شاشة مقسومة: التطبيق + الكرسي
        af = app_pipe.frame()
        al = ease(seg(t, 17.0, 18.0))
        # الهاتف يسارًا
        pw, ph = 330, 734
        px0, py0 = 250, 190
        phone(cv, af, (px0, py0, px0 + pw, py0 + ph), glow=0)
        # الكرسي يمينًا
        cw, chh = 420, 747
        cx0, cy0 = 1200, 184
        paste_round(cv, Image.fromarray(cf), (cx0, cy0, cx0 + cw, cy0 + chh),
                    radius=26, border=(60, 90, 126), bw=2)
        # تسميات
        cv.text((px0 + pw // 2, 140), "تسجيل التطبيق", 34,
                tuple(int(v * al) for v in CYAN))
        cv.text((cx0 + cw // 2, 140), "تسجيل الكرسي", 34,
                tuple(int(v * al) for v in GREEN))
        # سهم بين التسجيلين
        if t > 20:
            a3 = ease(seg(t, 20, 21))
            y = 560
            x1, x2 = px0 + pw + 60, cx0 - 60
            col = tuple(int(v * a3) for v in CYAN)
            cv.line([(x1, y), (x2, y)], col, 3)
            cv.poly([(x2, y), (x2 - 18, y - 12), (x2 - 18, y + 12)], fill=col)
            cv.text(((x1 + x2) // 2, y - 34), "الأمر", 26, col)
            cv.text(((x1 + x2) // 2, y + 34), "الحركة", 26,
                    tuple(int(v * a3) for v in GREEN))


# ================================================================ بناء مشهد
def render_scene(idx, name, dur, fn, vo_file, vo_dur):
    os.makedirs(TMP, exist_ok=True)
    n = int(dur * FPS)
    cues = vo_cues(vo_file, vo_dur)
    vo = decode_vo(os.path.join(VO, vo_file))

    # صوت: تعليق + موسيقى محيطية + انتقال
    tot = int(dur * 48000) + 48000
    tt = np.arange(tot) / 48000.0
    music = (0.055 * np.sin(2 * np.pi * 55 * tt) * (0.6 + 0.4 * np.sin(2 * np.pi * 0.10 * tt))
             + 0.045 * np.sin(2 * np.pi * 110 * tt) * (0.6 + 0.4 * np.sin(2 * np.pi * 0.13 * tt + 1))
             + 0.035 * np.sin(2 * np.pi * 164.81 * tt) * (0.6 + 0.4 * np.sin(2 * np.pi * 0.07 * tt + 2)))
    rng = np.random.default_rng(11)
    ln = int(1.4 * 48000)
    noise = rng.normal(0, 1, ln).astype(np.float32)
    k = 24
    noise = np.convolve(noise, np.ones(k) / k, mode="same")
    env = np.exp(-np.linspace(0, 4, ln)) * (1 - np.exp(-np.linspace(0, 30, ln)))
    audio = music.astype(np.float32).copy()
    audio[:ln] += 0.10 * noise * env
    a0 = int(2.0 * 48000)
    audio[a0:a0 + len(vo)] += vo * 1.0
    pk = float(np.abs(audio).max())
    if pk > 0.95:
        audio = audio * (0.95 / pk)
    audio = np.clip(audio, -1, 1)

    cmd = [FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
           "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-"]
    cmd += ["-c:v", "libx264", "-preset", "medium", "-crf", "19",
            "-pix_fmt", "yuv420p", "-movflags", "+faststart"]
    out = os.path.join(TMP, f"{idx:02d}_{name}.mp4")
    proc = subprocess.Popen(cmd + [out], stdin=subprocess.PIPE)
    bg = bg_dark()
    for fi in range(n):
        t = fi / FPS
        cv = Canvas(bg)
        fn(cv, t, dur)
        # ترجمة
        txt = ""
        for (a, b, s) in cues:
            if a <= t <= b:
                txt = s
                break
        subtitle(cv, txt)
        # أطراف
        img = cv.im
        arr = np.asarray(img).astype(np.float32)
        if t < FADE:
            arr *= ease(t / FADE)
        if t > dur - FADE:
            arr *= ease((dur - t) / FADE)
        proc.stdin.write(np.clip(arr, 0, 255).astype(np.uint8).tobytes())
        if fi % 200 == 0:
            print(f"  {name} {fi}/{n}", flush=True)
    proc.stdin.close()
    proc.wait()
    # صوت
    wav = os.path.join(TMP, f"{idx:02d}_{name}.wav")
    with wave.open(wav, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(48000)
        w.writeframes((audio * 32767).astype(np.int16).tobytes())
    mux = os.path.join(TMP, f"{idx:02d}_{name}_a.mp4")
    subprocess.run([FF, "-y", "-v", "error", "-i", out, "-i", wav,
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k",
                    "-shortest", "-movflags", "+faststart", mux], check=True)
    print(f"[{idx}] {name} done ({dur:.1f}s)", flush=True)
    return mux


def main():
    only = None
    for a in sys.argv[1:]:
        if a.startswith("--only="):
            only = {int(x) for x in a.split("=")[1].split(",")}
    os.makedirs(OUT, exist_ok=True)
    vo_app = mp3_dur(os.path.join(VO, "VO_APP.mp3"))
    vo_elec = mp3_dur(os.path.join(VO, "VO_ELEC2.mp3"))
    vo_chair = mp3_dur(os.path.join(VO, "VO_CHAIR2.mp3"))
    vo_op = mp3_dur(os.path.join(VO, "VO_OP2.mp3"))

    p1 = Image.open(PHOTO_WIDE).convert("RGB")
    p2 = Image.open(PHOTO_FRONT).convert("RGB")
    p3 = Image.open(PHOTO_SIDE).convert("RGB")  # نسخة مصغّرة من الصورة الواسعة
    c1 = Image.open(PHOTO_CHAIR).convert("RGB")
    c2 = Image.open(PHOTO_SEAT).convert("RGB")
    c3 = Image.open(PHOTO_PANEL).convert("RGB")

    # المشاهد الجديدة: (الفهرس، الاسم، المدة، دالة، تعليق)
    app_dur = vo_app + 2.0
    elec_dur = vo_elec + 2.0
    chair_dur = vo_chair + 2.5
    op_dur = vo_op + 2.5
    new = [
        (7, "07_REAL_APP", app_dur, lambda cv, t, d: scene_app(cv, t, d, app_pipe), "VO_APP.mp3", vo_app),
        (9, "09_REAL_ELECTRONICS", elec_dur, lambda cv, t, d: scene_electronics(cv, t, d, p2, p1, p3), "VO_ELEC2.mp3", vo_elec),
        (10, "10_REAL_CHAIR", chair_dur, lambda cv, t, d: scene_chair(cv, t, d, c1, c2, c3), "VO_CHAIR2.mp3", vo_chair),
        (11, "11_REAL_OPERATION", op_dur, lambda cv, t, d: scene_operation(cv, t, d, chair_pipe, app_pipe2), "VO_OP2.mp3", vo_op),
    ]
    parts = {}
    for (i, name, dur, fn, vof, vod) in new:
        if only is not None and i not in only:
            continue
        app_pipe = Pipe(APP_VIDEO, 16.0, dur, (576, 1280)) if name == "07_REAL_APP" else None
        app_pipe2 = Pipe(APP_VIDEO, 16.0, dur, (576, 1280)) if name == "11_REAL_OPERATION" else None
        chair_pipe = Pipe(CHAIR_VIDEO, 20.0, dur, (720, 1280)) if name == "11_REAL_OPERATION" else None
        parts[i] = render_scene(i, name, dur, fn, vof, vod)
        for p in (app_pipe, app_pipe2, chair_pipe):
            if p:
                p.close()

    # قائمة الدمج النهائية
    order = [(0, os.path.join(ORIG_TMP, "00_SCENE_01_INTRO.mp4")),
             (1, os.path.join(ORIG_TMP, "01_SCENE_02_PROBLEM.mp4")),
             (2, os.path.join(ORIG_TMP, "02_SCENE_03_ARCHITECTURE.mp4")),
             (3, os.path.join(ORIG_TMP, "03_SCENE_04_EYE_TRACKING.mp4")),
             (4, os.path.join(ORIG_TMP, "04_SCENE_05_HEAD_TRACKING.mp4")),
             (5, os.path.join(ORIG_TMP, "05_SCENE_06_3D_SIMULATION.mp4")),
             (7, parts.get(7, os.path.join(TMP, "07_07_REAL_APP_a.mp4"))),
             (6, os.path.join(ORIG_TMP, "06_SCENE_07_HARDWARE.mp4")),
             (9, parts.get(9, os.path.join(TMP, "09_09_REAL_ELECTRONICS_a.mp4"))),
             (10, parts.get(10, os.path.join(TMP, "10_10_REAL_CHAIR_a.mp4"))),
             (11, parts.get(11, os.path.join(TMP, "11_11_REAL_OPERATION_a.mp4"))),
             (8, os.path.join(ORIG_TMP, "07_SCENE_08_SAFETY.mp4")),
             (8.5, os.path.join(ORIG_TMP, "08_SCENE_09_OUTRO.mp4"))]
    lst = os.path.join(TMP, "concat.txt")
    with open(lst, "w") as f:
        for _, p in order:
            f.write(f"file '{p}'\n")
    final = os.path.join(OUT, "UltraRealistic_Documentary_Final_Enhanced_1080p30.mp4")
    r = subprocess.run([FF, "-y", "-v", "error", "-f", "concat", "-safe", "0",
                        "-i", lst, "-c", "copy", "-movflags", "+faststart", final],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("CONCAT ERROR:", r.stderr[-1500:])
        sys.exit(1)
    print("FINAL:", final, round(os.path.getsize(final) / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
