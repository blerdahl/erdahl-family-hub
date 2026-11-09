#!/usr/bin/env python3
"""Dev-only design preview for the BrightDoor pediatrician report and baby
book PDFs. NOT part of the Xcode target — this exists purely so the PDF
layout can be reviewed on a machine without Xcode/iOS, using reportlab to
approximate the same layout constants, palette, logo geometry, and page
chrome as `BrandPDFKit.swift` / `DataExportService.swift`. Run it, then (if
`pdftoppm` is available) look at the rendered PNGs to judge the design.

Usage: python3 scripts/pdf_preview.py [output_dir]
"""
from __future__ import annotations

import math
import os
import sys
from dataclasses import dataclass, field

from reportlab.lib.colors import Color
from reportlab.pdfgen import canvas as pdfcanvas
from reportlab.pdfbase.pdfmetrics import stringWidth

# MARK: - Page geometry (mirrors BrandPDFKit.swift)

PAGE_W, PAGE_H = 612.0, 792.0
MARGIN = 50.0
HEADER_H = 44.0
FOOTER_H = 26.0
CONTENT_W = PAGE_W - MARGIN * 2
CONTENT_TOP = MARGIN + HEADER_H
CONTENT_BOTTOM = PAGE_H - MARGIN - FOOTER_H


def RY(y_top_down: float) -> float:
    """reportlab's origin is bottom-left/y-up; our layout logic is
    top-down. Convert once, here, so every other helper can stay top-down
    like the Swift layout code."""
    return PAGE_H - y_top_down


# MARK: - Brand palette (hex values from the task spec / sampled from AppIcon.png)

def hexcolor(h: str, alpha: float = 1.0) -> Color:
    h = h.lstrip("#")
    r, g, b = int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255
    return Color(r, g, b, alpha=alpha)


CREAM = hexcolor("F7F2EA")
PAPER = hexcolor("FFFFFF")
SLATE = hexcolor("3E4A52")
SAGE = hexcolor("7B9E7F")
AMBER = hexcolor("DE9B4C")
TERRACOTTA = hexcolor("C75740")
MAUVE = hexcolor("8C6B7D")
SLATE_MUTED = hexcolor("3E4A52", 0.62)
SLATE_FAINT = hexcolor("3E4A52", 0.38)
HAIRLINE = hexcolor("3E4A52", 0.14)


def tint(c: Color, alpha: float) -> Color:
    return Color(c.red, c.green, c.blue, alpha=alpha)


# MARK: - Fonts. reportlab ships Times (serif, stands in for the app's New
# York serif headings) and Helvetica (sans, stands in for San Francisco).

SERIF = "Times-Bold"
SERIF_REGULAR = "Times-Roman"
SERIF_ITALIC = "Times-Italic"
SANS = "Helvetica"
SANS_BOLD = "Helvetica-Bold"
SANS_OBLIQUE = "Helvetica-Oblique"

F_COVER_TITLE = (SERIF, 36)
F_PAGE_TITLE = (SERIF, 21)
F_CHAPTER_TITLE = (SERIF, 19)
F_SECTION_LABEL = (SANS_BOLD, 9.5)
F_TILE_VALUE = (SANS_BOLD, 19)
F_TILE_LABEL = (SANS_BOLD, 7.8)
F_TABLE_HEADER = (SANS_BOLD, 8.6)
F_TABLE_BODY = (SANS, 9.3)
F_BODY = (SANS, 10.2)
F_CAPTION = (SANS, 8.3)
F_NOTE = (SANS_OBLIQUE, 9.3)
F_WORDMARK = (SANS_BOLD, 11.5)
F_KV_LABEL = (SANS_BOLD, 8.8)
F_KV_VALUE = (SANS, 9.6)


# MARK: - BrightDoor logo mark geometry, fit by sampling AppIcon.png
# (see scripts/_fit_icon* throwaway analysis during design). Coordinates are
# in a 1024x1024 icon space, top-down (y increases downward), matching the
# source PNG's pixel space.

ICON_SIZE = 1024.0
SUN_CENTER = (512.0, 430.0)
SUN_RADIUS = 200.0
SUN_RING_RADIUS = 158.0
SUN_RING_WIDTH = 13.0
SUN_RING_DASH = 24.0
SAGE_CENTER = (262.0, 1000.0)
SAGE_RADIUS = 354.0
TERRACOTTA_CENTER = (785.0, 1029.0)
TERRACOTTA_RADIUS = 357.0
MAUVE_CENTER = (512.0, 1247.0)
MAUVE_RADIUS = 368.0
MAUVE_CREST_RADIUS = 375.5
MAUVE_CREST_WIDTH = 14.0
MAUVE_CREST_DASH = 20.0
# measured arc span (atan2 degrees, y-down convention): -125 to -55,
# i.e. +-35 degrees either side of straight up.
MAUVE_CREST_HALF_ANGLE = 35.0


def draw_logo(c: pdfcanvas.Canvas, x: float, y: float, size: float, corner_ratio: float = 0.22):
    """Draws the BrightDoor mark into a `size`x`size` square whose
    bottom-left corner is (x, y) in reportlab coordinates, clipped to a
    rounded square. Faithful vector reproduction of
    Assets.xcassets/AppIcon.appiconset/AppIcon.png (sun + three hills).
    """
    scale = size / ICON_SIZE

    def P(px: float, py: float) -> tuple[float, float]:
        return (x + px * scale, y + size - py * scale)

    def L(v: float) -> float:
        return v * scale

    c.saveState()
    p = c.beginPath()
    p.roundRect(x, y, size, size, size * corner_ratio)
    c.clipPath(p, stroke=0, fill=0)

    c.setFillColor(CREAM)
    c.rect(x, y, size, size, stroke=0, fill=1)

    # back hills
    cx, cy = P(*SAGE_CENTER)
    c.setFillColor(SAGE)
    c.circle(cx, cy, L(SAGE_RADIUS), stroke=0, fill=1)

    cx, cy = P(*TERRACOTTA_CENTER)
    c.setFillColor(TERRACOTTA)
    c.circle(cx, cy, L(TERRACOTTA_RADIUS), stroke=0, fill=1)

    # sun + dashed inner ring
    cx, cy = P(*SUN_CENTER)
    c.setFillColor(AMBER)
    c.circle(cx, cy, L(SUN_RADIUS), stroke=0, fill=1)
    c.setStrokeColor(CREAM)
    c.setLineWidth(max(L(SUN_RING_WIDTH), 0.6))
    c.setDash([max(L(SUN_RING_DASH), 1.2), max(L(SUN_RING_DASH), 1.2)])
    c.circle(cx, cy, L(SUN_RING_RADIUS), stroke=1, fill=0)
    c.setDash([])

    # front hill (overlaps both), with dashed crest arc along its top edge
    cx, cy = P(*MAUVE_CENTER)
    c.setFillColor(MAUVE)
    c.circle(cx, cy, L(MAUVE_RADIUS), stroke=0, fill=1)

    r = L(MAUVE_CREST_RADIUS)
    c.setStrokeColor(CREAM)
    c.setLineWidth(max(L(MAUVE_CREST_WIDTH), 0.6))
    c.setDash([max(L(MAUVE_CREST_DASH), 1.0), max(L(MAUVE_CREST_DASH), 1.0)])
    start = 90 - MAUVE_CREST_HALF_ANGLE
    extent = MAUVE_CREST_HALF_ANGLE * 2
    c.arc(cx - r, cy - r, cx + r, cy + r, start, extent)
    c.setDash([])

    c.restoreState()


def draw_hill_band(c: pdfcanvas.Canvas, x: float, y_bottom: float, width: float, height: float):
    """A wide crop of the same three hills (no sun, no square clip) for the
    baby book cover's horizon motif. `y_bottom` is the band's bottom edge in
    reportlab coordinates; the band's visible height is `height`."""
    scale = width / ICON_SIZE

    def P(px: float, py: float) -> tuple[float, float]:
        return (x + px * scale, y_bottom + (ICON_SIZE - py) * scale)

    def L(v: float) -> float:
        return v * scale

    c.saveState()
    p = c.beginPath()
    p.rect(x, y_bottom, width, height)
    c.clipPath(p, stroke=0, fill=0)

    cx, cy = P(*SAGE_CENTER)
    c.setFillColor(SAGE)
    c.circle(cx, cy, L(SAGE_RADIUS), stroke=0, fill=1)

    cx, cy = P(*TERRACOTTA_CENTER)
    c.setFillColor(TERRACOTTA)
    c.circle(cx, cy, L(TERRACOTTA_RADIUS), stroke=0, fill=1)

    cx, cy = P(*MAUVE_CENTER)
    c.setFillColor(MAUVE)
    c.circle(cx, cy, L(MAUVE_RADIUS), stroke=0, fill=1)

    r = L(MAUVE_CREST_RADIUS)
    c.setStrokeColor(CREAM)
    c.setLineWidth(max(L(MAUVE_CREST_WIDTH), 0.6))
    c.setDash([max(L(MAUVE_CREST_DASH), 1.0), max(L(MAUVE_CREST_DASH), 1.0)])
    start = 90 - MAUVE_CREST_HALF_ANGLE
    extent = MAUVE_CREST_HALF_ANGLE * 2
    c.arc(cx - r, cy - r, cx + r, cy + r, start, extent)
    c.setDash([])

    c.restoreState()


# MARK: - Text helpers

def wrap_text(text: str, font: tuple[str, float], max_width: float) -> list[str]:
    font_name, font_size = font
    words = text.split()
    if not words:
        return [""]
    lines: list[str] = []
    current = words[0]
    for word in words[1:]:
        trial = current + " " + word
        if stringWidth(trial, font_name, font_size) <= max_width:
            current = trial
        else:
            lines.append(current)
            current = word
    lines.append(current)
    return lines


def line_height(font: tuple[str, float]) -> float:
    return font[1] * 1.32


# MARK: - Document: paginating canvas with consistent chrome, mirrors
# BrandPDFKit.BrandPDFCanvas in the Swift implementation.

class Doc:
    def __init__(self, path: str, document_title: str, child_name: str, generated_text: str, accent: Color):
        self.path = path
        self.document_title = document_title
        self.child_name = child_name
        self.generated_text = generated_text
        self.accent = accent
        self.c = pdfcanvas.Canvas(path, pagesize=(PAGE_W, PAGE_H))
        self.page_number = 0
        self.total_pages = 1  # overwritten by render_two_pass
        self.y = CONTENT_TOP
        self._suppress_chrome_once = False

    # -- paging --
    def begin_page(self, chrome: bool = True):
        if self.page_number > 0:
            self.c.showPage()
        self.page_number += 1
        self.y = CONTENT_TOP
        if chrome:
            self._draw_header()
            self._draw_footer()

    def ensure_space(self, height: float):
        if self.y + height > CONTENT_BOTTOM:
            self.begin_page()

    def spacing(self, amount: float):
        self.y += amount

    def finish(self):
        self.c.showPage()
        self.c.save()

    # -- chrome --
    def _draw_header(self):
        c = self.c
        logo_size = 24.0
        logo_y_top = MARGIN
        draw_logo(c, MARGIN, RY(logo_y_top + logo_size), logo_size)

        text_x = MARGIN + logo_size + 10
        c.setFillColor(SLATE)
        c.setFont(*F_WORDMARK)
        c.drawString(text_x, RY(logo_y_top + 10), "BrightDoor")
        c.setFillColor(SLATE_MUTED)
        c.setFont(SANS, 8.6)
        c.drawString(text_x, RY(logo_y_top + 21), self.document_title)

        c.setFillColor(self.accent)
        c.setFont(SANS_BOLD, 9.5)
        c.drawRightString(PAGE_W - MARGIN, RY(logo_y_top + 15), self.child_name)

        rule_y = MARGIN + HEADER_H - 8
        c.setStrokeColor(HAIRLINE)
        c.setLineWidth(0.75)
        c.line(MARGIN, RY(rule_y), PAGE_W - MARGIN, RY(rule_y))

    def _draw_footer(self):
        c = self.c
        rule_y = PAGE_H - MARGIN - FOOTER_H + 9
        c.setStrokeColor(HAIRLINE)
        c.setLineWidth(0.75)
        c.line(MARGIN, RY(rule_y), PAGE_W - MARGIN, RY(rule_y))

        text_y = PAGE_H - MARGIN - 7
        c.setFillColor(SLATE_FAINT)
        c.setFont(SANS, 7.6)
        left = f"BrightDoor  ·  {self.child_name}  ·  {self.generated_text}"
        c.drawString(MARGIN, RY(text_y), left)
        c.drawRightString(PAGE_W - MARGIN, RY(text_y), f"Page {self.page_number} of {self.total_pages}")

    # -- content primitives --
    def text(self, s: str, font: tuple[str, float], color: Color = SLATE, spacing: float = 4.0, x: float | None = None, width: float | None = None):
        width = width if width is not None else CONTENT_W
        x = x if x is not None else MARGIN
        lines = wrap_text(s, font, width)
        lh = line_height(font)
        block_h = lh * len(lines)
        self.ensure_space(block_h + spacing)
        c = self.c
        c.setFillColor(color)
        c.setFont(*font)
        ty = self.y
        for line in lines:
            c.drawString(x, RY(ty + font[1]), line)
            ty += lh
        self.y += block_h + spacing

    def section_header(self, title: str, accent: Color = SAGE):
        self.ensure_space(22)
        c = self.c
        marker_w = 3.2
        c.setFillColor(accent)
        c.rect(MARGIN, RY(self.y + 13), marker_w, 11, stroke=0, fill=1)
        c.setFont(*F_SECTION_LABEL)
        c.setFillColor(SLATE)
        c.drawString(MARGIN + marker_w + 7, RY(self.y + 10), title.upper())
        rule_y = self.y + 17
        c.setStrokeColor(HAIRLINE)
        c.setLineWidth(0.75)
        c.line(MARGIN + marker_w + 7, RY(rule_y), PAGE_W - MARGIN, RY(rule_y))
        self.y += 24

    def stat_tiles(self, tiles: list[tuple[str, str, Color]], columns: int = 3):
        gap = 10.0
        tile_w = (CONTENT_W - gap * (columns - 1)) / columns
        tile_h = 54.0
        rows = math.ceil(len(tiles) / columns)
        self.ensure_space(tile_h * rows + gap * (rows - 1))
        c = self.c
        for i, (value, label, accent) in enumerate(tiles):
            col = i % columns
            row = i // columns
            tx = MARGIN + col * (tile_w + gap)
            ty = self.y + row * (tile_h + gap)
            c.setFillColor(tint(accent, 0.12))
            p = c.beginPath()
            p.roundRect(tx, RY(ty + tile_h), tile_w, tile_h, 11)
            c.drawPath(p, stroke=0, fill=1)
            c.setFillColor(accent)
            c.rect(tx, RY(ty + tile_h), 3, tile_h, stroke=0, fill=1)
            c.setFillColor(SLATE)
            c.setFont(*F_TILE_VALUE)
            c.drawString(tx + 14, RY(ty + 30), value)
            c.setFillColor(SLATE_MUTED)
            c.setFont(*F_TILE_LABEL)
            label_lines = wrap_text(label.upper(), F_TILE_LABEL, tile_w - 20)
            ly = ty + 42
            for ll in label_lines[:2]:
                c.drawString(tx + 14, RY(ly), ll)
                ly += 9.5
        self.y += tile_h * rows + gap * (rows - 1) + 14

    def table(self, headers: list[str], rows: list[list[str]], col_fracs: list[float], accent: Color = SAGE, empty_text: str = "Nothing logged yet."):
        header_h = 20.0
        row_min_h = 18.0
        widths = [CONTENT_W * f for f in col_fracs]
        xs = [MARGIN]
        for w in widths[:-1]:
            xs.append(xs[-1] + w)

        def draw_header():
            c = self.c
            c.setFillColor(tint(accent, 0.16))
            c.rect(MARGIN, RY(self.y + header_h), CONTENT_W, header_h, stroke=0, fill=1)
            c.setFont(*F_TABLE_HEADER)
            c.setFillColor(SLATE)
            for x, w, h in zip(xs, widths, headers):
                c.drawString(x + 8, RY(self.y + 13), h.upper())
            self.y += header_h

        if not rows:
            self.ensure_space(header_h + row_min_h + 14)
            draw_header()
            c = self.c
            c.setFont(*F_CAPTION)
            c.setFillColor(SLATE_MUTED)
            c.drawString(MARGIN + 8, RY(self.y + 13), empty_text)
            self.y += row_min_h + 10
            return

        self.ensure_space(header_h + row_min_h)
        draw_header()

        for i, row in enumerate(rows):
            cell_lines = [wrap_text(val, F_TABLE_BODY, w - 16) for val, w in zip(row, widths)]
            n_lines = max(len(cl) for cl in cell_lines)
            row_h = max(row_min_h, line_height(F_TABLE_BODY) * n_lines + 8)
            if self.y + row_h > CONTENT_BOTTOM:
                self.begin_page()
                draw_header()
            c = self.c
            if i % 2 == 1:
                c.setFillColor(tint(accent, 0.07))
                c.rect(MARGIN, RY(self.y + row_h), CONTENT_W, row_h, stroke=0, fill=1)
            c.setFont(*F_TABLE_BODY)
            c.setFillColor(SLATE)
            for x, w, lines in zip(xs, widths, cell_lines):
                ty = self.y + 13
                for line in lines:
                    c.drawString(x + 8, RY(ty), line)
                    ty += line_height(F_TABLE_BODY)
            self.y += row_h
        c = self.c
        c.setStrokeColor(HAIRLINE)
        c.setLineWidth(0.75)
        c.line(MARGIN, RY(self.y), PAGE_W - MARGIN, RY(self.y))
        self.y += 14

    def key_value_rows(self, pairs: list[tuple[str, str]]):
        row_h = 16.0
        self.ensure_space(row_h * len(pairs))
        c = self.c
        label_w = CONTENT_W * 0.34
        for label, value in pairs:
            c.setFont(*F_KV_LABEL)
            c.setFillColor(SLATE_MUTED)
            c.drawString(MARGIN, RY(self.y + 11), label.upper())
            c.setFont(*F_KV_VALUE)
            c.setFillColor(SLATE)
            lines = wrap_text(value, F_KV_VALUE, CONTENT_W - label_w)
            ty = self.y
            for line in lines:
                if ty != self.y and ty + 11 > CONTENT_BOTTOM:
                    self.begin_page()
                    ty = self.y
                c.drawString(MARGIN + label_w, RY(ty + 11), line)
                ty += line_height(F_KV_VALUE)
            self.y = max(self.y + row_h, ty)
        self.spacing(6)

    def bar_chart(self, title: str, bars: list[tuple[str, float, Color]]):
        """Horizontal bar chart; mirrors BrandPDFCanvas.barChart."""
        row_h, row_gap, title_block = 12.0, 8.0, 18.0
        self.ensure_space(title_block + len(bars) * row_h + (len(bars) - 1) * row_gap + 18)
        c = self.c
        c.setFont(SANS_BOLD, 8.6)
        c.setFillColor(SLATE_MUTED)
        c.drawString(MARGIN, RY(self.y + 9), title.upper())
        self.y += title_block
        label_w, value_w = 70.0, 44.0
        track_x = MARGIN + label_w
        track_w = CONTENT_W - label_w - value_w
        max_v = max((v for _, v, _ in bars), default=1) or 1
        for label, value, color in bars:
            c.setFont(SANS, 9.5)
            c.setFillColor(SLATE)
            c.drawString(MARGIN, RY(self.y + 9.5), label)
            c.setFillColor(tint(color, 0.14))
            p = c.beginPath()
            p.roundRect(track_x, RY(self.y + row_h), track_w, row_h, row_h / 2)
            c.drawPath(p, fill=1, stroke=0)
            if value > 0:
                c.setFillColor(color)
                p2 = c.beginPath()
                p2.roundRect(track_x, RY(self.y + row_h), max(track_w * value / max_v, row_h), row_h, row_h / 2)
                c.drawPath(p2, fill=1, stroke=0)
            c.setFont(SANS_BOLD, 9.5)
            c.setFillColor(SLATE)
            c.drawRightString(track_x + track_w + value_w, RY(self.y + 9.5), f"{value:g}")
            self.y += row_h + row_gap
        self.y += 18 - row_gap


def render_two_pass(build, path: str, document_title: str, child_name: str, generated_text: str, accent: Color, first_page_chrome: bool = True):
    """Runs `build(doc)` once to discard just to count pages, then again to
    the real file with the known total — mirrors the two-pass approach used
    in BrandPDFKit.swift so `Page X of Y` is accurate. `first_page_chrome`
    is False for the baby book, whose first page is a full-bleed cover with
    no header/footer."""
    probe_path = path + ".probe.pdf"
    probe = Doc(probe_path, document_title, child_name, generated_text, accent)
    probe.begin_page(chrome=first_page_chrome)
    build(probe)
    probe.finish()
    total = probe.page_number
    os.remove(probe_path)

    doc = Doc(path, document_title, child_name, generated_text, accent)
    doc.total_pages = total
    doc.begin_page(chrome=first_page_chrome)
    build(doc)
    doc.finish()


# MARK: - Sample data for "Jack", 15 days old

KID_NAME = "Jack"
GENERATED_DATE = "Nov 9, 2026"
BIRTHDAY = "Oct 25, 2026"
AGE_LABEL = "2 wks"
REPORT_RANGE = "Last 30 days"


def build_pediatrician(doc: Doc):
    # Title block
    doc.text(f"{KID_NAME}’s Health Summary", F_PAGE_TITLE, color=SLATE, spacing=4)
    doc.text(f"Date of birth {BIRTHDAY}  ·  Age {AGE_LABEL}  ·  Report range: {REPORT_RANGE}", F_BODY, color=SLATE_MUTED, spacing=2)
    doc.text(
        f"Generated {GENERATED_DATE} by BrightDoor. General record only — not a substitute for clinical records or medical advice.",
        F_CAPTION, color=SLATE_FAINT, spacing=16
    )

    doc.stat_tiles([
        ("94", "Feeds logged", SAGE),
        ("182 oz", "Bottle total", AMBER),
        ("14h 20m", "Nursing total", TERRACOTTA),
        ("120", "Diapers logged", MAUVE),
        ("3", "Growth checks", SAGE),
        ("1", "Vaccine doses", AMBER),
    ], columns=3)

    doc.section_header("Growth", accent=SAGE)
    doc.table(
        ["Date", "Weight", "Length", "Head"],
        [
            ["Oct 25, 2026", "7 lb 8.0 oz · 3.40 kg", "20.0 in · 50.8 cm", "13.8 in · 35.1 cm"],
            ["Nov 1, 2026", "7 lb 14.0 oz · 3.57 kg", "20.3 in · 51.6 cm", "14.0 in · 35.6 cm"],
            ["Nov 8, 2026", "8 lb 6.0 oz · 3.80 kg", "20.6 in · 52.3 cm", "14.2 in · 36.1 cm"],
        ],
        col_fracs=[0.28, 0.28, 0.24, 0.20],
        accent=SAGE,
    )

    doc.section_header("Vaccines given", accent=AMBER)
    doc.table(
        ["Date", "Vaccine", "Dose", "Note"],
        [
            ["Oct 25, 2026", "Hepatitis B", "Dose 1", "Given at hospital before discharge"],
        ],
        col_fracs=[0.2, 0.28, 0.16, 0.36],
        accent=AMBER,
    )

    doc.section_header("Doctor visits", accent=TERRACOTTA)
    doc.table(
        ["Date", "Visit", "Note"],
        [
            ["Nov 1, 2026", "1-week well visit", "Feeding and weight gain on track"],
        ],
        col_fracs=[0.22, 0.32, 0.46],
        accent=TERRACOTTA,
    )

    doc.section_header(f"Feeding and diapers ({REPORT_RANGE})", accent=MAUVE)
    doc.key_value_rows([
        ("Feeds logged", "94 — 40 bottle, 54 nursing, 0 solids"),
        ("Bottle total", "182 oz across 38 feeds with a logged amount. 2 more bottle feeds had no amount logged and aren’t included in the total."),
        ("Nursing total", "14 hr 20 min across 50 feeds with a logged duration. 4 more nursing feeds had no duration logged and aren’t included in the total."),
    ])
    doc.bar_chart("Feeds by type", [
        ("Bottle", 40, AMBER),
        ("Nursing", 54, SAGE),
        ("Solids", 0, TERRACOTTA),
    ])
    doc.bar_chart("Diapers by type", [
        ("Wet", 45, SAGE),
        ("Dirty", 30, TERRACOTTA),
        ("Both", 40, MAUVE),
        ("Dry", 5, AMBER),
    ])
    doc.text(
        "Feeding and diaper source: BrightDoor logged here, merged with Jack’s Huckleberry account (an unofficial, read-only connection).",
        F_CAPTION, color=SLATE_FAINT, spacing=2
    )
    doc.text(
        "Counts reflect only what was logged — a feed or diaper that wasn’t logged isn’t counted as zero.",
        F_CAPTION, color=SLATE_FAINT, spacing=2
    )


# MARK: - Baby book sample content

def build_babybook(doc: Doc):
    _babybook_cover(doc)
    doc.begin_page()
    doc.section_header("Milestones", accent=AMBER)
    milestones = [
        ("Oct 25, 2026", "Birth", "First", "Born 7 lb 8 oz, 20.0 in. Welcome, Jack!", True),
        ("Oct 27, 2026", "2 days", "Weight", "7 lb 5 oz at hospital follow-up", False),
        ("Nov 1, 2026", "1 wk", "Doctor", "1-week well visit — feeding and weight gain on track", False),
        ("Nov 6, 2026", "12 days", "First", "First time holding his head up during tummy time", True),
    ]
    _entries(doc, milestones, accent=AMBER)

    doc.begin_page()
    doc.section_header("Memories", accent=MAUVE)
    memories = [
        ("Oct 26, 2026", "1 day", "First family photo", "Everyone home from the hospital together", True),
        ("Nov 3, 2026", "9 days", "Grandma’s visit", "Grandma Erdahl flew in to meet Jack", False),
        ("Nov 8, 2026", "2 wks", "Beach walk", "First trip outside, bundled up for a short walk", True),
    ]
    _entries(doc, memories, accent=MAUVE)


def _babybook_cover(doc: Doc):
    c = doc.c
    c.setFillColor(CREAM)
    c.rect(0, 0, PAGE_W, PAGE_H, stroke=0, fill=1)

    logo_size = 140.0
    logo_x = (PAGE_W - logo_size) / 2
    logo_y_top = 112.0
    draw_logo(c, logo_x, RY(logo_y_top + logo_size), logo_size)

    c.setFillColor(SLATE)
    c.setFont(SERIF, 40)
    title_y = logo_y_top + logo_size + 64
    c.drawCentredString(PAGE_W / 2, RY(title_y), f"{KID_NAME}’s Baby Book")

    c.setFont(SANS, 12)
    c.setFillColor(SLATE_MUTED)
    born_y = title_y + 26
    c.drawCentredString(PAGE_W / 2, RY(born_y), f"Born {BIRTHDAY}")

    c.setFont(SANS_BOLD, 9.5)
    c.setFillColor(TERRACOTTA)
    counts_y = born_y + 24
    c.drawCentredString(PAGE_W / 2, RY(counts_y), "4 MILESTONES  ·  3 MEMORIES")

    # A small ornament fills the generous whitespace between the title
    # block and the hill band with intention rather than leaving it bare.
    ornament_y = counts_y + 60
    rule_half = 46.0
    c.setStrokeColor(tint(SAGE, 0.55))
    c.setLineWidth(1)
    c.line(PAGE_W / 2 - rule_half, RY(ornament_y), PAGE_W / 2 - 10, RY(ornament_y))
    c.line(PAGE_W / 2 + 10, RY(ornament_y), PAGE_W / 2 + rule_half, RY(ornament_y))
    c.setFillColor(AMBER)
    c.circle(PAGE_W / 2, RY(ornament_y), 3.2, stroke=0, fill=1)

    c.setFont(SANS, 8)
    c.setFillColor(SLATE_FAINT)
    c.drawCentredString(PAGE_W / 2, RY(PAGE_H - 64), f"Made {GENERATED_DATE} with BrightDoor")

    band_h = 250.0
    draw_hill_band(c, 0, 0, PAGE_W, band_h)


def _entries(doc: Doc, items: list[tuple[str, str, str, str, bool]], accent: Color):
    for date_label, age_label, title, note, has_photo in items:
        header_h = 14.0
        title_h = line_height((SANS_BOLD, 11.5))
        text_w = CONTENT_W - 32 - (74 if has_photo else 0)
        note_lines = wrap_text(note, F_BODY, text_w)
        note_h = line_height(F_BODY) * len(note_lines)
        photo_h = 60.0 if has_photo else 0.0
        card_h = 14 + header_h + title_h + 4 + note_h + 14
        if has_photo:
            card_h = max(card_h, 14 + photo_h + 14)
        doc.ensure_space(card_h + 12)
        c = doc.c
        top = doc.y
        c.setFillColor(tint(accent, 0.07))
        p = c.beginPath()
        p.roundRect(MARGIN, RY(top + card_h), CONTENT_W, card_h, 10)
        c.drawPath(p, fill=1, stroke=0)
        c.setFillColor(accent)
        c.rect(MARGIN, RY(top + card_h), 3, card_h, stroke=0, fill=1)

        tx = MARGIN + 16
        ty = top + 14
        c.setFont(SANS_BOLD, 7.8)
        c.setFillColor(SLATE_MUTED)
        c.drawString(tx, RY(ty + 7), f"{date_label.upper()}   ·   {age_label.upper()}")
        ty += header_h + 4

        c.setFont(SANS_BOLD, 11.5)
        c.setFillColor(SLATE)
        c.drawString(tx, RY(ty + 9), title)
        ty += title_h + 2

        c.setFont(*F_BODY)
        c.setFillColor(SLATE)
        for line in note_lines:
            c.drawString(tx, RY(ty + 9), line)
            ty += line_height(F_BODY)

        if has_photo:
            px_, py_ = MARGIN + CONTENT_W - 16 - 58, top + 14
            c.setFillColor(tint(accent, 0.22))
            pp = c.beginPath()
            pp.roundRect(px_, RY(py_ + photo_h), 58, photo_h, 8)
            c.drawPath(pp, fill=1, stroke=0)
            c.setFont(SANS, 7)
            c.setFillColor(SLATE_MUTED)
            c.drawCentredString(px_ + 29, RY(py_ + photo_h / 2 + 3), "Photo")

        doc.y = top + card_h + 12


DEFAULT_OUT_DIR = "/workspace/brightdoor-runs/pdf-restyle"


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUT_DIR
    out_dir = os.path.abspath(out_dir)
    os.makedirs(out_dir, exist_ok=True)

    ped_path = os.path.join(out_dir, "pediatrician-preview.pdf")
    render_two_pass(build_pediatrician, ped_path, "Pediatrician Summary", KID_NAME, f"Generated {GENERATED_DATE}", SAGE)
    print(f"wrote {ped_path}")

    book_path = os.path.join(out_dir, "babybook-preview.pdf")
    render_two_pass(build_babybook, book_path, "Baby Book", KID_NAME, f"Generated {GENERATED_DATE}", MAUVE, first_page_chrome=False)
    print(f"wrote {book_path}")

    for name, path in [("pediatrician", ped_path), ("babybook", book_path)]:
        prefix = os.path.join(out_dir, f"{name}-page")
        ret = os.system(f'pdftoppm -png -r 144 "{path}" "{prefix}" >/dev/null 2>&1')
        if ret == 0:
            print(f"rendered PNGs for {name}")
        else:
            print(f"pdftoppm unavailable or failed for {name}; skipping PNG render")


if __name__ == "__main__":
    main()
