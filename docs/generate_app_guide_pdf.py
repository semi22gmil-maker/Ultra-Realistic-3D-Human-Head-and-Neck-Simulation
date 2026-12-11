#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Generates the Arabic PDF guide for the Smart Wheelchair 3D project.

Usage:
    pip install --break-system-packages fpdf2 arabic-reshaper python-bidi
    python3 docs/generate_app_guide_pdf.py

Output: docs/Smart-Wheelchair-3D-App-Guide-AR.pdf
"""

from __future__ import annotations

import os
import re
import urllib.request

import arabic_reshaper
from bidi.algorithm import get_display
from fpdf import FPDF

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
FONT_DIR = os.path.join(HERE, "fonts")
OUTPUT = os.path.join(HERE, "Smart-Wheelchair-3D-App-Guide-AR.pdf")

FONT_FILES = {
    "Amiri-Regular.ttf": "ofl/amiri/Amiri-Regular.ttf",
    "Amiri-Bold.ttf": "ofl/amiri/Amiri-Bold.ttf",
}

# ---------------------------------------------------------------- palette
NAVY = (11, 18, 32)
NAVY_SOFT = (23, 33, 51)
CYAN = (34, 211, 238)
EMERALD = (16, 185, 129)
AMBER = (245, 158, 11)
RED = (239, 68, 68)
INDIGO = (129, 140, 248)
SLATE_100 = (241, 245, 249)
SLATE_200 = (226, 232, 240)
SLATE_400 = (148, 163, 184)
SLATE_600 = (71, 85, 105)
SLATE_800 = (30, 41, 59)
WHITE = (255, 255, 255)

RESHAPER = arabic_reshaper.ArabicReshaper(
    {"support_ligatures": True, "delete_harakat": False}
)


_PATH_TOKEN = re.compile(r"(?<![\w\u200E\u200F])(?=/[A-Za-z])")


def rtl(text: str) -> str:
    """Shapes Arabic letters and reorders the visual string for fpdf2.

    A Left-to-Right Mark is injected before path-like tokens (``/cmd``,
    ``/api/...``) so their leading slash stays attached to the Latin word
    instead of being mirrored into the Arabic flow.
    """
    if "/" in text:
        text = _PATH_TOKEN.sub("\u200E", text)
    return get_display(RESHAPER.reshape(text))


def ensure_fonts() -> None:
    os.makedirs(FONT_DIR, exist_ok=True)
    for name, path in FONT_FILES.items():
        target = os.path.join(FONT_DIR, name)
        if os.path.exists(target) and os.path.getsize(target) > 50_000:
            continue
        url = f"https://raw.githubusercontent.com/google/fonts/main/{path}"
        try:
            urllib.request.urlretrieve(url, target)
        except Exception as exc:  # pragma: no cover - network fallback
            raise SystemExit(
                f"Could not download {name}: {exc}\n"
                "Place Amiri-Regular.ttf / Amiri-Bold.ttf inside docs/fonts/."
            ) from exc


class GuidePDF(FPDF):
    def __init__(self) -> None:
        super().__init__(format="A4", unit="mm")
        self.set_auto_page_break(True, margin=18)
        self.set_margins(16, 16, 16)
        self.section_index = 0

    # ------------------------------------------------------------ chrome
    def footer(self) -> None:
        if self.page_no() == 1:
            return
        self.set_y(-14)
        self.set_font("Amiri", "", 8.5)
        self.set_text_color(*SLATE_400)
        self.set_x(self.l_margin)
        self.cell(120, 6, rtl("الكرسي الذكي ثلاثي الأبعاد — دليل التطبيق"), align="R")
        self.cell(0, 6, f"{self.page_no()}", align="L")

    def cover(self) -> None:
        self.set_auto_page_break(False)
        self.add_page()
        self.set_fill_color(*NAVY)
        self.rect(0, 0, 210, 297, style="F")

        # decorative glow
        self.set_fill_color(20, 46, 62)
        self.ellipse(118, -34, 156, 156, style="F")
        self.set_fill_color(14, 34, 48)
        self.ellipse(-70, 205, 180, 180, style="F")

        self.set_fill_color(*CYAN)
        self.rect(0, 0, 210, 4, style="F")

        self.set_xy(16, 32)
        self.set_font("Amiri", "", 11)
        self.set_text_color(*CYAN)
        self.cell(178, 7, rtl("مشروع تخرج / نظام مساعد للحركة"), align="R")

        self.set_xy(16, 48)
        self.set_font("Amiri", "B", 31)
        self.set_text_color(*WHITE)
        self.cell(178, 16, rtl("المحاكي الذكي للكرسي المتحرك"), align="R")

        self.set_xy(16, 74)
        self.set_font("Amiri", "B", 17)
        self.set_text_color(*CYAN)
        self.cell(
            178, 11,
            rtl("التحكم بالعين والرأس والصوت مع توأم رقمي ثلاثي الأبعاد"),
            align="R",
        )

        self.set_fill_color(*CYAN)
        self.rect(150, 92, 44, 1.4, style="F")

        self.set_xy(16, 100)
        self.set_font("Amiri", "", 12)
        self.set_text_color(*SLATE_200)
        for line in self._wrap(
            "دليل تعريفي يشرح فكرة التطبيق وطريقة عمله ومكوناته التقنية "
            "ومعايير الأمان فيه، ويحدد الجهات المستفيدة منه.",
            178, 12,
        ):
            self.set_x(16)
            self.cell(178, 7.4, rtl(line), align="R")
            self.ln(7.4)

        chips = [
            ("واجهة عربية كاملة", EMERALD),
            ("تتبع العين والرأس", CYAN),
            ("أوامر صوتية", AMBER),
            ("ESP32 مباشر", INDIGO),
        ]
        x = 16.0
        y = 134.0
        self.set_font("Amiri", "", 10)
        for label, color in chips:
            text = rtl(label)
            width = self.get_string_width(text) + 12
            if x + width > 194:
                x = 16.0
                y += 11
            self.set_fill_color(*color)
            self.rect(x, y, width, 8.4, style="F", round_corners=True, corner_radius=2.2)
            self.set_text_color(*(NAVY if color != AMBER else (30, 20, 0)))
            self.set_xy(x, y)
            self.cell(width, 8.4, text, align="C")
            x += width + 4

        # short positioning statement
        self.set_xy(16, 156)
        self.set_draw_color(*NAVY_SOFT)
        self.set_line_width(0.4)
        self.line(16, 156, 194, 156)
        self.set_xy(16, 162)
        self.set_font("Amiri", "", 13)
        self.set_text_color(*WHITE)
        self.cell(
            178, 8,
            rtl("الهاتف هو عقل النظام: يستشعر، ويقرر، ويؤمّن، ثم يأمر."),
            align="R",
        )
        self.set_xy(16, 172)
        self.set_font("Amiri", "", 9.5)
        self.set_text_color(*SLATE_400)
        self.cell(
            178, 6,
            rtl("لا يحتاج حاسوباً ولا كابلات — كل المعالجة داخل الهاتف"),
            align="R",
        )

        # contents block
        self.set_fill_color(*NAVY_SOFT)
        self.rect(16, 190, 178, 58, style="F", round_corners=True, corner_radius=4)
        self.set_xy(22, 196)
        self.set_font("Amiri", "B", 11.5)
        self.set_text_color(*WHITE)
        self.cell(166, 7, rtl("محتويات الملف"), align="R")
        self.ln(9)

        toc = [
            "الفكرة العامة للمشروع والمشكلة التي يعالجها",
            "الجهات المستفيدة من التطبيق وكيف تستفيد كل جهة",
            "معمارية النظام ومسار الأوامر من المستشعر إلى المحرك",
            "المزايا التفصيلية وجدول الأوامر الصوتية",
            "طبقات الأمان والموثوقية ونتائج الاختبار الآلي",
        ]
        self.set_font("Amiri", "", 10)
        self.set_text_color(*SLATE_200)
        for line in toc:
            self.set_x(22)
            self.cell(166, 6.4, rtl("•  " + line), align="R")
            self.ln(6.4)

        self.set_xy(16, 268)
        self.set_font("Amiri", "", 9)
        self.set_text_color(*SLATE_400)
        self.cell(89, 6, "v2.3.0 · Flutter Release", align="L")
        self.cell(89, 6, rtl("٢٠٢٦ — نسخة عربية"), align="R")

        self.set_auto_page_break(True, margin=18)

    # --------------------------------------------------------- rtl writing
    def _wrap(self, text: str, width: float, size: float, style: str = "") -> list[str]:
        """Splits a logical Arabic string into visual-width-fitted lines.

        Shaping + bidi reordering is applied per line (never per paragraph) so
        the line order stays logical: first line first.
        """
        self.set_font("Amiri", style, size)
        words = text.split()
        lines: list[str] = []
        current: list[str] = []
        for word in words:
            candidate = " ".join(current + [word])
            if self.get_string_width(rtl(candidate)) <= width or not current:
                current.append(word)
            else:
                lines.append(" ".join(current))
                current = [word]
        if current:
            lines.append(" ".join(current))
        return lines or [""]

    def _draw_lines(self, lines, x, width, lh, size, style, color, align="R"):
        self.set_font("Amiri", style, size)
        self.set_text_color(*color)
        for line in lines:
            self.set_xy(x, self.get_y())
            self.cell(width, lh, rtl(line), align=align)
            self.ln(lh)

    def section(self, number: str, title: str, subtitle: str | None = None) -> None:
        self.ensure_space(74)
        if self.get_y() > 22:
            self.ln(5)
            y0 = self.get_y()
            self.set_draw_color(*SLATE_200)
            self.set_line_width(0.3)
            self.line(16, y0, 194, y0)
            self.ln(5)
        y = self.get_y()
        self.set_fill_color(*CYAN)
        self.rect(178, y + 1, 3, 11, style="F", round_corners=True, corner_radius=1.2)
        self.set_xy(16, y)
        self.set_font("Amiri", "B", 16)
        self.set_text_color(*NAVY)
        self.cell(158, 10, rtl(f"{number}. {title}"), align="R")
        self.ln(10)
        if subtitle:
            lines = self._wrap(subtitle, 178, 10)
            self._draw_lines(lines, 16, 178, 6, 10, "", SLATE_600)
        self.ln(2)

    def heading(self, title: str, color=CYAN) -> None:
        self.ensure_space(38)
        self.ln(1.5)
        y = self.get_y()
        self.set_fill_color(*color)
        self.rect(192, y + 1.5, 2, 5, style="F", round_corners=True, corner_radius=1)
        self.set_x(16)
        self.set_font("Amiri", "B", 11.5)
        self.set_text_color(*NAVY)
        self.cell(174, 7, rtl(title), align="R")
        self.ln(8)

    def para(self, text: str, size: float = 10.5, color=SLATE_800, lh: float = 6.2) -> None:
        lines = self._wrap(text, 178, size)
        self.ensure_space(min(len(lines) * lh + 2, 70))
        self._draw_lines(lines, 16, 178, lh, size, "", color)
        self.ln(1.2)

    def bullets(self, items, size: float = 10.5, marker: str = "•", color=SLATE_800) -> None:
        for item in items:
            head, sep, tail = item.partition("|")
            text = f"{marker}  {head.strip()}" + (f": {tail.strip()}" if sep else "")
            lines = self._wrap(text, 174, size, "B" if sep else "")
            self.ensure_space(len(lines) * 6.0 + 1)
            self._draw_lines(lines, 18, 174, 6.0, size, "B" if sep else "", color)
            self.ln(0.4)
        self.ln(1.2)

    def ensure_space(self, needed: float) -> None:
        if self.get_y() + needed > self.page_break_trigger:
            self.add_page()

    def callout(self, title: str, body: str, accent=EMERALD) -> None:
        lines = self._wrap(body, 162, 10)
        height = 13 + len(lines) * 5.8
        self.ensure_space(height + 4)
        y = self.get_y()
        self.set_fill_color(*SLATE_100)
        self.rect(16, y, 178, height, style="F", round_corners=True, corner_radius=3)
        self.set_fill_color(*accent)
        self.rect(190, y, 4, height, style="F", round_corners=True, corner_radius=2)
        self.set_xy(22, y + 3)
        self.set_font("Amiri", "B", 10.5)
        self.set_text_color(*NAVY)
        self.cell(162, 6, rtl(title), align="R")
        self.set_xy(22, y + 9.5)
        self._draw_lines(lines, 22, 162, 5.8, 10, "", SLATE_800)
        self.set_y(y + height + 4)

    def table(self, headers, rows, widths, align=None, header_color=NAVY,
              row_height=6.4, font_size=9.2):
        """RTL table: the first header renders as the right-most column."""
        aligns = align or ["R"] * len(headers)
        total = sum(widths)
        self.ensure_space(42)

        def prepare(values, header=False):
            """Shapes every cell (Arabic and Latin alike) line by line."""
            prepared = []
            for value, width, _ in zip(values, widths, aligns):
                logical = self._wrap(str(value), width - 3.5, font_size,
                                     "B" if header else "")
                prepared.append([rtl(line) for line in logical])
            return prepared

        def row_height_for(prepared, minimum):
            count = max(len(cell) for cell in prepared)
            return max(minimum, count * 5.0 + 3.2)

        def draw_row(prepared, y, height, header=False, zebra=False):
            # RTL layout: the first column is drawn at the right edge.
            x = 194.0
            if header:
                self.set_fill_color(*header_color)
            elif zebra:
                self.set_fill_color(*SLATE_100)
            else:
                self.set_fill_color(*WHITE)
            self.rect(x - total, y, total, height, style="F")
            for cell_lines, width, al in zip(prepared, widths, aligns):
                x -= width
                block = len(cell_lines) * 5.0
                start = y + max(0.6, (height - block) / 2)
                for index, line in enumerate(cell_lines):
                    self.set_xy(x + 1.6, start + index * 5.0)
                    self.set_font("Amiri", "B" if header else "", font_size)
                    self.set_text_color(*(WHITE if header else SLATE_800))
                    self.cell(width - 3.2, 5.0, line, align=al)
            self.set_draw_color(*SLATE_200)
            self.set_line_width(0.2)
            self.line(194 - total, y + height, 194, y + height)

        head = prepare(headers, header=True)
        head_height = row_height_for(head, 8.4)
        y = self.get_y()
        draw_row(head, y, head_height, header=True)
        y += head_height
        for index, row in enumerate(rows):
            cells = prepare(row)
            height = row_height_for(cells, row_height)
            if y + height > self.page_break_trigger:
                self.add_page()
                y = self.get_y()
                draw_row(head, y, head_height, header=True)
                y += head_height
            draw_row(cells, y, height, zebra=index % 2 == 1)
            y += height
        self.set_y(y + 3.5)

    def flow(self, boxes, accent=CYAN, height=15) -> None:
        """Right-to-left chain of rounded boxes joined by arrows."""
        self.ensure_space(height + 30)
        count = len(boxes)
        gap = 7
        width = (178 - gap * (count - 1)) / count
        y = self.get_y()
        x = 194 - width
        for index, (label, color) in enumerate(boxes):
            self.set_fill_color(*color)
            self.rect(x, y, width, height, style="F", round_corners=True, corner_radius=2.6)
            self.set_font("Amiri", "B", 8.6)
            self.set_text_color(*(NAVY if color in (CYAN, AMBER, INDIGO) else WHITE))
            self.set_xy(x + 1, y)
            self.multi_cell(
                width - 2, 4.6, rtl(label), align="C", max_line_height=4.6,
            )
            if index < count - 1:
                self.set_draw_color(*SLATE_400)
                self.set_line_width(0.5)
                ax = x - gap + 1.2
                ay = y + height / 2
                self.line(ax, ay, x - 1.6, ay)
                self.line(x - 1.6, ay, x - 3.2, ay - 1.4)
                self.line(x - 1.6, ay, x - 3.2, ay + 1.4)
            x -= width + gap
        self.set_y(y + height + 5)


def build() -> None:
    ensure_fonts()
    pdf = GuidePDF()
    pdf.add_font("Amiri", "", os.path.join(FONT_DIR, "Amiri-Regular.ttf"))
    pdf.add_font("Amiri", "B", os.path.join(FONT_DIR, "Amiri-Bold.ttf"))
    pdf.set_title("الكرسي الذكي ثلاثي الأبعاد — دليل التطبيق")
    pdf.set_author("Smart Wheelchair 3D")
    pdf.set_subject("شرح فكرة التطبيق والجهات المستفيدة")

    pdf.cover()

    # ================================================== 1. الفكرة العامة
    pdf.section("١", "الفكرة العامة للمشروع", "ماذا يقدّم التطبيق، وما المشكلة التي يحلها؟")

    pdf.heading("المشكلة")
    pdf.para(
        "يعتمد الكرسي المتحرك الكهربائي التقليدي على عصا تحكم يدوية، وهو ما لا يناسب "
        "الأشخاص الذين فقدوا القدرة على تحريك أيديهم أو أطرافهم العلوية، فيصبح الكرسي "
        "بلا فائدة عملية رغم توفر المحركات والبطارية، ويحتاج المستخدم دائماً إلى شخص "
        "مرافق لتحريكه."
    )
    pdf.para(
        "كما أن الأنظمة المساعدة القائمة على الكاميرات غالباً ما تكون مرتبطة بحاسوب "
        "محمول وكابل، ما يجعلها غير عملية للاستخدام اليومي خارج المختبر."
    )

    pdf.heading("الحل المقترح")
    pdf.para(
        "تطبيق واحد يعمل على الهاتف نفسه دون حاسوب، يقرأ نيّة المستخدم من ثلاث قنوات "
        "مستقلة — حركة الرأس، وبؤبؤ العين، والصوت — ثم يحوّلها لحظياً إلى أوامر قيادة "
        "تُرسَل مباشرة إلى متحكم ESP32 المثبت على الكرسي عبر شبكة Wi-Fi أو البلوتوث، "
        "مع توأم رقمي ثلاثي الأبعاد يعرض حالة الرأس والعينين والمحركات على الشاشة."
    )
    pdf.flow(
        [
            ("كاميرا الهاتف", CYAN),
            ("ML Kit", CYAN),
            ("محرك التحكيم", EMERALD),
            ("Wi-Fi / BLE", INDIGO),
            ("ESP32", AMBER),
            ("المحركات", AMBER),
        ]
    )
    pdf.callout(
        "جوهر الفكرة",
        "الهاتف هو عقل النظام: يستشعر، ويقرر، ويؤمّن، ثم يرسل أمراً واحداً قصيراً "
        "مثل CMD:F,L:210,R:210,B:0. الكرسي يبقى كرسياً عادياً بمحركاته، وأي عطل في "
        "الهاتف لا يحوّل الكرسي إلى خطر لأن متحكم ESP32 يتوقف تلقائياً إذا انقطعت الأوامر.",
    )

    pdf.heading("لماذا ثلاث قنوات تحكم؟")
    pdf.bullets(
        [
            "تكامل القنوات|قد يجمع المستخدم بين الرأس للاتجاه والعين للتأكيد، وهو أدق من كل قناة منفردة.",
            "بديل احتياطي|إذا تعب الرأس أو تعذر تثبيت الكاميرا، ينتقل المستخدم للصوت بضغطة واحدة.",
            "ملاءمة الحالة|بعض المصابين يتحكمون بالعين فقط، وآخرون بالصوت فقط، وبعضهم يحتاج الاثنين معاً.",
        ]
    )

    pdf.heading("ماذا يميّز المشروع؟")
    pdf.bullets(
        [
            "بدون حاسوب|كل المعالجة على الهاتف، والتطبيق يعمل في أي مكان تتوفر فيه شبكة الكرسي.",
            "عربي أولاً|واجهة عربية كاملة من اليمين لليسار، وأوامر صوتية عربية وإنجليزية.",
            "شفافية كاملة|سجل أوامر، وحزمة البيانات المرسلة ظاهرة على الشاشة لتشخيص أي خلل.",
            "أمان متعدد الطبقات|زر طوارئ، وفرملة إغلاق العين، ومهلة زمنية للأمر الصوتي، ومؤقت في العتاد.",
        ]
    )

    # ================================================ 2. الجهات المستفيدة
    pdf.section("٢", "الجهات المستفيدة", "من الذي يحتاج هذا التطبيق فعلياً؟ وكيف تستفيد كل جهة؟")

    pdf.para(
        "الفكرة الأساسية هي إعادة استقلالية الحركة لمن فقد استخدام يديه مع الحفاظ على "
        "سلامته. وبناءً على ذلك تتوزع الفائدة على أربع طبقات: المستخدم النهائي، ثم "
        "من يقدم الرعاية له، ثم المؤسسات الصحية والتعليمية، ثم الجهات الصناعية والتقنية."
    )

    pdf.heading("أولاً: المستخدم النهائي — الفئة الأساسية", AMBER)
    pdf.table(
        ["الحالة", "طبيعة الاحتياج", "القناة الأنسب"],
        [
            ["التصلب الجانبي الضموري ALS", "فقدان تدريجي لحركة الأطراف مع بقاء حركة العين", "العين أو الصوت"],
            ["الشلل الرباعي", "شلل الأطراف العلوية والسفلية بعد إصابة الحبل الشوكي", "الرأس مع الصوت"],
            ["الشلل الدماغي", "صعوبة تحكم حركي وتشنجات، مع تحكم رأسي ممكن", "الرأس"],
            ["التصلب المتعدد MS", "تعب سريع وتقلب في القدرة الحركية يومياً", "تبديل بين القنوات"],
            ["ضمور العضلات", "ضعف عضلي تدريجي يمنع استخدام العصا", "العين أو الصوت"],
            ["الجلطة الدماغية", "شلل نصف الجسم وفقدان القدرة على الإمساك", "الرأس أو الصوت"],
            ["كبار السن", "ضعف عام وتيبس مفاصل مع صعوبة في العصا اليدوية", "الصوت"],
        ],
        widths=[58, 74, 46],
        align=["R", "R", "C"],
    )

    pdf.heading("ثانياً: مقدمو الرعاية والعائلة", EMERALD)
    pdf.bullets(
        [
            "تقليل الإجهاد|لم يعد المرافق مضطراً لدفع الكرسي أو توجيهه كل دقيقة.",
            "مراقبة عن بعد|شاشة الهاتف تعرض حالة المحركات وفرملة الأمان، فيسهل التدخل السريع.",
            "تدريب قصير|واجهة عربية واضحة تتيح لأي فرد من الأسرة تشغيل النظام في دقائق.",
        ]
    )

    pdf.heading("ثالثاً: المؤسسات الصحية والتأهيلية", INDIGO)
    pdf.bullets(
        [
            "مراكز التأهيل|قياس مدى استجابة المريض لكل قناة ومقارنتها ضمن سجل الأوامر.",
            "المستشفيات|إمكانية نقل كرسي بنظام تحكم موحّد بين الأقسام دون تخصيص لكل مريض.",
            "التمريض|زر طوارئ واحد يوقف الحركة فوراً من شاشة الهاتف أو من زر العتاد.",
            "التأمين الصحي|تقليل تكلفة الكراسي المخصصة باهظة الثمن عبر نظام برمجي قابل للتحديث.",
        ]
    )

    pdf.heading("رابعاً: الجامعات والبحث العلمي والصناعة", CYAN)
    pdf.bullets(
        [
            "الجامعات|منصة بحث جاهزة لدراسة تفاعل الإنسان مع الآلة وتجارب التحكم الحيوي.",
            "طلاب المشاريع|كود مفتوح منظم في طبقات: تطبيق، عتاد، سيرفر، وتوثيق، يمكن البناء عليه.",
            "مصنعو الكراسي|إضافة طبقة تحكم ذكية لكرسي موجود بدل تصنيع كرسي جديد بالكامل.",
            "المطورون|واجهات برمجية واضحة وبروتوكولات أربعة قابلة للتبديل لتناسب متحكمات مختلفة.",
            "المنظمات غير الربحية|حل منخفض التكلفة يعتمد على هاتف موجود ولوحة ESP32 رخيصة.",
        ]
    )

    pdf.callout(
        "الأثر المتوقع",
        "هدف النظام ليس استبدال الكرسي، بل تحويل أي كرسي كهربائي عادي إلى كرسي "
        "ذكي قابل للقيادة بالعين أو الرأس أو الصوت، بتكلفة مكونات إضافية محدودة "
        "وقابلية تحديث برمجية مستمرة.",
        accent=AMBER,
    )

    # ============================================== 3. معمارية النظام
    pdf.section("٣", "كيف يعمل النظام", "مسار الأمر من لحظة النظر أو النطق حتى دوران المحرك")

    pdf.heading("مسار البيانات الكامل", EMERALD)
    pdf.flow(
        [
            ("التقاط الإدخال", CYAN),
            ("التعرف والتحليل", CYAN),
            ("التحكيم والأمان", EMERALD),
            ("التغليف والإرسال", INDIGO),
            ("تنفيذ المحركات", AMBER),
        ],
        height=17,
    )
    pdf.bullets(
        [
            "١ — الإدخال|الكاميرا الأمامية تلتقط الإطارات، أو الميكروفون يلتقط الكلام، أو لوحة التحكم اليدوية للاختبار.",
            "٢ — التحليل|ML Kit يستخرج زوايا الرأس وبؤبؤ العينين، ومحرك الصوت يحوّل الكلام إلى حروف ثم إلى أمر.",
            "٣ — التحكيم|وحدة واحدة تدمج قنوات العين والرأس والصوت حسب الوضع المختار وتطبّق الفرملة والعتبات.",
            "٤ — الإرسال|تحويل الأمر إلى حزمة قصيرة وإرسالها عبر HTTP على المنفذ 80 أو TCP على 81 أو BLE.",
            "٥ — التنفيذ|ESP32 يتحقق من السلامة ثم يضبط إشارات الاتجاه وقيمة PWM لكل محرك عبر جسر L298N.",
        ]
    )

    pdf.heading("مكونات النظام الأربعة", CYAN)
    pdf.table(
        ["المكوّن", "الدور", "التقنيات"],
        [
            ["تطبيق الهاتف", "التقاط وتحليل وتحكيم وواجهة ثلاثية الأبعاد",
             "Flutter / ML Kit / speech_to_text"],
            ["عتاد الكرسي", "استقبال الأوامر وتشغيل المحركات بأمان",
             "ESP32 / L298N / MPU6050"],
            ["سيرفر الحاسوب", "مزامنة ومحاكاة وربط كاميرا الحاسوب",
             "Node.js / Python / OpenCV"],
            ["لوحة المحاكاة", "عرض وتشخيص بدون عتاد حقيقي", "React / Three.js"],
        ],
        widths=[38, 76, 64],
        align=["R", "R", "L"],
    )

    pdf.heading("التوأم الرقمي ثلاثي الأبعاد", INDIGO)
    pdf.para(
        "يعرض التطبيق مجسماً تشريحياً للرأس والرقبة مستخرجاً من نموذج حقيقي، ويتحرك "
        "بنفس زوايا الرأس المقاسة، مع مقلتين تتحركان مع بؤبؤ العين وجفون تغلق عند "
        "فرملة الرمش. الهدف من هذا العرض ليس الجمال فقط، بل أن يرى المستخدم نتيجة "
        "حركته قبل أن يراها في الكرسي، فيتعلم مقدار الحركة المطلوب لكل أمر."
    )
    pdf.callout(
        "لماذا التوأم الرقمي مهم للتدريب؟",
        "المستخدم يرى على الشاشة أين تقف عينه بالضبط، فيضبط نفسه دون مخاطرة، "
        "ويستطيع المرافق شرح الحركة المطلوبة أمام الشاشة بدلاً من تجربتها على الكرسي.",
        accent=INDIGO,
    )

    pdf.callout(
        "ماذا يحدث إذا تعذّرت قناة تحكم؟",
        "النظام لا يتوقف عن العمل: يمكن الانتقال بين العين والرأس والصوت أثناء الجلسة "
        "دون إعادة تشغيل، ويبقى زر الطوارئ متاحاً في كل الأوضاع على الشاشة وخارجها.",
        accent=CYAN,
    )
    # ==================================================== 4. المزايا
    pdf.section("٤", "المزايا التفصيلية", "قدرات التطبيق كما هي مبنية فعلياً في الإصدار الحالي")

    pdf.heading("١ تتبع العين والرأس على الهاتف", CYAN)
    pdf.bullets(
        [
            "قياس الزوايا|استخراج الميل الأمامي والجانبي والالتفاف لكل إطار مع تنعيم يمنع الاهتزاز.",
            "بؤبؤ العين|حساب مركز البؤبؤ داخل حدود العين بعد قصّها لتقليل أثر الجفن والضوء.",
            "فرملة الرمش|إغلاق العينين لمدة قصيرة يُفهم كأمر توقف، مع مهلة صغيرة تتجاوز الرمش الطبيعي.",
            "معايرة فورية|زر واحد يعتبر وضعك الحالي نقطة الصفر، فلا تحتاج تثبيت الرأس بوضع محدد.",
            "معاينة عائمة|نافذة كاميرا صغيرة فوق الشاشة ترسم الوجه والعينين وخط النظر لتصحيح الوضع.",
        ]
    )

    pdf.heading("٢ التحكم الصوتي بالعربية والإنجليزية", AMBER)
    pdf.para(
        "يعمل التعرف على الكلام داخل الهاتف، ويقبل العبارات المنطوقة بعد تجاهل التشكيل "
        "واختلاف رسم الهمزات والتاء المربوطة، فكلمات أمام وامام وأَمَام تُقبل جميعاً. "
        "وتُرفض العبارات المنفية من مثل: لا توقف، تجنّباً لأي تفسير خاطئ."
    )
    pdf.table(
        ["المجموعة", "أمثلة عربية", "English", "الأثر"],
        [
            ["القيادة", "تقدم للأمام / رجوع / يمين / يسار", "forward / back / left / right", "تشغيل المحركات"],
            ["التوقف", "توقف / قف / فرملة", "stop / halt / brake", "إيقاف فوري"],
            ["الطوارئ", "طوارئ / إلغاء الطوارئ", "emergency / cancel", "قفل أو فك القفل"],
            ["الضبط", "تصفير / توسيط", "calibrate / reset", "معايرة وتوسيط"],
            ["السرعة", "أسرع / أبطأ", "faster / slower", "تعديل السرعة القصوى"],
            ["الأوضاع", "وضع الصوت / العين / الرأس", "voice / eye / head mode", "تبديل التحكيم"],
        ],
        widths=[24, 62, 54, 38],
        align=["R", "R", "L", "R"],
        font_size=8.8,
    )

    pdf.heading("٣ الاتصال المباشر بالعتاد", EMERALD)
    pdf.bullets(
        [
            "بروتوكول HTTP على المنفذ 80|مناسب للشبكات البسيطة، ويستخدم المسارين /cmd و /status.",
            "قناة TCP على المنفذ 81|دائمة سريعة الاستجابة تنقل الحزم في أجزاء من الثانية.",
            "الاتصال عبر Bluetooth BLE|بديل عند غياب شبكة Wi-Fi، متوافق مع وحدات UART الشائعة.",
            "وضع المحاكاة|اختبار كامل للمنطق والحزم دون توصيل أي عتاد.",
        ]
    )

    pdf.heading("٤ التشخيص والمزامنة", INDIGO)
    pdf.bullets(
        [
            "الحزمة الظاهرة|تُعرض الحزمة المرسلة نصاً على الشاشة بنفس الصيغة التي يستقبلها المتحكم.",
            "سجل الأوامر|كل تغيير في أمر القيادة يُسجّل مع وقته والقناة التي أصدرته.",
            "المزامنة|إمكانية إرسال حركة الهاتف إلى محاكي الحاسوب لمراقبة الجلسة من شاشة كبيرة.",
        ]
    )

    pdf.callout(
        "سيناريو استخدام يومي",
        "يستيقظ المستخدم ويضع الهاتف أمامه، يضغط تصفير لاعتبار جلسته الحالية نقطة الصفر، "
        "ثم ينطق كلمة تقدم فيبدأ الكرسي بالحركة، ويستخدم ميل الرأس للانحراف يميناً أو يساراً، "
        "وعندما يريد التوقف ينطق كلمة توقف أو يغمض عينيه لحظة. كل أمر ينتهي تلقائياً إن لم يتجدد.",
        accent=AMBER,
    )
    # ==================================================== 5. الأمان
    pdf.section("٥", "الأمان والموثوقية", "ما الذي يمنع أن يتحرك الكرسي بلا قصد؟")

    pdf.para(
        "الكرسي المتحرك يزن أكثر من مئة كيلوغرام مع المستخدم، لذلك بُني النظام على مبدأ "
        "التوقف هو الوضع الافتراضي. أي قناة تحكم لا تثبت أمرها باستمرار يعني أن "
        "الأمر سقط، وسقوط الأمر يعني توقفاً وليس استمراراً."
    )

    pdf.heading("طبقات الحماية الأربع", RED)
    pdf.table(
        ["الطبقة", "آلية العمل", "النتيجة"],
        [
            ["زر الطوارئ", "زر عائم على الشاشة وزر فعلي على العتاد", "إيقاف فوري وقفل الحركة"],
            ["فرملة العين", "إغلاق العينين لأكثر من مهلة قصيرة", "توقف تلقائي"],
            ["مهلة الأمر الصوتي", "الأمر صالح لثوانٍ محددة فقط ثم يُلغى", "لا قيادة بأمر قديم"],
            ["مؤقت العتاد", "ESP32 يتوقف إن لم يصل أمر خلال ثلاث ثوانٍ", "أمان عند انقطاع الشبكة"],
        ],
        widths=[34, 78, 66],
        align=["R", "R", "R"],
    )

    pdf.heading("قيود إضافية مبنية في الكود", AMBER)
    pdf.bullets(
        [
            "حد السرعة|أقصى قيمة PWM قابلة للتعديل من الإعدادات، مع حد أدنى لبدء الحركة.",
            "عكس أبطأ|الرجوع للخلف محدود بجزء من سرعة التقدم لتقليل خطر السقوط.",
            "عتبة ومهلة|لا يُصدر الأمر إلا بعد تجاوز زاوية محددة، وتُهمل الحركات الصغيرة.",
            "فصل القنوات|وضع الصوت لا يتأثر بفرملة العين حتى لا تتعارض القناتان.",
        ]
    )

    pdf.callout(
        "قاعدة التصميم",
        "لا توجد حالة في النظام تُبقي المحرك دائراً بلا أمر جديد. كل مسار انقطاع — "
        "شبكة، كاميرا، ميكروفون، أو تطبيق — ينتهي إلى توقف آمن.",
        accent=RED,
    )

    # ============================================ 6. الاختبار والتشغيل
    pdf.section("٦", "الاختبار والتشغيل", "كيف تتأكد أن النسخة سليمة؟ وكيف تثبتها؟")

    pdf.heading("ما يتم فحصه آلياً عند كل تحديث", EMERALD)
    pdf.bullets(
        [
            "التحليل الساكن|فحص كامل لكود التطبيق والتأكد من عدم وجود أخطاء أو تحذيرات.",
            "اختبارات الوحدة|التحقق من منطق التحكيم، والأوامر الصوتية، وبروتوكولات الحزم، والمعايرة.",
            "بناء نسخة الإصدار|إنشاء ملف APK فعلي قابل للتثبيت على الهاتف.",
            "فحص الضغط|التأكد من أن محرك التعرف على الوجه لم يُحذف أثناء تحسين الحجم.",
            "فحص الأذونات|التأكد من وجود إذن الميكروفون وخدمة التعرف على الصوت في الحزمة النهائية.",
        ]
    )

    pdf.heading("خطوات التثبيت للمستخدم", CYAN)
    pdf.bullets(
        [
            "١ — التحميل|تنزيل ملف APK من صفحة الإصدارات في المستودع.",
            "٢ — التثبيت|السماح بتثبيت التطبيقات من خارج المتجر عند الطلب.",
            "٣ — الأذونات|منح الكاميرا والميكروفون والموقع عند أول استخدام.",
            "٤ — الاتصال|إدخال عنوان الكرسي ثم الضغط على اتصال حتى يتحول المؤشر للأخضر.",
            "٥ — المعايرة|تثبيت وضع الجلوس ثم الضغط على زر التصفير لاعتباره نقطة الصفر.",
            "٦ — البدء|اختيار القناة المطلوبة: العين أو الرأس أو الصوت، ثم بدء القيادة.",
        ]
    )

    pdf.heading("نصائح لاستخدام أفضل", INDIGO)
    pdf.bullets(
        [
            "الإضاءة|تجنّب الضوء القوي خلف الرأس لأنه يفسد قراءة العين.",
            "المسافة|تثبيت الهاتف على مسافة ثابتة أمام الوجه لتحسين دقة الزوايا.",
            "الصوت|استخدام كلمة تنبيه اختيارية لمنع الأوامر العشوائية في الأماكن المزدحمة.",
            "التدريب|البدء بوضع المحاكاة للتأقلم مع مقدار الحركة قبل تشغيل المحركات.",
        ]
    )

    # ==================================================== 7. الخاتمة
    pdf.section("٧", "الخلاصة وخارطة التطوير", "إلى أين يمكن أن يتوسع المشروع؟")

    pdf.para(
        "يحوّل هذا المشروع كرسياً كهربائياً عادياً إلى كرسي يمكن قيادته بالعين أو الرأس "
        "أو الصوت، عبر هاتف واحد وبمكونات إضافية محدودة، مع فصل واضح بين واجهة التحكم "
        "وعتاد التشغيل، وأمان يعتمد على فكرة واحدة: لا حركة بدون أمر جديد."
    )

    pdf.heading("تطويرات مقترحة لاحقاً", EMERALD)
    pdf.bullets(
        [
            "تجريب ميداني|قياس زمن الاستجابة ونسبة الأخطاء مع مستخدمين حقيقيين في مركز تأهيل.",
            "تعلم العادات|اقتراح مقدار الحركة المناسب لكل مستخدم بعد أسبوع من الاستخدام.",
            "قيادة تلقائية|دمج حساسات مسافة لوقف الكرسي قبل الاصطدام أو السقوط.",
            "واجهة المرافق|تطبيق مصاحب يتابع حالة الكرسي ويستقبل نداء استغاثة.",
            "دعم لغات|إضافة لغات أخرى لنفس محرك الأوامر دون تغيير منطق التحكيم.",
        ]
    )

    pdf.callout(
        "الرسالة النهائية",
        "التقنية هنا ليست غاية، بل وسيلة لاستعادة شيء واحد: أن يتحرك الشخص إلى حيث "
        "يريد، بنفسه، وبأمان.",
        accent=EMERALD,
    )

    pdf.heading("الملفات المرجعية في المستودع", CYAN)
    pdf.table(
        ["المحتوى", "المسار"],
        [
            ["تطبيق الهاتف: التحكم، التوأم الرقمي، الصوت، الإعدادات", "flutter_app/"],
            ["برنامج ESP32: HTTP و TCP والسلامة والمحركات", "Chair_WiFi_Full.ino"],
            ["تتبع العين على الحاسوب عبر كاميرا خارجية", "eye_tracker.py"],
            ["سيرفر المزامنة والوسيط بين الحاسوب والهاتف", "server.ts"],
            ["لوحة المحاكاة ثلاثية الأبعاد على المتصفح", "src/"],
        ],
        widths=[112, 66],
        align=["R", "L"],
    )

    pdf.output(OUTPUT)
    print(f"PDF written: {OUTPUT} ({os.path.getsize(OUTPUT)/1024:.0f} KB)")


if __name__ == "__main__":
    build()
