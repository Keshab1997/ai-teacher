#!/usr/bin/env python3
"""Builds the ready-made textbook-style drawings (Bangla + English labels).

Every picture: figure on the left, labels in a column on the right with a
leader line to the part. Output: assets/diagrams/<id>.svg
"""
from __future__ import annotations

import math
import os
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else "assets/diagrams"
W, H = 420, 240
INK = "#263238"
LEAD = "#78909C"
# The Bangla font ships no Latin glyphs: Latin letters/digits inside a Bangla
# label (CO2, A-T, ~) fall back to Roboto, which is always present on Android.
FONT = 'font-family="NotoSansBengali, Roboto"'
FONT_EN = 'font-family="Roboto"'


def label(bn: str, en: str, lx: float, ly: float, tx: float, ty: float, anchor: str = "start") -> str:
    """Bangla label at (lx, ly), English under it, a leader to (tx, ty)."""
    a = f' text-anchor="{anchor}"' if anchor != "start" else ""
    return (
        f'<line x1="{lx - 4:.0f}" y1="{ly - 4:.0f}" x2="{tx:.0f}" y2="{ty:.0f}" stroke="{LEAD}" stroke-width="1"/>'
        f'<circle cx="{tx:.0f}" cy="{ty:.0f}" r="2" fill="{LEAD}"/>'
        f'<text x="{lx:.0f}" y="{ly:.0f}" font-size="12" font-weight="bold" fill="{INK}" {FONT}{a}>{bn}</text>'
        f'<text x="{lx:.0f}" y="{ly + 11:.0f}" font-size="9.5" fill="#607D8B" {FONT_EN}{a}>{en}</text>'
    )


def text(bn: str, x: float, y: float, size: int = 12, weight: str = "bold", fill: str = INK, anchor: str = "start") -> str:
    a = f' text-anchor="{anchor}"' if anchor != "start" else ""
    w = f' font-weight="{weight}"' if weight else ""
    return f'<text x="{x:.0f}" y="{y:.0f}" font-size="{size}"{w} fill="{fill}" {FONT}{a}>{bn}</text>'


_NUM = r"-?\d+(?:\.\d+)?"


def _head(x: float, y: float, dx: float, dy: float, color: str) -> str:
    """A filled triangle at (x, y) pointing along (dx, dy)."""
    import math
    n = math.hypot(dx, dy) or 1.0
    ux, uy = dx / n, dy / n
    length, half = 7.0, 3.5
    bx, by = x - ux * length, y - uy * length
    px, py = -uy * half, ux * half
    return (f'<polygon points="{x:.1f},{y:.1f} {bx + px:.1f},{by + py:.1f} '
            f'{bx - px:.1f},{by - py:.1f}" fill="{color}"/>')


def bake_arrows(body: str) -> str:
    """flutter_svg (vector_graphics) ignores <marker>: every `marker-end`
    arrow is replaced by its line/path plus an explicit filled head."""
    import re
    colours = dict(re.findall(r'arrow_defs\("(\w+)",\s*"(#[0-9A-Fa-f]{6})"\)', body))
    body = re.sub(r'<defs><marker.*?</marker></defs>', '', body)

    def line(m: re.Match) -> str:
        attrs = dict(re.findall(r'(\w[\w-]*)="([^"]*)"', m.group(0)))
        x1, y1, x2, y2 = (float(attrs[k]) for k in ("x1", "y1", "x2", "y2"))
        cid = re.search(r'url\(#(\w+)\)', attrs["marker-end"]).group(1)
        colour = colours.get(cid, attrs.get("stroke", INK))
        import math
        n = math.hypot(x2 - x1, y2 - y1) or 1.0
        ux, uy = (x2 - x1) / n, (y2 - y1) / n
        sx, sy = x2 - ux * 5, y2 - uy * 5  # line stops under the head
        extra = " ".join(f'{k}="{v}"' for k, v in attrs.items()
                         if k not in ("x1", "y1", "x2", "y2", "marker-end"))
        return (f'<line x1="{x1:g}" y1="{y1:g}" x2="{sx:.1f}" y2="{sy:.1f}" {extra}/>'
                + _head(x2, y2, x2 - x1, y2 - y1, colour))

    def path(m: re.Match) -> str:
        attrs = dict(re.findall(r'(\w[\w-]*)="([^"]*)"', m.group(0)))
        cid = re.search(r'url\(#(\w+)\)', attrs["marker-end"]).group(1)
        colour = colours.get(cid, attrs.get("stroke", INK))
        nums = [float(v) for v in re.findall(_NUM, attrs["d"])]
        pts = list(zip(nums[0::2], nums[1::2]))
        (px, py), (x, y) = pts[-2], pts[-1]
        extra = " ".join(f'{k}="{v}"' for k, v in attrs.items() if k != "marker-end")
        return f'<path {extra}/>' + _head(x, y, x - px, y - py, colour)

    body = re.sub(r'<line [^>]*marker-end="url\(#\w+\)"\s*/>', line, body)
    body = re.sub(r'<path [^>]*marker-end="url\(#\w+\)"\s*/>', path, body)
    return body


def wrap(body: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}">\n'
        + bake_arrows(body.strip())
        + "\n</svg>\n"
    )


def arrow_defs(cid: str, color: str = INK) -> str:
    return (
        f'<defs><marker id="{cid}" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" '
        f'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="{color}"/></marker></defs>'
    )


# ---------------------------------------------------------------- plant cell
def plant_cell() -> str:
    b = []
    b.append('<rect x="15" y="28" width="195" height="186" rx="18" fill="#C8E6C9" stroke="#2E7D32" stroke-width="5"/>')
    b.append('<rect x="22" y="35" width="181" height="172" rx="14" fill="#F1F8E9" stroke="#66BB6A" stroke-width="1.5"/>')
    b.append('<ellipse cx="150" cy="95" rx="38" ry="32" fill="#E3F2FD" stroke="#42A5F5" stroke-width="1.5"/>')
    b.append('<circle cx="68" cy="118" r="24" fill="#D1C4E9" stroke="#5E35B1" stroke-width="1.5"/>')
    b.append('<circle cx="68" cy="118" r="8" fill="#9575CD"/>')
    b.append('<g fill="#81C784" stroke="#2E7D32" stroke-width="1.2">')
    for cx, cy, rot in [(45, 58, -20), (176, 166, 25), (44, 182, 15), (122, 190, -10), (186, 52, 30)]:
        b.append(f'<ellipse cx="{cx}" cy="{cy}" rx="14" ry="7" transform="rotate({rot} {cx} {cy})"/>')
    b.append('</g>')
    b.append('<g fill="#FFCCBC" stroke="#D84315" stroke-width="1.2">')
    b.append('<ellipse cx="120" cy="145" rx="12" ry="6"/>')
    b.append('<ellipse cx="58" cy="163" rx="12" ry="6" transform="rotate(-30 58 163)"/>')
    b.append('</g>')
    b.append(text("উদ্ভিদ কোষ", 60, 18, 13))
    labels = [
        ("কোষপ্রাচীর", "Cell wall", 236, 40, 212, 62),
        ("কোষঝিল্লি", "Cell membrane", 236, 64, 203, 80),
        ("ভ্যাকুওল", "Vacuole", 236, 88, 188, 95),
        ("ক্লোরোপ্লাস্ট", "Chloroplast", 236, 112, 187, 162),
        ("সাইটোপ্লাজম", "Cytoplasm", 236, 136, 150, 150),
        ("মাইটোকন্ড্রিয়া", "Mitochondria", 236, 160, 130, 145),
        ("নিউক্লিয়াস", "Nucleus", 236, 184, 92, 118),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# --------------------------------------------------------------- animal cell
def animal_cell() -> str:
    b = []
    b.append('<path d="M110 30 C165 28 205 70 203 125 C201 180 165 215 110 216 C55 215 17 180 17 123 C17 68 55 32 110 30 Z" '
             'fill="#FFF3E0" stroke="#8D6E63" stroke-width="4"/>')
    b.append('<path d="M110 36 C160 34 198 72 197 125 C195 176 162 209 110 210 C58 209 23 176 23 123 C23 70 60 38 110 36 Z" '
             'fill="#FFF8E1" stroke="#A1887F" stroke-width="1.2"/>')
    # nucleus + nucleolus
    b.append('<circle cx="100" cy="118" r="27" fill="#D1C4E9" stroke="#5E35B1" stroke-width="1.5"/>')
    b.append('<circle cx="104" cy="116" r="9" fill="#9575CD"/>')
    # ER around nucleus
    for i, r in enumerate([33, 38, 43]):
        b.append(f'<path d="M{60 - i * 2} {100 + i * 4} C 40 {120 + i * 6}, 60 {150 + i * 3}, 90 {160 + i * 2}" fill="none" stroke="#8D6E63" stroke-width="1.5"/>')
    # mitochondria
    b.append('<g fill="#FFCCBC" stroke="#D84315" stroke-width="1.2">')
    b.append('<ellipse cx="165" cy="60" rx="14" ry="7" transform="rotate(-25 165 60)"/>')
    b.append('<ellipse cx="165" cy="170" rx="14" ry="7" transform="rotate(20 165 170)"/>')
    b.append('<ellipse cx="60" cy="190" rx="12" ry="6" transform="rotate(-10 60 190)"/>')
    b.append('</g>')
    # Golgi
    for i in range(4):
        y = 152 + i * 6
        b.append(f'<path d="M150 {y} C 165 {y - 8}, 185 {y - 8}, 198 {y}" fill="none" stroke="#F57C00" stroke-width="2"/>')
    # lysosomes
    b.append('<circle cx="55" cy="70" r="6" fill="#B3E5FC" stroke="#0288D1" stroke-width="1"/>')
    b.append('<circle cx="70" cy="56" r="4.5" fill="#B3E5FC" stroke="#0288D1" stroke-width="1"/>')
    # ribosomes
    b.append('<g fill="#6D4C41">')
    for x, y in [(130, 85), (140, 95), (125, 100), (150, 110), (135, 125), (155, 135), (140, 200), (120, 205), (95, 188)]:
        b.append(f'<circle cx="{x}" cy="{y}" r="1.8"/>')
    b.append('</g>')
    # centriole
    b.append('<rect x="160" y="120" width="4" height="16" fill="#5D4037"/><rect x="167" y="123" width="4" height="16" fill="#5D4037" transform="rotate(90 169 131)"/>')
    b.append(text("প্রাণীকোষ", 80, 18, 13))
    labels = [
        ("কোষঝিল্লি", "Cell membrane", 236, 40, 202, 62),
        ("কোষগহ্বর (সাইটোপ্লাজম)", "Cytoplasm", 236, 64, 150, 95),
        ("নিউক্লিয়াস", "Nucleus", 236, 88, 126, 118),
        ("এন্ডোপ্লাজমিক জালিকা", "Endoplasmic reticulum", 236, 112, 55, 140),
        ("মাইটোকন্ড্রিয়া", "Mitochondria", 236, 136, 166, 170),
        ("গলজি বডি", "Golgi body", 236, 160, 190, 162),
        ("লাইসোজোম", "Lysosome", 236, 184, 55, 70),
        ("রাইবোসোম", "Ribosome", 236, 208, 150, 110),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# --------------------------------------------------------- photosynthesis leaf
def photosynthesis_leaf() -> str:
    b = [arrow_defs("arr", "#37474F"), arrow_defs("arrY", "#F9A825"), arrow_defs("arrB", "#1E88E5"), arrow_defs("arrG", "#43A047")]
    # stem
    b.append('<path d="M180 230 C 178 200, 182 180, 180 165" fill="none" stroke="#558B2F" stroke-width="6" stroke-linecap="round"/>')
    # leaf
    b.append('<path d="M180 165 C 100 160, 45 110, 40 45 C 120 40, 185 80, 180 165 Z" fill="#A5D6A7" stroke="#2E7D32" stroke-width="2.5"/>')
    b.append('<path d="M180 160 C 130 130, 80 90, 48 50" fill="none" stroke="#2E7D32" stroke-width="1.8"/>')
    for x1, y1, x2, y2 in [(150, 140, 120, 145), (125, 118, 92, 118), (100, 96, 70, 92), (76, 76, 56, 68)]:
        b.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#2E7D32" stroke-width="1.2"/>')
    # sun
    b.append('<circle cx="40" cy="222" r="13" fill="#FFEB3B" stroke="#F9A825" stroke-width="1.5"/>')
    for dx, dy in [(0, -18), (13, -13), (18, 0), (-13, -13), (-18, 0)]:
        b.append(f'<line x1="{40 + dx * 0.8:.0f}" y1="{222 + dy * 0.8:.0f}" x2="{40 + dx * 1.2:.0f}" y2="{222 + dy * 1.2:.0f}" stroke="#F9A825" stroke-width="2"/>')
    b.append(f'<line x1="62" y1="210" x2="100" y2="150" stroke="#F9A825" stroke-width="2" marker-end="url(#arrY)"/>')
    b.append(f'<line x1="70" y1="228" x2="120" y2="170" stroke="#F9A825" stroke-width="2" marker-end="url(#arrY)"/>')
    # CO2 in (left), O2 out (top right)
    b.append(f'<line x1="30" y1="125" x2="78" y2="110" stroke="#37474F" stroke-width="2" marker-end="url(#arr)"/>')
    b.append(f'<line x1="150" y1="70" x2="215" y2="40" stroke="#37474F" stroke-width="2" marker-end="url(#arr)"/>')
    # water up the stem, glucose down
    b.append(f'<line x1="160" y1="222" x2="160" y2="175" stroke="#1E88E5" stroke-width="2.5" marker-end="url(#arrB)"/>')
    b.append(f'<line x1="200" y1="175" x2="200" y2="222" stroke="#43A047" stroke-width="2.5" marker-end="url(#arrG)"/>')
    b.append(text("সালোকসংশ্লেষণ", 230, 18, 13))
    b.append(text("সূর্যালোক", 18, 196, 11, fill="#F9A825"))
    b.append(text("কার্বন ডাই-অক্সাইড (CO2)", 236, 115, 11))
    b.append(text("অক্সিজেন (O2)", 236, 42, 11))
    b.append(text("জল (H2O)", 100, 232, 11, fill="#1E88E5"))
    b.append(text("গ্লুকোজ", 212, 232, 11, fill="#2E7D32"))
    b.append(text("ক্লোরোপ্লাস্টপূর্ণ", 236, 150, 11))
    b.append(text("পাতার কোষ", 236, 164, 11))
    b.append(f'<line x1="232" y1="146" x2="170" y2="120" stroke="{LEAD}" stroke-width="1"/>')
    b.append('<g fill="#81C784" stroke="#2E7D32" stroke-width="1"><ellipse cx="165" cy="118" rx="6" ry="3.5"/><ellipse cx="140" cy="125" rx="6" ry="3.5"/><ellipse cx="150" cy="100" rx="6" ry="3.5"/></g>')
    return wrap("\n".join(b))


# ------------------------------------------------------------------ heart
def human_heart() -> str:
    b = [arrow_defs("arrR", "#C62828"), arrow_defs("arrB", "#1565C0")]
    # vessels (behind)
    b.append('<path d="M95 75 C 95 35, 60 30, 60 50" fill="none" stroke="#1565C0" stroke-width="12" stroke-linecap="round"/>')  # vena cava
    b.append('<path d="M140 75 C 140 40, 100 25, 85 35" fill="none" stroke="#3949AB" stroke-width="10" stroke-linecap="round"/>')  # pulmonary artery
    b.append('<path d="M200 75 C 200 30, 265 25, 265 60" fill="none" stroke="#C62828" stroke-width="11" stroke-linecap="round"/>')  # aorta
    b.append('<path d="M230 80 C 250 60, 285 55, 300 70" fill="none" stroke="#E53935" stroke-width="8" stroke-linecap="round"/>')  # pulmonary vein
    # heart body
    b.append('<path d="M170 70 C 130 25, 45 45, 45 115 C 45 170, 120 205, 170 222 C 220 205, 295 170, 295 115 C 295 45, 210 25, 170 70 Z" fill="#FFEBEE" stroke="#B71C1C" stroke-width="3"/>')
    # chambers
    b.append('<path d="M62 110 C 62 72, 110 62, 165 90 L 165 128 L 70 128 Z" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')  # RA
    b.append('<path d="M175 90 C 230 62, 280 72, 280 110 L 272 128 L 175 128 Z" fill="#FFCDD2" stroke="#C62828" stroke-width="1.5"/>')  # LA
    b.append('<path d="M70 136 L 165 136 L 165 208 C 110 195, 75 170, 70 136 Z" fill="#90CAF9" stroke="#1565C0" stroke-width="1.5"/>')  # RV
    b.append('<path d="M175 136 L 272 136 C 268 172, 230 198, 175 208 Z" fill="#EF9A9A" stroke="#C62828" stroke-width="1.5"/>')  # LV
    # septum + valves
    b.append('<line x1="170" y1="78" x2="170" y2="214" stroke="#B71C1C" stroke-width="3"/>')
    b.append('<line x1="75" y1="132" x2="165" y2="132" stroke="#37474F" stroke-width="2" stroke-dasharray="4 3"/>')
    b.append('<line x1="175" y1="132" x2="270" y2="132" stroke="#37474F" stroke-width="2" stroke-dasharray="4 3"/>')
    # flow arrows
    b.append('<line x1="100" y1="100" x2="115" y2="150" stroke="#1565C0" stroke-width="2" marker-end="url(#arrB)"/>')
    b.append('<line x1="240" y1="100" x2="225" y2="150" stroke="#C62828" stroke-width="2" marker-end="url(#arrR)"/>')
    b.append('<line x1="120" y1="175" x2="150" y2="150" stroke="#1565C0" stroke-width="2" marker-end="url(#arrB)"/>')
    b.append('<line x1="220" y1="175" x2="200" y2="150" stroke="#C62828" stroke-width="2" marker-end="url(#arrR)"/>')
    b.append(text("মানব হৃদপিণ্ড", 135, 18, 13))
    labels = [
        ("মহাশিরা (দেহ থেকে)", "Vena cava", 300, 40, 60, 45),
        ("ফুসফুসীয় ধমনী", "Pulmonary artery", 300, 66, 95, 38),
        ("মহাধমনী (দেহে যায়)", "Aorta", 300, 92, 262, 36),
        ("ফুসফুসীয় শিরা", "Pulmonary vein", 300, 118, 300, 70),
        ("ডান অলিন্দ", "Right atrium", 300, 144, 120, 110),
        ("বাম অলিন্দ", "Left atrium", 300, 170, 230, 110),
        ("ডান নিলয়", "Right ventricle", 300, 196, 115, 170),
        ("বাম নিলয়", "Left ventricle", 300, 222, 225, 170),
    ]
    b += [label(*l) for l in labels]
    b.append(text("নীল = বিশুদ্ধ রক্ত, লাল = বিশুদ্ধ রক্ত", 10, 232, 10, fill="#546E7A"))
    return wrap("\n".join(b))


# ------------------------------------------------------------- flower parts
def flower_parts() -> str:
    b = []
    # stem + receptacle + sepals
    b.append('<path d="M180 232 C 178 200, 182 185, 180 172" fill="none" stroke="#558B2F" stroke-width="6" stroke-linecap="round"/>')
    b.append('<ellipse cx="180" cy="172" rx="14" ry="8" fill="#8BC34A" stroke="#33691E" stroke-width="1.5"/>')
    for rot in (-40, -15, 15, 40):
        b.append(f'<path d="M180 170 C 150 160, 140 140, 150 128 C 165 135, 178 150, 180 170 Z" fill="#A5D6A7" stroke="#33691E" stroke-width="1.5" transform="rotate({rot} 180 170)"/>')
    # petals
    for rot in (-70, -35, 0, 35, 70):
        b.append(f'<path d="M180 165 C 120 140, 110 70, 160 50 C 175 45, 180 60, 180 70 C 180 60, 185 45, 200 50 C 250 70, 240 140, 180 165 Z" fill="#F8BBD0" stroke="#C2185B" stroke-width="1.5" transform="rotate({rot} 180 168)"/>')
    # pistil (centre)
    b.append('<line x1="180" y1="95" x2="180" y2="150" stroke="#6A1B9A" stroke-width="3"/>')
    b.append('<circle cx="180" cy="92" r="6" fill="#CE93D8" stroke="#6A1B9A" stroke-width="1.5"/>')
    b.append('<ellipse cx="180" cy="160" rx="12" ry="14" fill="#E1BEE7" stroke="#6A1B9A" stroke-width="1.5"/>')
    b.append('<circle cx="176" cy="158" r="2.5" fill="#4A148C"/><circle cx="184" cy="162" r="2.5" fill="#4A148C"/><circle cx="179" cy="166" r="2.5" fill="#4A148C"/>')
    # stamens
    for sx, ex, ey in [(150, 128, 110), (210, 232, 110)]:
        b.append(f'<path d="M180 150 C {sx} 140, {ex} 125, {ex} {ey}" fill="none" stroke="#558B2F" stroke-width="2"/>')
        b.append(f'<ellipse cx="{ex}" cy="{ey - 4}" rx="5" ry="8" fill="#FFE082" stroke="#FF8F00" stroke-width="1.2"/>')
    b.append(text("ফুলের একটি প্রস্থচ্ছেদ", 100, 18, 13))
    labels = [
        ("পাপড়ি", "Petal", 300, 40, 236, 92),
        ("বৃন্তিকাগ্র", "Stigma", 300, 64, 186, 92),
        ("বৃন্তিকা", "Style", 300, 88, 182, 125),
        ("ডিম্বাশয়", "Ovary", 300, 112, 190, 160),
        ("ডিম্বাণু", "Ovule", 300, 136, 184, 162),
        ("পুংকেশর (পরাগধানী + তন্তু)", "Stamen", 300, 160, 234, 106),
        ("বৃত্তক", "Sepal", 300, 184, 212, 166),
        ("পুষ্পধার", "Receptacle", 300, 208, 190, 172),
        ("দণ্ড", "Stem", 300, 232, 182, 205),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# --------------------------------------------------------------- water cycle
def water_cycle() -> str:
    b = [arrow_defs("arr", "#1565C0"), arrow_defs("arrY", "#F9A825")]
    # sky
    b.append('<rect x="0" y="0" width="420" height="240" fill="#E3F2FD"/>')
    # sun
    b.append('<circle cx="40" cy="38" r="16" fill="#FFEB3B" stroke="#F9A825" stroke-width="2"/>')
    for dx, dy in [(0, -24), (17, -17), (24, 0), (-17, -17), (-24, 0), (17, 17), (-17, 17)]:
        b.append(f'<line x1="{40 + dx * 0.75:.0f}" y1="{38 + dy * 0.75:.0f}" x2="{40 + dx * 1.2:.0f}" y2="{38 + dy * 1.2:.0f}" stroke="#F9A825" stroke-width="2.5"/>')
    # sea
    b.append('<path d="M0 190 C 30 180, 60 200, 100 190 C 130 182, 150 198, 180 190 L 180 240 L 0 240 Z" fill="#90CAF9" stroke="#1E88E5" stroke-width="1.5"/>')
    # hills
    b.append('<path d="M170 200 C 220 140, 270 120, 360 110 L 420 105 L 420 240 L 170 240 Z" fill="#A5D6A7" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append('<path d="M170 200 C 220 140, 270 120, 360 110 L 420 105 L 420 240 L 170 240 Z" fill="none"/>')
    b.append('<path d="M200 240 L 200 240 L 420 240 L 420 125 C 300 150, 260 190, 230 240 Z" fill="#8D6E63" opacity="0.35"/>')
    # river
    b.append('<path d="M330 128 C 300 150, 260 160, 230 185 C 210 200, 195 195, 182 192" fill="none" stroke="#1E88E5" stroke-width="5" stroke-linecap="round"/>')
    # clouds
    for cx, cy in [(120, 60), (270, 50)]:
        b.append(f'<g fill="#FFFFFF" stroke="#90A4AE" stroke-width="1.2"><ellipse cx="{cx}" cy="{cy}" rx="30" ry="14"/><ellipse cx="{cx - 18}" cy="{cy + 4}" rx="16" ry="10"/><ellipse cx="{cx + 20}" cy="{cy + 4}" rx="18" ry="11"/></g>')
    # evaporation arrows
    b.append('<path d="M70 182 C 60 150, 80 120, 100 90" fill="none" stroke="#1565C0" stroke-width="2" marker-end="url(#arr)"/>')
    b.append('<path d="M100 186 C 95 160, 110 130, 128 100" fill="none" stroke="#1565C0" stroke-width="2" marker-end="url(#arr)"/>')
    # wind arrow between clouds
    b.append('<path d="M160 58 C 190 50, 220 45, 245 48" fill="none" stroke="#1565C0" stroke-width="2" marker-end="url(#arr)"/>')
    # rain
    for x in range(250, 320, 12):
        b.append(f'<line x1="{x}" y1="68" x2="{x - 6}" y2="92" stroke="#1E88E5" stroke-width="2" stroke-linecap="round"/>')
    # infiltration
    b.append('<path d="M250 200 C 245 210, 243 218, 242 228" fill="none" stroke="#1565C0" stroke-width="2" marker-end="url(#arr)"/>')
    # sun energy arrow
    b.append(f'<line x1="62" y1="50" x2="100" y2="72" stroke="#F9A825" stroke-width="2" marker-end="url(#arrY)"/>')
    b.append(text("জলচক্র", 150, 20, 13))
    b.append(text("সূর্য", 26, 74, 11, fill="#F9A825"))
    b.append(text("বাষ্পীভবন", 22, 150, 11, fill="#1565C0"))
    b.append(text("ঘনীভবন", 120, 40, 11))
    b.append(text("বৃষ্টিপাত", 300, 112, 11, fill="#1E88E5"))
    b.append(text("পৃষ্ঠপ্রবাহ", 232, 172, 11, fill="#1E88E5"))
    b.append(text("অনুস্রবণ", 255, 222, 11, fill="#1565C0"))
    b.append(text("ভূগর্ভস্থ জল", 290, 236, 10, fill="#1565C0"))
    b.append(text("সমুদ্র", 20, 234, 11, fill="#0D47A1"))
    return wrap("\n".join(b))


# ------------------------------------------------------------- solar system
def solar_system() -> str:
    b = []
    b.append('<rect x="0" y="0" width="420" height="240" fill="#ECEFF1"/>')
    b.append('<circle cx="30" cy="120" r="28" fill="#FFEB3B" stroke="#F9A825" stroke-width="2"/>')
    planets = [("বুধ", "Mercury", 48, 3, "#9E9E9E"), ("শুক্র", "Venus", 72, 5, "#FFB74D"), ("পৃথিবী", "Earth", 98, 5.5, "#42A5F5"),
               ("মঙ্গল", "Mars", 124, 4, "#EF5350"), ("বৃহস্পতি", "Jupiter", 158, 11, "#D4A373"), ("শনি", "Saturn", 198, 9, "#E6C200"),
               ("ইউরেনাস", "Uranus", 236, 7, "#80DEEA"), ("নেপচুন", "Neptune", 270, 7, "#5C6BC0")]
    for bn, en, r, pr, col in planets:
        b.append(f'<path d="M{30 + r} 120 A {r} {r} 0 0 1 {30 - r} 120" fill="none" stroke="#B0BEC5" stroke-width="1"/>')
        x, y = 30 + r * 0.7071, 120 - r * 0.7071
        b.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{pr}" fill="{col}" stroke="#37474F" stroke-width="1"/>')
        b.append(text(bn, x + pr + 3, y + 4, 10, "bold"))
    # Saturn ring
    sx, sy = 30 + 198 * 0.7071, 120 - 198 * 0.7071
    b.append(f'<ellipse cx="{sx:.1f}" cy="{sy:.1f}" rx="15" ry="4" fill="none" stroke="#FDD835" stroke-width="1.5" transform="rotate(-20 {sx:.1f} {sy:.1f})"/>')
    # Earth moon
    ex, ey = 30 + 98 * 0.7071, 120 - 98 * 0.7071
    b.append(f'<circle cx="{ex + 10:.1f}" cy="{ey + 6:.1f}" r="1.8" fill="#90A4AE"/>')
    b.append(text("সৌরজগৎ (মাপ নয়, ক্রম)", 230, 28, 12))
    b.append(text("সূর্য", 14, 165, 12, fill="#F9A825"))
    b.append(text("পৃথিবীর কক্ষপথের বাইরে মঙ্গল, বৃহস্পতি, শনি, ইউরেনাস, নেপচুন", 150, 232, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))


# -------------------------------------------------------------- plant parts
def plant_parts() -> str:
    b = []
    b.append('<rect x="0" y="160" width="420" height="80" fill="#D7CCC8"/>')
    b.append('<line x1="0" y1="160" x2="420" y2="160" stroke="#6D4C41" stroke-width="2"/>')
    # stem
    b.append('<path d="M160 232 L 160 160 L 160 60" fill="none" stroke="#558B2F" stroke-width="7" stroke-linecap="round"/>')
    # leaves
    b.append('<path d="M160 130 C 110 128, 80 100, 72 72 C 125 75, 155 100, 160 130 Z" fill="#81C784" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append('<path d="M160 105 C 210 100, 240 75, 250 45 C 200 50, 170 75, 160 105 Z" fill="#81C784" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append('<path d="M160 130 C 120 112, 100 90, 72 72" fill="none" stroke="#2E7D32" stroke-width="1"/>')
    b.append('<path d="M160 105 C 200 88, 225 65, 250 45" fill="none" stroke="#2E7D32" stroke-width="1"/>')
    # flower
    for rot in (0, 60, 120, 180, 240, 300):
        b.append(f'<ellipse cx="160" cy="36" rx="9" ry="17" fill="#F48FB1" stroke="#C2185B" stroke-width="1.2" transform="rotate({rot} 160 60)"/>')
    b.append('<circle cx="160" cy="60" r="9" fill="#FFE082" stroke="#FF8F00" stroke-width="1.2"/>')
    # roots
    b.append('<path d="M160 160 C 150 180, 130 190, 110 200" fill="none" stroke="#795548" stroke-width="3" stroke-linecap="round"/>')
    b.append('<path d="M160 160 C 170 182, 195 190, 215 205" fill="none" stroke="#795548" stroke-width="3" stroke-linecap="round"/>')
    b.append('<path d="M160 160 C 158 185, 165 210, 160 232" fill="none" stroke="#795548" stroke-width="3" stroke-linecap="round"/>')
    for x1, y1, x2, y2 in [(110, 200, 90, 206), (215, 205, 235, 212), (160, 232, 140, 238), (135, 190, 128, 215), (190, 190, 196, 215)]:
        b.append(f'<path d="M{x1} {y1} L {x2} {y2}" fill="none" stroke="#795548" stroke-width="2" stroke-linecap="round"/>')
    b.append(text("উদ্ভিদের অংশসমূহ", 240, 26, 13))
    labels = [
        ("ফুল", "Flower", 250, 56, 176, 52),
        ("পাতা", "Leaf", 250, 80, 215, 80),
        ("কাণ্ড", "Stem", 250, 104, 162, 125),
        ("পাতা", "Leaf", 250, 128, 100, 100),
        ("মাটির উপরিভাগ", "Ground surface", 250, 152, 300, 160),
        ("মূল (শিকড়)", "Root", 250, 176, 196, 190),
        ("মূল", "Root", 250, 200, 125, 190),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# ---------------------------------------------------------------- human eye
def human_eye() -> str:
    b = [arrow_defs("arr", "#F9A825")]
    # sclera / choroid / retina
    b.append('<path d="M95 60 C 160 60, 200 95, 200 120 C 200 145, 160 180, 95 180 C 70 180, 50 150, 50 120 C 50 90, 70 60, 95 60 Z" fill="#FAFAFA" stroke="#455A64" stroke-width="3"/>')
    b.append('<path d="M98 68 C 155 68, 192 98, 192 120 C 192 142, 155 172, 98 172 C 78 172, 60 148, 60 120 C 60 92, 78 68, 98 68 Z" fill="#EFEBE9" stroke="#6D4C41" stroke-width="5"/>')
    b.append('<path d="M100 76 C 150 76, 184 102, 184 120 C 184 138, 150 164, 100 164 C 86 164, 70 146, 70 120 C 70 94, 86 76, 100 76 Z" fill="#FFF8E1" stroke="#F48FB1" stroke-width="3"/>')
    # cornea bulge
    b.append('<path d="M78 86 C 40 95, 40 145, 78 154" fill="#E3F2FD" stroke="#1E88E5" stroke-width="2.5"/>')
    # iris
    b.append('<path d="M84 80 L 84 100" stroke="#5D4037" stroke-width="6" stroke-linecap="round"/>')
    b.append('<path d="M84 140 L 84 160" stroke="#5D4037" stroke-width="6" stroke-linecap="round"/>')
    # lens
    b.append('<ellipse cx="92" cy="120" rx="9" ry="20" fill="#B3E5FC" stroke="#0288D1" stroke-width="1.5"/>')
    # ciliary body
    b.append('<path d="M96 96 C 104 100, 106 108, 106 112" fill="none" stroke="#8D6E63" stroke-width="3"/>')
    b.append('<path d="M96 144 C 104 140, 106 132, 106 128" fill="none" stroke="#8D6E63" stroke-width="3"/>')
    # optic nerve
    b.append('<path d="M196 150 C 215 160, 230 175, 240 190" fill="none" stroke="#FFCCBC" stroke-width="12" stroke-linecap="round"/>')
    b.append('<path d="M196 150 C 215 160, 230 175, 240 190" fill="none" stroke="#D84315" stroke-width="1.5"/>')
    # light ray
    b.append('<line x1="14" y1="120" x2="60" y2="120" stroke="#F9A825" stroke-width="2" marker-end="url(#arr)"/>')
    b.append('<line x1="60" y1="120" x2="182" y2="120" stroke="#F9A825" stroke-width="1.5" stroke-dasharray="5 3"/>')
    b.append(text("মানব চক্ষু (অনুপ্রস্থচ্ছেদ)", 120, 20, 13))
    labels = [
        ("কর্নিয়া", "Cornea", 236, 42, 48, 100),
        ("আইরিস", "Iris", 236, 66, 84, 90),
        ("পিউপিল (ছাত্র)", "Pupil", 236, 90, 84, 120),
        ("লেন্স (চক্ষু লেন্স)", "Eye lens", 236, 114, 92, 112),
        ("কাচভ্রূণ (ভিট্রিয়াস)", "Vitreous humour", 236, 138, 140, 120),
        ("রেটিনা", "Retina", 236, 162, 170, 152),
        ("অপটিক স্নায়ু", "Optic nerve", 236, 186, 228, 176),
        ("সিলিয়ারি পেশি", "Ciliary body", 236, 210, 104, 105),
    ]
    b += [label(*l) for l in labels]
    b.append(text("আলো", 14, 112, 10, fill="#F9A825"))
    return wrap("\n".join(b))


# ---------------------------------------------------------- digestive system
def digestive_system() -> str:
    b = []
    # torso outline
    b.append('<path d="M110 20 C 80 25, 60 40, 60 70 L 60 230 L 230 230 L 230 70 C 230 40, 210 25, 180 20 Z" fill="#FFF3E0" stroke="#8D6E63" stroke-width="1.5"/>')
    # mouth
    b.append('<path d="M120 34 C 130 42, 160 42, 170 34" fill="none" stroke="#6D4C41" stroke-width="2"/>')
    b.append('<path d="M122 32 C 132 26, 158 26, 168 32" fill="#FFFFFF" stroke="#6D4C41" stroke-width="1.5"/>')
    # oesophagus
    b.append('<path d="M145 40 L 145 90" fill="none" stroke="#D7CCC8" stroke-width="9" stroke-linecap="round"/>')
    b.append('<path d="M145 40 L 145 90" fill="none" stroke="#8D6E63" stroke-width="1"/>')
    # liver
    b.append('<path d="M100 88 C 120 72, 180 72, 200 92 C 190 110, 150 118, 100 112 Z" fill="#EF9A9A" stroke="#C62828" stroke-width="1.5"/>')
    # stomach
    b.append('<path d="M120 105 C 150 100, 175 112, 180 132 C 185 152, 160 168, 138 160 C 125 155, 118 135, 120 105 Z" fill="#FFCCBC" stroke="#D84315" stroke-width="1.5"/>')
    # pancreas
    b.append('<path d="M128 162 C 150 172, 180 172, 205 164 C 200 176, 150 182, 128 172 Z" fill="#FFE082" stroke="#FF8F00" stroke-width="1.2"/>')
    # small intestine (coils)
    pts = [(160, 180)]
    for i, (x, y) in enumerate([(120, 185), (200, 190), (118, 198), (200, 205), (122, 212), (198, 218)]):
        pts.append((x, y))
    d = f"M{pts[0][0]} {pts[0][1]} " + " ".join(f"L{x} {y}" for x, y in pts[1:])
    b.append(f'<path d="{d}" fill="none" stroke="#FFAB91" stroke-width="11" stroke-linecap="round" stroke-linejoin="round"/>')
    b.append(f'<path d="{d}" fill="none" stroke="#BF360C" stroke-width="1" stroke-linecap="round" stroke-linejoin="round"/>')
    # large intestine
    b.append('<path d="M160 170 L 100 170 C 95 170, 92 175, 92 182 L 92 214 C 92 222, 100 226, 110 226 L 160 226" fill="none" stroke="#A1887F" stroke-width="9" stroke-linecap="round"/>')
    b.append('<path d="M160 170 L 220 170 C 225 170, 228 175, 228 182 L 228 214 C 228 222, 220 226, 210 226 L 160 226" fill="none" stroke="#A1887F" stroke-width="9" stroke-linecap="round"/>')
    # rectum
    b.append('<path d="M160 226 L 160 236" fill="none" stroke="#8D6E63" stroke-width="8" stroke-linecap="round"/>')
    b.append(text("মানব পাচনতন্ত্র", 120, 14, 13))
    labels = [
        ("মুখ", "Mouth", 240, 36, 170, 36),
        ("খাদ্যনালী", "Oesophagus", 240, 60, 148, 66),
        ("যকৃত", "Liver", 240, 84, 200, 92),
        ("পাকস্থলী", "Stomach", 240, 108, 182, 135),
        ("অগ্ন্যাশয়", "Pancreas", 240, 132, 205, 167),
        ("ক্ষুদ্রান্ত্র", "Small intestine", 240, 156, 200, 205),
        ("বৃহদান্ত্র", "Large intestine", 240, 180, 228, 200),
        ("মলাশয়", "Rectum", 240, 204, 162, 232),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# ------------------------------------------------------- respiratory system
def respiratory_system() -> str:
    b = [arrow_defs("arr", "#1E88E5"), arrow_defs("arrR", "#C62828")]
    # head profile (nose to the left)
    b.append('<path d="M120 20 C 80 20, 62 45, 60 70 C 58 85, 50 95, 48 105 C 47 112, 55 112, 58 118 C 60 124, 56 130, 60 138 C 66 150, 85 152, 100 150 C 115 148, 125 140, 128 130" fill="#FFE0B2" stroke="#8D6E63" stroke-width="1.5"/>')
    b.append('<path d="M70 72 C 78 70, 84 72, 86 78" fill="none" stroke="#8D6E63" stroke-width="1.5"/>')
    # nasal cavity
    b.append('<path d="M66 96 C 80 92, 95 92, 110 96 L 110 112 C 95 116, 80 116, 66 108 Z" fill="#FFCCBC" stroke="#D84315" stroke-width="1.2"/>')
    # pharynx
    b.append('<path d="M112 100 C 120 120, 122 140, 118 160" fill="none" stroke="#FFCCBC" stroke-width="14" stroke-linecap="round"/>')
    b.append('<path d="M112 100 C 120 120, 122 140, 118 160" fill="none" stroke="#D84315" stroke-width="1"/>')
    # trachea
    b.append('<path d="M118 160 L 118 186" fill="none" stroke="#FFCCBC" stroke-width="16" stroke-linecap="round"/>')
    for y in range(164, 186, 6):
        b.append(f'<line x1="111" y1="{y}" x2="125" y2="{y}" stroke="#D84315" stroke-width="1.5"/>')
    # lungs
    b.append('<path d="M110 196 C 80 190, 55 205, 50 232 L 108 232 C 112 220, 112 205, 110 196 Z" fill="#FFCDD2" stroke="#C62828" stroke-width="1.5"/>')
    b.append('<path d="M128 196 C 160 190, 190 205, 196 232 L 130 232 C 126 220, 126 205, 128 196 Z" fill="#FFCDD2" stroke="#C62828" stroke-width="1.5"/>')
    # bronchi
    b.append('<path d="M118 186 C 105 196, 90 205, 78 218" fill="none" stroke="#D84315" stroke-width="4" stroke-linecap="round"/>')
    b.append('<path d="M118 186 C 132 196, 150 205, 165 218" fill="none" stroke="#D84315" stroke-width="4" stroke-linecap="round"/>')
    b.append('<path d="M92 206 L 82 222 M 150 206 L 160 222" stroke="#D84315" stroke-width="2" stroke-linecap="round"/>')
    # diaphragm
    b.append('<path d="M40 236 C 80 222, 160 222, 205 236" fill="none" stroke="#8D6E63" stroke-width="3"/>')
    # air arrows
    b.append('<line x1="14" y1="100" x2="60" y2="100" stroke="#1E88E5" stroke-width="2" marker-end="url(#arr)"/>')
    b.append('<line x1="60" y1="86" x2="20" y2="86" stroke="#C62828" stroke-width="2" marker-end="url(#arrR)"/>')
    b.append(text("শ্বাস-প্রশ্বাস", 250, 20, 13))
    labels = [
        ("নাসিকা গহ্বর", "Nasal cavity", 240, 44, 72, 100),
        ("ফ্যারিনক্স", "Pharynx", 240, 68, 116, 130),
        ("ট্রাকিয়া (শ্বাসনালী)", "Trachea", 240, 92, 125, 172),
        ("ব্রংকাই", "Bronchi", 240, 116, 150, 206),
        ("বাম ফুসফুস", "Left lung", 240, 140, 186, 222),
        ("ডান ফুসফুস", "Right lung", 240, 164, 62, 222),
        ("ডায়াফ্রাম", "Diaphragm", 240, 188, 200, 233),
        ("বাতাস (শ্বাস)", "Air in", 240, 212, 58, 100),
    ]
    b += [label(*l) for l in labels]
    # alveoli inset
    b.append('<circle cx="372" cy="196" r="24" fill="#FFEBEE" stroke="#C62828" stroke-width="1.5"/>')
    b.append('<circle cx="366" cy="192" r="7" fill="#FFCDD2" stroke="#C62828" stroke-width="1"/><circle cx="380" cy="198" r="7" fill="#FFCDD2" stroke="#C62828" stroke-width="1"/><circle cx="374" cy="206" r="6" fill="#FFCDD2" stroke="#C62828" stroke-width="1"/>')
    b.append(text("অ্যালভিওলাস (বায়ুথলি)", 372, 234, 10, anchor="middle"))
    b.append(text("বাম", 240, 140, 10, fill="#C62828", anchor="middle"))
    return wrap("\n".join(b))


# ------------------------------------------------------------------- neuron
def neuron() -> str:
    b = [arrow_defs("arr", "#5E35B1")]
    # The drawing is scaled into the left 232px; the label column starts at 236.
    K, TX, TY = 0.66, 24.0, 50.0

    def T(x: float, y: float) -> tuple[float, float]:
        return TX + K * x, TY + K * y

    g: list[str] = []
    # dendrites
    for d in ["M112 110 C 90 100, 75 85, 60 62", "M112 112 C 88 118, 70 118, 45 108", "M112 116 C 92 130, 78 150, 68 172",
              "M60 62 L 48 55 M 60 62 L 52 72 M 45 108 L 34 100 M 45 108 L 36 118 M 68 172 L 56 182 M 68 172 L 72 186"]:
        g.append(f'<path d="{d}" fill="none" stroke="#5E35B1" stroke-width="2.5" stroke-linecap="round"/>')
    # cell body
    g.append('<path d="M112 92 C 140 84, 160 100, 158 122 C 156 144, 136 156, 118 150 C 102 145, 100 100, 112 92 Z" fill="#E1BEE7" stroke="#4A148C" stroke-width="2"/>')
    g.append('<circle cx="132" cy="120" r="10" fill="#7E57C2" stroke="#311B92" stroke-width="1.5"/>')
    # axon
    g.append('<path d="M158 122 C 200 118, 240 126, 282 120" fill="none" stroke="#5E35B1" stroke-width="4" stroke-linecap="round"/>')
    # myelin segments
    for x in range(172, 276, 24):
        g.append(f'<rect x="{x}" y="112" width="16" height="20" rx="6" fill="#FFF59D" stroke="#F9A825" stroke-width="1.2"/>')
    # terminals
    for d in ["M282 120 C 300 110, 310 95, 322 86", "M282 120 C 300 118, 314 118, 328 118", "M282 120 C 300 132, 310 146, 322 156"]:
        g.append(f'<path d="{d}" fill="none" stroke="#5E35B1" stroke-width="2.5" stroke-linecap="round"/>')
    for x, y in [(322, 86), (328, 118), (322, 156)]:
        g.append(f'<circle cx="{x}" cy="{y}" r="5" fill="#CE93D8" stroke="#4A148C" stroke-width="1.2"/>')
    g.append('<line x1="200" y1="88" x2="250" y2="88" stroke="#5E35B1" stroke-width="2" marker-end="url(#arr)"/>')
    b.append(f'<g transform="translate({TX:g} {TY:g}) scale({K:g})">' + "".join(g) + '</g>')
    b.append(text("স্নায়ুকোষ (নিউরন)", 90, 20, 13))
    labels = [
        ("ডেনড্রাইট", "Dendrite", 236, 44, *T(60, 62)),
        ("কোষদেহ", "Cell body", 236, 68, *T(120, 100)),
        ("নিউক্লিয়াস", "Nucleus", 236, 92, *T(132, 110)),
        ("অ্যাক্সন", "Axon", 236, 116, *T(262, 126)),
        ("মায়েলিন আবরণী", "Myelin sheath", 236, 140, *T(244, 112)),
        ("র‍্যানভিয়ারের গ্রন্থি", "Node of Ranvier", 236, 164, *T(230, 120)),
        ("স্নায়ুপ্রান্ত", "Nerve ending", 236, 188, *T(326, 118)),
        ("সংকেতের দিক", "Direction of signal", 236, 212, *T(250, 88)),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


# ---------------------------------------------------------- electric circuit
def electric_circuit() -> str:
    b = [arrow_defs("arr", "#C62828")]
    g: list[str] = []
    x0, y0, x1, y1 = 60, 60, 250, 190
    # wires (with gaps for components)
    g.append(f'<path d="M{x0} {y0} L 130 {y0}" stroke="#37474F" stroke-width="2.5" fill="none"/>')
    g.append(f'<path d="M170 {y0} L {x1} {y0} L {x1} 110" stroke="#37474F" stroke-width="2.5" fill="none"/>')
    g.append(f'<path d="M{x1} 140 L {x1} {y1} L 170 {y1}" stroke="#37474F" stroke-width="2.5" fill="none"/>')
    g.append(f'<path d="M110 {y1} L {x0} {y1} L {x0} 140" stroke="#37474F" stroke-width="2.5" fill="none"/>')
    g.append(f'<path d="M{x0} 110 L {x0} {y0}" stroke="#37474F" stroke-width="2.5" fill="none"/>')
    # bulb (top)
    g.append('<circle cx="150" cy="60" r="20" fill="#FFF9C4" stroke="#37474F" stroke-width="2"/>')
    g.append('<path d="M136 46 L 164 74 M 164 46 L 136 74" stroke="#37474F" stroke-width="2"/>')
    # switch (right side, open)
    g.append('<line x1="250" y1="110" x2="250" y2="118" stroke="#37474F" stroke-width="2.5"/><circle cx="250" cy="110" r="3" fill="#37474F"/><circle cx="250" cy="140" r="3" fill="#37474F"/>')
    g.append('<line x1="250" y1="112" x2="270" y2="136" stroke="#37474F" stroke-width="2.5" stroke-linecap="round"/>')
    # battery (bottom)
    g.append('<line x1="110" y1="178" x2="110" y2="202" stroke="#37474F" stroke-width="3"/>')
    g.append('<line x1="124" y1="184" x2="124" y2="196" stroke="#37474F" stroke-width="5"/>')
    g.append('<line x1="138" y1="178" x2="138" y2="202" stroke="#37474F" stroke-width="3"/>')
    g.append('<line x1="152" y1="184" x2="152" y2="196" stroke="#37474F" stroke-width="5"/>')
    g.append('<line x1="124" y1="190" x2="138" y2="190" stroke="#37474F" stroke-width="2.5"/><line x1="152" y1="190" x2="170" y2="190" stroke="#37474F" stroke-width="2.5"/>')
    g.append(text("+", 104, 176, 12) + text("-", 158, 176, 12))
    # ammeter (left)
    g.append('<circle cx="60" cy="125" r="15" fill="#E3F2FD" stroke="#1565C0" stroke-width="2"/>')
    g.append(text("A", 60, 130, 13, fill="#1565C0", anchor="middle"))
    # voltmeter across the bulb
    g.append('<path d="M130 60 L 130 22 L 160 22" stroke="#37474F" stroke-width="2" fill="none" stroke-dasharray="4 3"/>')
    g.append('<path d="M170 60 L 170 22 L 190 22" stroke="#37474F" stroke-width="2" fill="none" stroke-dasharray="4 3"/>')
    g.append('<circle cx="175" cy="22" r="13" fill="#E8F5E9" stroke="#2E7D32" stroke-width="2"/>')
    g.append(text("V", 175, 26, 12, fill="#2E7D32", anchor="middle"))
    # current arrows
    g.append('<line x1="90" y1="60" x2="112" y2="60" stroke="#C62828" stroke-width="2" marker-end="url(#arr)"/>')
    g.append('<line x1="60" y1="95" x2="60" y2="104" stroke="#C62828" stroke-width="2" marker-end="url(#arr)"/>')
    b.append('<g transform="translate(-22 6)">' + "".join(g) + '</g>')
    b.append(text("বিদ্যুৎ বর্তনী", 244, 34, 13))
    labels = [
        ("বাল্ব", "Bulb", 280, 70, 148, 66),
        ("সুইচ (খোলা)", "Switch (open)", 280, 94, 246, 136),
        ("ব্যাটারি", "Battery", 280, 118, 118, 206),
        ("অ্যামিটার (প্রবাহ)", "Ammeter", 280, 142, 53, 131),
        ("ভোল্টমিটার", "Voltmeter", 280, 166, 166, 28),
        ("তার", "Connecting wire", 280, 190, 228, 91),
        ("বিদ্যুৎ প্রবাহের দিক", "Current", 280, 214, 90, 66),
    ]
    b += [label(*l) for l in labels]
    b.append(text("ভোল্টমিটার বাল্বের সমান্তরালে, অ্যামিটার শ্রেণিতে", 12, 230, 10, fill="#546E7A"))
    return wrap("\n".join(b))


# --------------------------------------------------------- light reflection
def light_reflection() -> str:
    b = [arrow_defs("arr", "#F9A825")]
    # mirror
    b.append('<line x1="40" y1="200" x2="330" y2="200" stroke="#37474F" stroke-width="3"/>')
    for x in range(44, 330, 12):
        b.append(f'<line x1="{x}" y1="200" x2="{x - 8}" y2="212" stroke="#78909C" stroke-width="1.2"/>')
    b.append('<rect x="40" y="200" width="290" height="14" fill="#B2DFDB" opacity="0.6"/>')
    # normal
    b.append('<line x1="185" y1="200" x2="185" y2="60" stroke="#546E7A" stroke-width="1.5" stroke-dasharray="6 4"/>')
    # rays
    b.append('<line x1="70" y1="80" x2="185" y2="200" stroke="#F9A825" stroke-width="2.5"/>')
    b.append('<line x1="185" y1="200" x2="300" y2="80" stroke="#F9A825" stroke-width="2.5" marker-end="url(#arr)"/>')
    b.append('<line x1="110" y1="120" x2="128" y2="140" stroke="#F9A825" stroke-width="2.5" marker-end="url(#arr)"/>')
    # angle arcs
    b.append('<path d="M185 170 A 30 30 0 0 0 164 179" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    b.append('<path d="M185 170 A 30 30 0 0 1 206 179" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    b.append(text("i", 170, 166, 13, fill="#C62828", anchor="middle"))
    b.append(text("r", 200, 166, 13, fill="#C62828", anchor="middle"))
    b.append('<circle cx="185" cy="200" r="3.5" fill="#263238"/>')
    b.append(text("আলোর পরাবর্তন (সমতল দর্পণ)", 110, 22, 13))
    labels = [
        ("আপতিত রশ্মি", "Incident ray", 240, 60, 120, 145),
        ("প্রতিফলিত রশ্মি", "Reflected ray", 240, 84, 250, 145),
        ("অভিলম্ব", "Normal", 240, 108, 185, 100),
        ("সমতল আয়না", "Plane mirror", 240, 132, 300, 204),
        ("আপতন বিন্দু O", "Point of incidence", 240, 156, 185, 200),
    ]
    b += [label(*l) for l in labels]
    b.append(text("আপতন কোণ i = প্রতিফলন কোণ r", 40, 232, 12))
    b.append(text("আপতিত রশ্মি, অভিলম্ব ও প্রতিফলিত রশ্মি একই তলে থাকে", 110, 40, 10, fill="#546E7A"))
    return wrap("\n".join(b))


# -------------------------------------------------------------- earth layers
def earth_layers() -> str:
    b = []
    # cut-away quarter: concentric arcs centred at bottom-left
    b.append('<path d="M40 230 A 190 190 0 0 1 230 40 L 230 40 L 230 40" fill="#8D6E63" stroke="none"/>')
    b.append('<path d="M40 230 A 190 190 0 0 1 230 40 L 40 40 Z" fill="#6D4C41"/>')
    # Mantle
    b.append('<path d="M40 230 A 180 180 0 0 1 220 50 L 220 230 Z" fill="#FF8A65" stroke="#BF360C" stroke-width="1.5"/>')
    # Crust (thin outer)
    b.append('<path d="M40 230 A 190 190 0 0 1 230 40 L 220 50 A 180 180 0 0 0 40 230 Z" fill="#8BC34A" stroke="#33691E" stroke-width="1"/>')
    # Outer core
    b.append('<path d="M40 230 A 110 110 0 0 1 150 120 L 150 230 Z" fill="#FFB300" stroke="#FF6F00" stroke-width="1.5"/>')
    # Inner core
    b.append('<path d="M40 230 A 55 55 0 0 1 95 175 L 95 230 Z" fill="#FFF3E0" stroke="#E65100" stroke-width="1.5"/>')
    # Surface tree/house marker
    b.append('<path d="M230 40 L 230 40" stroke="none"/>')
    # labels (inside the layers, as textbooks do)
    b.append(text("ভূ-বাকল", 232, 44, 11) + text("Crust", 232, 55, 9.5, fill="#607D8B"))
    b.append(text("ম্যান্টল", 160, 95, 12, anchor="middle"))
    b.append(text("বাহ্যিক কেন্দ্র", 62, 205, 11) + text("Outer core", 62, 216, 9.5, fill="#5D4037"))
    b.append(text("অন্তঃস্থ কেন্দ্র", 42, 226, 9, fill="#3E2723"))
    # thickness callouts on the right
    b.append(text("পৃথিবীর স্তরসমূহ", 240, 22, 13))
    b.append('<line x1="236" y1="60" x2="222" y2="48" stroke="#78909C" stroke-width="1"/>')
    b.append(text("প্রায় ৩০-৭০ কিমি", 240, 72, 10, fill="#33691E"))
    b.append(text("~ ২,৯০০ কিমি", 240, 110, 10, fill="#BF360C"))
    b.append(text("~ ২,২০০ কিমি", 240, 150, 10, fill="#E65100"))
    b.append(text("~ ১,২০০ কিমি ব্যাসার্ধ", 240, 190, 10, fill="#BF360C"))
    return wrap("\n".join(b))


# ---------------------------------------------------------------------- dna
def dna() -> str:
    b = []
    import math
    N = 120
    cx = 160
    amp = 42
    top, bottom = 30, 215

    def strand(phase):
        return [(cx + amp * math.sin(2 * math.pi * (t / N) * 2 + phase), top + (bottom - top) * t / N) for t in range(N + 1)]

    s1 = strand(0)
    s2 = strand(math.pi)
    for i in range(0, N, 8):
        x1, y1 = s1[i]
        x2, y2 = s2[i]
        col = "#43A047" if (i // 8) % 2 == 0 else "#1E88E5"
        b.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" stroke="{col}" stroke-width="4" stroke-linecap="round"/>')
    d1 = "M" + " L ".join(f"{x:.1f} {y:.1f}" for x, y in s1)
    d2 = "M" + " L ".join(f"{x:.1f} {y:.1f}" for x, y in s2)
    b.append(f'<path d="{d1}" fill="none" stroke="#C62828" stroke-width="4" stroke-linecap="round"/>')
    b.append(f'<path d="{d2}" fill="none" stroke="#283593" stroke-width="4" stroke-linecap="round"/>')
    b.append(text("ডিএনএ-র দ্বি-সর্পিল গঠন", 120, 20, 13))
    labels = [
        ("চিনি-ফসফেট মেরুদণ্ড", "Sugar-phosphate backbone", 236, 50, 200, 70),
        ("নাইট্রোজেন ক্ষারক জোড়া", "Base pair", 236, 74, 190, 110),
        ("অ্যাডেনিন-থাইমিন (A-T)", "A = T", 236, 98, 160, 140),
        ("গুয়ানিন-সাইটোসিন (G-C)", "G = C", 236, 122, 125, 170),
        ("এক পূর্ণ মোচড়", "One full turn", 236, 146, 110, 200),
        ("জিন = ডিএনএ-র একটি অংশ", "A gene is a piece of DNA", 236, 170, 180, 210),
    ]
    b += [label(*l) for l in labels]
    b.append(text("A", 150, 142, 11, fill="#2E7D32", anchor="middle") + text("T", 170, 142, 11, fill="#1565C0", anchor="middle"))
    b.append(text("G", 115, 172, 11, fill="#2E7D32", anchor="middle") + text("C", 135, 172, 11, fill="#1565C0", anchor="middle"))
    return wrap("\n".join(b))



def label_end(bn: str, en: str, lx: float, ly: float, tx: float, ty: float) -> str:
    """Like `label`, but the text sits to the LEFT of the part it names."""
    return (
        f'<line x1="{lx + 4:.0f}" y1="{ly - 4:.0f}" x2="{tx:.0f}" y2="{ty:.0f}" stroke="{LEAD}" stroke-width="1"/>'
        f'<circle cx="{tx:.0f}" cy="{ty:.0f}" r="2" fill="{LEAD}"/>'
        f'<text x="{lx:.0f}" y="{ly:.0f}" font-size="12" font-weight="bold" fill="{INK}" {FONT} text-anchor="end">{bn}</text>'
        f'<text x="{lx:.0f}" y="{ly + 11:.0f}" font-size="9.5" fill="#607D8B" {FONT_EN} text-anchor="end">{en}</text>'
    )


def tri(pts, fill: str, stroke: str = "#37474F", w: float = 2) -> str:
    return (f'<polygon points="{" ".join(f"{x},{y}" for x, y in pts)}" fill="{fill}" '
            f'stroke="{stroke}" stroke-width="{w}" stroke-linejoin="round"/>')


# -------------------------------------------------------------------- physics
def lever() -> str:
    b = [arrow_defs("arrE", "#C62828")]
    # ground
    b.append('<line x1="8" y1="196" x2="226" y2="196" stroke="#6D4C41" stroke-width="2"/>')
    for x in range(14, 226, 10):
        b.append(f'<line x1="{x}" y1="196" x2="{x - 6}" y2="204" stroke="#8D6E63" stroke-width="1"/>')
    # fulcrum, beam, load, effort
    b.append('<polygon points="115,152 97,196 133,196" fill="#FFCC80" stroke="#E65100" stroke-width="1.5"/>')
    b.append('<rect x="20" y="146" width="200" height="7" rx="2" fill="#8D6E63"/>')
    b.append('<rect x="22" y="118" width="30" height="28" fill="#90CAF9" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<line x1="200" y1="100" x2="200" y2="144" stroke="#C62828" stroke-width="2.5" marker-end="url(#arrE)"/>')
    b.append(text("ভার", 37, 106, 11, anchor="middle") + text("Load", 37, 116, 9, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("চেষ্টা", 200, 84, 11, anchor="middle") + text("Effort", 200, 94, 9, weight="", fill="#607D8B", anchor="middle"))
    # arms
    b.append('<path d="M37 210 L 37 215 L 115 215 L 115 210" fill="none" stroke="#546E7A" stroke-width="1"/>')
    b.append('<path d="M115 210 L 115 215 L 200 215 L 200 210" fill="none" stroke="#546E7A" stroke-width="1"/>')
    b.append(text("ভার-বাহু", 76, 229, 10, fill="#37474F", anchor="middle"))
    b.append(text("চেষ্টা-বাহু", 157, 229, 10, fill="#37474F", anchor="middle"))
    b.append(text("দণ্ডক (লেভার)", 8, 22, 13))
    labels = [
        ("দণ্ড", "Beam (rod)", 236, 60, 165, 150),
        ("কোটর (আলম্ব)", "Fulcrum — the pivot", 236, 88, 118, 178),
    ]
    b += [label(*l) for l in labels]
    b.append(text("চেষ্টা × চেষ্টা-বাহু", 236, 130, 11))
    b.append(text("= ভার × ভার-বাহু", 236, 147, 11))
    b.append(text("Effort × effort arm", 236, 160, 9, weight="", fill="#607D8B"))
    b.append(text("= Load × load arm", 236, 171, 9, weight="", fill="#607D8B"))
    b.append(text("চেষ্টা-বাহু যত লম্বা, তত কম চেষ্টা লাগে", 236, 198, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))


def fixed_pulley() -> str:
    b = [arrow_defs("arrE", "#C62828")]
    # ceiling + hook
    b.append('<rect x="40" y="18" width="150" height="12" fill="#BDBDBD"/>')
    for x in range(44, 190, 10):
        b.append(f'<line x1="{x}" y1="18" x2="{x - 8}" y2="8" stroke="#9E9E9E" stroke-width="1.2"/>')
    b.append('<line x1="115" y1="30" x2="115" y2="52" stroke="#546E7A" stroke-width="2.5"/>')
    # wheel
    b.append('<circle cx="115" cy="80" r="28" fill="#E3F2FD" stroke="#1565C0" stroke-width="2.5"/>')
    for a in (45, 135, 225, 315):
        import math
        r = 26
        b.append(f'<line x1="115" y1="80" x2="{115 + r * math.cos(math.radians(a)):.1f}" '
                 f'y2="{80 + r * math.sin(math.radians(a)):.1f}" stroke="#90CAF9" stroke-width="1.5"/>')
    b.append('<circle cx="115" cy="80" r="4" fill="#1565C0"/>')
    # rope (left side down to the load, right side down for the pull)
    b.append('<path d="M87 80 L 87 150" stroke="#6D4C41" stroke-width="2" fill="none"/>')
    b.append('<path d="M143 80 L 143 138" stroke="#6D4C41" stroke-width="2" fill="none"/>')
    b.append('<rect x="70" y="150" width="34" height="28" fill="#90CAF9" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<line x1="143" y1="140" x2="143" y2="178" stroke="#C62828" stroke-width="2.5" marker-end="url(#arrE)"/>')
    b.append(text("স্থির কপিকল", 8, 22, 13))
    b.append(label_end("দড়ি", "Rope", 78, 116, 86, 118))
    labels = [
        ("কপিকলের চাকা", "Pulley wheel", 236, 56, 143, 68),
        ("ভার", "Load", 236, 84, 104, 164),
        ("চেষ্টা — নিচে টান", "Effort — pull down", 236, 112, 143, 162),
        ("ছাদে আটকানো (স্থির)", "Fixed to the ceiling", 236, 140, 134, 24),
    ]
    b += [label(*l) for l in labels]
    b.append(text("দিক বদলায় (নিচে টানলে ভার ওঠে),", 236, 176, 9.5, fill="#546E7A"))
    b.append(text("কিন্তু লাগা বল কমায় না", 236, 189, 9.5, fill="#546E7A"))
    b.append(text("চেষ্টা = ভার (ঘর্ষণ বাদে)", 236, 214, 10))
    return wrap("\n".join(b))


def convex_lens() -> str:
    b = [arrow_defs("arrY", "#F9A825"), arrow_defs("arrO", "#C62828")]
    # principal axis
    b.append('<line x1="12" y1="130" x2="228" y2="130" stroke="#546E7A" stroke-width="1.2"/>')
    for x, name, anchor, tx in ((40, "2F", "end", 34), (80, "F", "end", 74), (160, "F", "start", 166), (200, "2F", "start", 206)):
        b.append(f'<line x1="{x}" y1="125" x2="{x}" y2="135" stroke="#546E7A" stroke-width="1.2"/>')
        b.append(text(name, tx, 147, 10, fill="#37474F", anchor=anchor))
    # lens
    b.append('<path d="M120 46 Q 134 130 120 214 Q 106 130 120 46 Z" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<circle cx="120" cy="130" r="2.5" fill="#263238"/>')
    b.append(text("O", 125, 145, 10, fill="#37474F"))
    # object (up arrow at 2F left) and image (down arrow at 2F right)
    b.append('<line x1="40" y1="130" x2="40" y2="84" stroke="#C62828" stroke-width="3" marker-end="url(#arrO)"/>')
    b.append('<line x1="200" y1="130" x2="200" y2="176" stroke="#C62828" stroke-width="3" marker-end="url(#arrO)"/>')
    b.append(text("বস্তু", 40, 62, 11, anchor="middle") + text("Object", 40, 73, 9, weight="", fill="#607D8B", anchor="middle"))
    # rays: parallel then through F; through the optical centre
    b.append('<path d="M40 82 L 120 82" stroke="#F9A825" stroke-width="2" fill="none"/>')
    b.append('<path d="M120 82 L 216 197" stroke="#F9A825" stroke-width="2" fill="none" marker-end="url(#arrY)"/>')
    b.append('<path d="M40 82 L 216 187" stroke="#F9A825" stroke-width="2" fill="none" marker-end="url(#arrY)"/>')
    b.append(text("উত্তল লেন্সে আলোক রশ্মির পথ", 8, 22, 13))
    labels = [
        ("উত্তল লেন্স", "Convex lens", 236, 50, 129, 66),
        ("আলোক রশ্মি", "Light rays", 236, 76, 168, 140),
        ("প্রতিবিম্ব — বাস্তব, উল্টো", "Real, inverted image", 236, 102, 200, 160),
        ("মুখ্য অক্ষ", "Principal axis", 236, 128, 222, 130),
        ("ফোকাস F ও 2F", "Focus F, twice focal length 2F", 236, 154, 160, 133),
    ]
    b += [label(*l) for l in labels]
    b.append(text("বস্তু 2F-এ থাকলে প্রতিবিম্ব অপর পাশে 2F-তে —", 236, 192, 9.5, fill="#546E7A"))
    b.append(text("সমান দৈর্ঘ্যের, উল্টো ও বাস্তব", 236, 205, 9.5, fill="#546E7A"))
    b.append(text("লেন্স সূত্র: 1/v - 1/u = 1/f", 236, 230, 10, fill="#37474F"))
    return wrap("\n".join(b))


def bar_magnet() -> str:
    b = [arrow_defs("arrF", "#C62828")]
    # field lines above the magnet, N (left) to S (right) outside it
    for d in ("M62 120 C 10 60, 165 0, 168 120",
              "M62 122 C 30 85, 160 45, 168 122",
              "M62 124 C 45 108, 155 95, 168 124"):
        b.append(f'<path d="{d}" fill="none" stroke="#C62828" stroke-width="1.5" marker-end="url(#arrF)"/>')
    # the magnet
    b.append('<rect x="60" y="118" width="55" height="30" fill="#E53935" stroke="#B71C1C" stroke-width="1.5"/>')
    b.append('<rect x="115" y="118" width="55" height="30" fill="#1E88E5" stroke="#0D47A1" stroke-width="1.5"/>')
    b.append(text("N", 87, 139, 15, fill="#FFFFFF", anchor="middle"))
    b.append(text("S", 143, 139, 15, fill="#FFFFFF", anchor="middle"))
    b.append(text("উত্তর মেরু (N)", 80, 170, 11, anchor="middle") + text("North pole", 80, 181, 9, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("দক্ষিণ মেরু (S)", 150, 198, 11, anchor="middle") + text("South pole", 150, 209, 9, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("দণ্ড চুম্বকের চুম্বক ক্ষেত্র", 8, 22, 13))
    labels = [
        ("চুম্বক ক্ষেত্র রেখা", "Magnetic field line", 236, 56, 151, 68),
        ("দণ্ড চুম্বক", "Bar magnet", 236, 84, 150, 134),
    ]
    b += [label(*l) for l in labels]
    b.append(text("চুম্বকের বাইরে ক্ষেত্র N থেকে S-এর দিকে যায়,", 236, 112, 9.5, fill="#546E7A"))
    b.append(text("ভেতরে S থেকে N-এ।", 236, 125, 9.5, fill="#546E7A"))
    b.append(text("মেরুর কাছে রেখা ঘন — ক্ষেত্র সেখানেই সবচেয়ে শক্ত।", 236, 148, 9.5, fill="#546E7A"))
    b.append(text("লাল তীর দিক দেখায়", 236, 176, 9.5, fill="#C62828"))
    return wrap("\n".join(b))


# ---------------------------------------------------------------------- maths
def triangle_types() -> str:
    b = []
    b.append(text("বাহু অনুযায়ী", 236, 64, 12) + text("By sides", 236, 76, 9.5, weight="", fill="#607D8B"))
    b.append(text("কোণ অনুযায়ী", 236, 184, 12) + text("By angles", 236, 196, 9.5, weight="", fill="#607D8B"))
    b.append(text("ত্রিভুজের প্রকার", 8, 22, 13))
    # row 1 — by sides
    b.append(tri([(50, 52), (20, 112), (80, 112)], "#C8E6C9"))
    b.append(tri([(140, 50), (110, 112), (170, 112)], "#BBDEFB"))
    b.append(tri([(200, 60), (176, 112), (228, 108)], "#FFECB3"))
    for x, bn_, en in ((50, "সমবাহু", "Equilateral"), (140, "সমদ্বিবাহু", "Isosceles"), (202, "বিষমবাহু", "Scalene")):
        b.append(text(bn_, x, 130, 11, anchor="middle"))
        b.append(text(en, x, 142, 9, weight="", fill="#607D8B", anchor="middle"))
    # row 2 — by angles
    b.append(tri([(55, 164), (30, 206), (80, 206)], "#C8E6C9"))
    b.append(tri([(130, 164), (130, 206), (178, 206)], "#BBDEFB"))
    b.append('<path d="M130 196 L 140 196 L 140 206" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    b.append(tri([(183, 174), (186, 206), (228, 206)], "#FFECB3"))
    b.append('<path d="M186 196 A 10 10 0 0 1 196 206" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    for x, bn_, en in ((55, "সূক্ষ্মকোণী", "Acute"), (154, "সমকোণী", "Right"), (207, "স্থূলকোণী", "Obtuse")):
        b.append(text(bn_, x, 222, 11, anchor="middle"))
        b.append(text(en, x, 234, 9, weight="", fill="#607D8B", anchor="middle"))
    return wrap("\n".join(b))


def circle_parts() -> str:
    cx, cy, r = 115, 120, 80
    b = []
    b.append(text("বৃত্তের অংশসমূহ", 8, 22, 13))
    # sector + arc (right side), then the circle
    b.append(f'<path d="M{cx} {cy} L155 189 A {r} {r} 0 0 1 184 80 Z" fill="#FFCDD2" stroke="none"/>')
    b.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#1565C0" stroke-width="2.5"/>')
    b.append(f'<path d="M155 189 A {r} {r} 0 0 1 184 80" fill="none" stroke="#C62828" stroke-width="3.5"/>')
    # diameter, radius, chord, tangent
    b.append(f'<line x1="35" y1="{cy}" x2="195" y2="{cy}" stroke="#37474F" stroke-width="1.5"/>')
    b.append(f'<line x1="{cx}" y1="{cy}" x2="189" y2="90" stroke="#2E7D32" stroke-width="2"/>')
    b.append(f'<line x1="46" y1="80" x2="101" y2="41" stroke="#6A1B9A" stroke-width="2"/>')
    b.append(f'<line x1="60" y1="200" x2="170" y2="200" stroke="#E65100" stroke-width="2.5"/>')
    b.append(f'<line x1="{cx}" y1="{cy}" x2="{cx}" y2="200" stroke="#37474F" stroke-width="1" stroke-dasharray="3 3"/>')
    b.append(f'<circle cx="{cx}" cy="{cy}" r="3" fill="#263238"/>')
    b.append(text("O", 120, 116, 11))
    labels = [
        ("কেন্দ্র O", "Centre", 236, 46, cx, cy),
        ("ব্যাসার্ধ r", "Radius — centre to circle", 236, 72, 152, 105),
        ("ব্যাস d = 2r", "Diameter — through centre", 236, 98, 62, cy),
        ("জ্যা", "Chord — both ends on circle", 236, 124, 73, 61),
        ("বৃত্তচাপ", "Arc — part of circle", 236, 150, 192, 139),
        ("খাত (বৃত্তকলা)", "Sector — two radii + arc", 236, 176, 163, 133),
        ("স্পর্শক", "Tangent — touches one point", 236, 202, 140, 200),
    ]
    b += [label(*l) for l in labels]
    return wrap("\n".join(b))


def pythagoras_theorem() -> str:
    b = []
    b.append(text("পিথাগোরাসের উপপাদ্য", 8, 22, 13))
    b.append(tri([(50, 80), (50, 200), (210, 200)], "#E3F2FD", "#1565C0", 2.5))
    b.append('<path d="M50 188 L 62 188 L 62 200" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    b.append(text("a = ৩", 44, 145, 12, anchor="end"))
    b.append(text("b = ৪", 130, 217, 12, anchor="middle"))
    b.append(text("c = ৫ (অতিভুজ)", 150, 128, 11, anchor="middle"))
    b.append(text("A", 44, 76, 11, fill="#1565C0") + text("B", 44, 214, 11, fill="#1565C0") + text("C", 216, 214, 11, fill="#1565C0"))
    labels = [
        ("অতিভুজ c", "Hypotenuse — longest side", 236, 70, 170, 170),
        ("সমকোণ (৯০°)", "Right angle", 236, 98, 56, 194),
    ]
    b += [label(*l) for l in labels]
    b.append(text("c² = a² + b²", 236, 146, 17))
    b.append(text("৫² = ৩² + ৪² = ৯ + ১৬ = ২৫", 236, 170, 11))
    b.append(text("Pythagoras: the square on the hypotenuse", 236, 186, 8.5, weight="", fill="#607D8B"))
    b.append(text("equals the sum of the squares on the other two sides", 236, 196, 8.5, weight="", fill="#607D8B"))
    b.append(text("শুধু সমকোণী ত্রিভুজে খাটে", 236, 222, 10, fill="#546E7A"))
    return wrap("\n".join(b))


def cartesian_plane() -> str:
    b = [arrow_defs("arrA", "#37474F")]
    ox, oy = 115, 120
    b.append(text("স্থানাঙ্ক ব্যবস্থা (কার্তেসীয়)", 8, 22, 13))
    for x in range(ox - 90, ox + 100, 20):
        b.append(f'<line x1="{x}" y1="{oy - 3}" x2="{x}" y2="{oy + 3}" stroke="#90A4AE" stroke-width="1"/>')
    for y in range(oy - 90, oy + 100, 20):
        b.append(f'<line x1="{ox - 3}" y1="{y}" x2="{ox + 3}" y2="{y}" stroke="#90A4AE" stroke-width="1"/>')
    b.append(f'<line x1="{ox - 95}" y1="{oy}" x2="{ox + 95}" y2="{oy}" stroke="#37474F" stroke-width="1.5" marker-end="url(#arrA)"/>')
    b.append(f'<line x1="{ox}" y1="{oy + 95}" x2="{ox}" y2="{oy - 95}" stroke="#37474F" stroke-width="1.5" marker-end="url(#arrA)"/>')
    b.append(text("x", ox + 100, oy + 4, 12, fill="#1565C0"))
    b.append(text("y", ox + 5, oy - 98, 12, fill="#1565C0"))
    b.append(text("O", ox - 10, oy + 14, 10, fill="#546E7A"))
    for (x, y), name in (((175, 95), "I"), ((65, 95), "II"), ((65, 150), "III"), ((175, 150), "IV")):
        b.append(text(name, x, y, 11, fill="#78909C", anchor="middle"))
    # point P(3, 2)
    b.append(f'<circle cx="{ox + 60}" cy="{oy - 40}" r="4" fill="#C62828"/>')
    b.append(f'<line x1="{ox + 60}" y1="{oy}" x2="{ox + 60}" y2="{oy - 40}" stroke="#C62828" stroke-width="1" stroke-dasharray="3 3"/>')
    b.append(f'<line x1="{ox}" y1="{oy - 40}" x2="{ox + 60}" y2="{oy - 40}" stroke="#C62828" stroke-width="1" stroke-dasharray="3 3"/>')
    b.append(text("P", ox + 66, oy - 44, 11, fill="#C62828"))
    labels = [
        ("বিন্দু P(৩, ২)", "Point P — x = 3, y = 2", 236, 50, ox + 60, oy - 40),
        ("প্রথম পাদ (+, +)", "Quadrant I", 236, 76, 182, 88),
        ("দ্বিতীয় পাদ (−, +)", "Quadrant II", 236, 102, 58, 88),
        ("তৃতীয় পাদ (−, −)", "Quadrant III", 236, 128, 58, 158),
        ("চতুর্থ পাদ (+, −)", "Quadrant IV", 236, 154, 182, 158),
        ("x-অক্ষ ও y-অক্ষ", "The two axes meet at O", 236, 180, ox, oy),
    ]
    b += [label(*l) for l in labels]
    b.append(text("x-অক্ষের ডানে ধনাত্মক, y-অক্ষের উপরে ধনাত্মক", 236, 214, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))


# ------------------------------------------------------------------ geography
def rock_cycle() -> str:
    b = [arrow_defs("arrR", "#5D4037")]
    b.append(text("শিলা চক্র", 8, 16, 13))

    def box(x, y, w, h, fill, stroke, bn_, en):
        return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="{fill}" stroke="{stroke}" stroke-width="1.5"/>'
                + text(bn_, x + w / 2, y + 16, 10.5, anchor="middle")
                + text(en, x + w / 2, y + 29, 8.5, weight="", fill="#546E7A", anchor="middle"))

    y0, hgt = 70, 36
    xs = (8, 118, 228, 338)
    # chain arrows (gap centres), captions below the chain
    for i, (cap, en) in enumerate((("শীতলীকরণ", "Cooling"), ("ক্ষয়, সঞ্চয়, চাপ", "Weathering, deposition"), ("তাপ ও চাপ", "Heat, pressure"))):
        gx = xs[i] + 80
        b.append(f'<line x1="{gx}" y1="{y0 + hgt / 2}" x2="{gx + 30}" y2="{y0 + hgt / 2}" stroke="#5D4037" stroke-width="2" marker-end="url(#arrR)"/>')
        b.append(text(cap, gx + 15, y0 + hgt + 18, 9, fill="#5D4037", anchor="middle"))
        b.append(text(en, gx + 15, y0 + hgt + 29, 8, weight="", fill="#78909C", anchor="middle"))
    # return loop: metamorphic melts back into magma
    b.append(f'<path d="M{xs[3] + 40} {y0 + hgt} L {xs[3] + 40} 172 L {xs[0] + 40} 172 L {xs[0] + 40} {y0 + hgt + 2}" '
             f'fill="none" stroke="#5D4037" stroke-width="2" marker-end="url(#arrR)"/>')
    b.append(text("গলন (Melting)", xs[1] + 100, 190, 9, fill="#5D4037", anchor="middle"))
    # igneous can turn straight into metamorphic
    b.append(f'<path d="M{xs[0] + 46} {y0} C {xs[0] + 46} 44, {xs[3] + 46} 44, {xs[3] + 46} {y0}" '
             f'fill="none" stroke="#5D4037" stroke-width="2" marker-end="url(#arrR)"/>')
    b.append(text("তাপ ও চাপ", xs[1] + 112, 30, 9, fill="#5D4037", anchor="middle"))
    b.append(text("Heat, pressure", xs[1] + 112, 41, 8, weight="", fill="#78909C", anchor="middle"))
    b.append(box(xs[0], y0, 80, hgt, "#FFAB91", "#BF360C", "ম্যাগমা", "Magma"))
    b.append(box(xs[1], y0, 80, hgt, "#FFCCBC", "#BF360C", "আগ্নেয় শিলা", "Igneous"))
    b.append(box(xs[2], y0, 80, hgt, "#FFF9C4", "#F9A825", "পাললিক শিলা", "Sedimentary"))
    b.append(box(xs[3], y0, 80, hgt, "#D1C4E9", "#4527A0", "রূপান্তরিত শিলা", "Metamorphic"))
    b.append(text("শিলা কখনো নষ্ট হয় না — এক রূপ থেকে আরেক রূপে বদলায়।", 8, 216, 10, fill="#546E7A"))
    b.append(text("পাললিক শিলা গলেও ম্যাগমা হতে পারে।", 8, 230, 10, fill="#546E7A"))
    return wrap("\n".join(b))


def atmosphere_layers() -> str:
    b = []
    b.append(text("বায়ুমণ্ডলের স্তর", 8, 16, 13))
    bands = [
        (26, 52, "#FAFAFA", "#B0BEC5", "এক্সোমণ্ডল", "Exosphere", "উপগ্রহ ঘোরে"),
        (52, 90, "#ECEFF1", "#90A4AE", "থার্মোমণ্ডল", "Thermosphere", "মহাকাশ যাত্রা, অরোরা"),
        (90, 128, "#E1F5FE", "#4FC3F7", "মেসোমণ্ডল", "Mesosphere", "উল্কা এখানে জ্বলে"),
        (128, 170, "#B3E5FC", "#29B6F6", "স্ট্রেটোমণ্ডল", "Stratosphere", "ওজোন স্তর"),
        (170, 215, "#81D4FA", "#039BE5", "সমতাপমণ্ডল", "Troposphere", "আবহাওয়া, মেঘ, বৃষ্টি"),
    ]
    for y0, y1, fill, stroke, bn_, en, fact in bands:
        b.append(f'<rect x="14" y="{y0}" width="212" height="{y1 - y0}" fill="{fill}" stroke="{stroke}" stroke-width="1.2"/>')
        mid = (y0 + y1) / 2
        b.append(text(bn_, 22, mid + 1, 11) + text(en, 22, mid + 12, 9, weight="", fill="#546E7A"))
        b.append(text(fact, 222, mid + 4, 9.5, fill="#37474F", anchor="end"))
    b.append('<rect x="14" y="215" width="212" height="25" fill="#8D6E63"/>')
    b.append(text("পৃথিবীর ভূপৃষ্ঠ", 120, 232, 10, fill="#FFFFFF", anchor="middle"))
    labels = [
        ("আবহাওয়া এখানে হয়", "Weather happens here", 236, 52, 225, 192),
        ("ওজোন স্তর — ক্ষতিকর UV শোষণ করে", "Ozone layer blocks UV", 236, 80, 225, 150),
        ("উল্কা পুড়ে ছাই হয়", "Meteors burn up", 236, 108, 225, 110),
        ("~ ৮০০° গরম, বাতাস খুব পাতলা", "Very hot, very thin air", 236, 136, 225, 72),
        ("বায়ুর ৭৫% নিচের স্তরে", "Most air is in the lowest layer", 236, 164, 225, 200),
    ]
    b += [label(*l) for l in labels]
    b.append(text("উপরে উঠলে বাতাস কমে, চাপ কমে", 236, 206, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))


def volcano() -> str:
    b = []
    b.append(text("আগ্নেয় পর্বতের গঠন", 8, 22, 13))
    # ash cloud
    for (x, y, r) in ((98, 44, 9), (118, 34, 11), (138, 46, 8), (110, 56, 7), (128, 58, 7)):
        b.append(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#BDBDBD" opacity="0.85"/>')
    # lava fountain
    b.append('<path d="M118 60 C 112 45, 120 30, 118 22 M118 60 C 126 48, 132 40, 136 30" stroke="#FF7043" stroke-width="2.5" fill="none" stroke-linecap="round"/>')
    # underground + chamber
    b.append('<rect x="0" y="215" width="232" height="25" fill="#5D4037"/>')
    b.append('<ellipse cx="115" cy="228" rx="48" ry="12" fill="#FF7043" stroke="#BF360C" stroke-width="1.2"/>')
    # the mountain with a crater, cutaway conduit
    b.append('<path d="M25 215 L 100 66 L 110 78 L 126 78 L 136 62 L 205 215 Z" fill="#8D6E63" stroke="#4E342E" stroke-width="1.5"/>')
    b.append('<path d="M108 78 L 128 78 L 134 222 L 96 222 Z" fill="#FF7043" stroke="#BF360C" stroke-width="1"/>')
    b.append('<path d="M128 62 C 142 100, 150 140, 178 215" stroke="#E53935" stroke-width="4" fill="none" stroke-linecap="round"/>')
    b.append('<line x1="0" y1="215" x2="232" y2="215" stroke="#3E2723" stroke-width="1.5"/>')
    labels = [
        ("ছাই ও ধোঁয়ার মেঘ", "Ash and smoke cloud", 236, 44, 138, 40),
        ("গর্ত (ক্রেটার)", "Crater — the opening", 236, 72, 118, 74),
        ("লাভা", "Lava — magma on the surface", 236, 100, 152, 128),
        ("চিম্নি (ম্যাগমার নল)", "Conduit (vent)", 236, 128, 118, 170),
        ("ম্যাগমা চেম্বার", "Magma chamber", 236, 156, 150, 228),
        ("অগ্নুৎপাত: গলিত শিলা, ছাই ও গ্যাস বের হয়", "Eruption", 236, 192, 136, 30),
    ]
    b += [label(*l) for l in labels]
    b.append(text("শীতল হয়ে লাভা আগ্নেয় শিলা তৈরি করে", 236, 224, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))


def river_course() -> str:
    b = [arrow_defs("arrW", "#1E88E5")]
    b.append(text("নদীর গতিপথ", 8, 22, 13))
    b.append(text("ঊর্ধ্বগতি", 40, 40, 10, fill="#5D4037", anchor="middle") + text("Upper", 40, 50, 8.5, weight="", fill="#78909C", anchor="middle"))
    b.append(text("মধ্যগতি", 140, 40, 10, fill="#5D4037", anchor="middle") + text("Middle", 140, 50, 8.5, weight="", fill="#78909C", anchor="middle"))
    b.append(text("নিম্নগতি", 205, 40, 10, fill="#5D4037", anchor="middle") + text("Lower", 205, 50, 8.5, weight="", fill="#78909C", anchor="middle"))
    # sea, plain, plateau, mountains
    b.append('<rect x="188" y="182" width="44" height="58" fill="#90CAF9"/>')
    b.append('<path d="M0 150 C 40 140, 80 145, 120 150 C 160 155, 180 170, 232 185 L 232 240 L 0 240 Z" fill="#A5D6A7"/>')
    b.append('<path d="M118 162 L 118 134 C 132 128, 160 128, 184 134 L 184 166 L 118 166 Z" fill="#D7CCC8"/>')
    b.append('<path d="M0 150 L 0 100 L 22 70 L 40 100 L 58 56 L 78 92 L 96 74 L 118 128 L 126 150 Z" fill="#8D6E63"/>')
    b.append('<path d="M58 56 L 66 68 L 58 72 L 50 66 Z" fill="#FAFAFA"/>')
    b.append('<path d="M22 70 L 28 78 L 22 81 L 16 77 Z" fill="#FAFAFA"/>')
    # the river: source in the mountains, a waterfall, meanders on the plain, delta
    b.append('<path d="M70 86 C 80 100, 94 104, 94 118 L 94 128 C 94 140, 112 146, 128 150 C 150 156, 160 150, 170 160 C 180 170, 190 176, 204 184" '
             'stroke="#1E88E5" stroke-width="3.5" fill="none" stroke-linecap="round" marker-end="url(#arrW)"/>')
    b.append('<path d="M196 178 L 214 172 L 222 186 L 206 194 Z" fill="#C5E1A5" stroke="#7CB342" stroke-width="1"/>')
    b.append(text("সমুদ্র", 214, 214, 10, fill="#0D47A1", anchor="middle"))
    labels = [
        ("উৎস — পাহাড়ের ঝরনা/হিমবাহ", "Source in the mountains", 236, 70, 72, 88),
        ("জলপ্রপাত, V-আকৃতির উপত্যকা", "Waterfall, V-shaped valley", 236, 98, 94, 122),
        ("ব-দ্বীপ — সমভূমিতে বাঁক", "Meanders on the plain", 236, 126, 168, 158),
        ("বদ্বীপ (মোহনা)", "Delta at the mouth", 236, 154, 212, 182),
        ("ব-দ্বীপে বন্যা হয়, পলি জমে", "Flood plain — fertile silt", 236, 182, 150, 172),
    ]
    b += [label(*l) for l in labels]
    b.append(text("ঊর্ধ্বগতিতে স্রোত জোরালো, নিম্নগতিতে ধীর", 236, 214, 9.5, fill="#546E7A"))
    b.append(text("ভারী পলি নিচে নদীর তল ভরাট করে", 236, 227, 9.5, fill="#546E7A"))
    return wrap("\n".join(b))

# ------------------------------------------- batch 3: space, chemistry, physics
def eclipse() -> str:
    b = [text("সূর্যগ্রহণ ও চন্দ্রগ্রহণ", 8, 22, 13)]
    b.append(text("সূর্যগ্রহণ", 8, 44, 10.5, fill="#C62828"))
    b.append(text("সূর্য", 55, 56, 9, anchor="middle", fill="#EF6C00"))
    b.append('<circle cx="55" cy="80" r="20" fill="#FFB300" stroke="#F57F17" stroke-width="1.5"/>')
    for y1, y2 in ((72, 77), (80, 80), (88, 83)):
        b.append(f'<line x1="75" y1="{y1}" x2="126" y2="{y2}" stroke="#F9A825" stroke-width="1"/>')
    b.append('<polygon points="144,74 221,62 221,98 144,86" fill="#B0BEC5" opacity="0.5"/>')
    b.append('<circle cx="205" cy="80" r="16" fill="#42A5F5" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<polygon points="144,74 205,77 205,83 144,86" fill="#37474F" opacity="0.8"/>')
    b.append('<circle cx="135" cy="80" r="9" fill="#78909C" stroke="#455A64" stroke-width="1.2"/>')
    b.append(text("চন্দ্রগ্রহণ", 8, 136, 10.5, fill="#C62828"))
    b.append(text("সূর্য", 55, 148, 9, anchor="middle", fill="#EF6C00"))
    b.append('<circle cx="55" cy="172" r="20" fill="#FFB300" stroke="#F57F17" stroke-width="1.5"/>')
    for y1, y2 in ((164, 168), (172, 172), (180, 176)):
        b.append(f'<line x1="75" y1="{y1}" x2="106" y2="{y2}" stroke="#F9A825" stroke-width="1"/>')
    b.append('<polygon points="134,158 225,166 225,178 134,186" fill="#37474F" opacity="0.7"/>')
    b.append('<circle cx="120" cy="172" r="14" fill="#42A5F5" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<circle cx="200" cy="172" r="9" fill="#78909C" stroke="#B0BEC5" stroke-width="1.2"/>')
    labels = [
        ("চাঁদ - মাঝখানে", "Moon in between", 236, 60, 135, 70),
        ("পৃথিবী", "Earth", 236, 92, 221, 82),
        ("ছায়া (umbra)", "the dark shadow", 236, 124, 160, 172),
        ("চাঁদ ছায়ায়", "Moon in Earth's shadow", 236, 150, 196, 165),
    ]
    b += [label(*l) for l in labels]
    b.append(text("সূর্যগ্রহণ: পৃথিবীতে পড়ে চাঁদের ছায়া", 236, 186, 9.5, weight="", fill="#546E7A"))
    b.append(text("চন্দ্রগ্রহণ: চাঁদ পৃথিবীর ছায়ায় ঢাকে", 236, 199, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def _moon(cx, cy, r, phase):
    dark, lit = "#37474F", "#FFF176"
    parts = [f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{dark}" stroke="#263238" stroke-width="1"/>']

    def arc(sweep_outer, sweep_inner, rx):
        return (f'<path d="M{cx},{cy - r} A{r},{r} 0 0 {sweep_outer} {cx},{cy + r} '
                f'A{rx:.1f},{r} 0 0 {sweep_inner} {cx},{cy - r} Z" fill="{lit}"/>')

    if phase == "full":
        parts.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{lit}"/>')
    elif phase == "wc":
        parts.append(arc(1, 0, r * 0.55))
    elif phase == "fq":
        parts.append(f'<path d="M{cx},{cy - r} A{r},{r} 0 0 1 {cx},{cy + r} Z" fill="{lit}"/>')
    elif phase == "wg":
        parts.append(arc(1, 1, r * 0.5))
    elif phase == "lq":
        parts.append(f'<path d="M{cx},{cy - r} A{r},{r} 0 0 0 {cx},{cy + r} Z" fill="{lit}"/>')
    elif phase == "wgl":
        parts.append(arc(0, 0, r * 0.5))
    elif phase == "wcl":
        parts.append(arc(0, 1, r * 0.55))
    return "".join(parts)


def moon_phases() -> str:
    b = [text("চাঁদের কলা", 8, 22, 13)]
    b.append('<circle cx="24" cy="110" r="11" fill="#FFB300" stroke="#F57F17" stroke-width="1.2"/>')
    for k in range(8):
        a = k * math.pi / 4
        b.append(f'<line x1="{24 + 14 * math.cos(a):.1f}" y1="{110 - 14 * math.sin(a):.1f}" '
                 f'x2="{24 + 20 * math.cos(a):.1f}" y2="{110 - 20 * math.sin(a):.1f}" stroke="#F9A825" stroke-width="1.5"/>')
    b.append(text("সূর্যের আলো", 24, 142, 8.5, weight="", fill="#EF6C00", anchor="middle"))
    phases = ["new", "wc", "fq", "wg", "full", "wgl", "lq", "wcl"]
    for i, ph in enumerate(phases):
        cx = 62 + (i % 4) * 44
        cy = 66 if i < 4 else 150
        b.append(_moon(cx, cy, 15, ph))
        b.append(text("১২৩৪৫৬৭৮"[i], cx, cy + 30, 10, fill="#1565C0", anchor="middle"))
    names = ["অমাবস্যা", "বাড়ন্ত ক্রেসেন্ট", "প্রথম পাদ (অর্ধচন্দ্র)", "বাড়ন্ত গিবাস",
             "পূর্ণিমা", "ক্ষয়িষ্ণু গিবাস", "শেষ পাদ (অর্ধচন্দ্র)", "ক্ষয়িষ্ণু ক্রেসেন্ট"]
    for i, n in enumerate(names):
        b.append(text(f"{'১২৩৪৫৬৭৮'[i]}. {n}", 236, 50 + i * 14, 9.5, weight="bold" if i in (0, 4) else ""))
    b.append(text("আলো সবসময় চাঁদের অর্ধেক আলোকিত করে;", 236, 180, 9.5, weight="", fill="#546E7A"))
    b.append(text("আমরা যে অংশ দেখি, সেটাই তার কলা।", 236, 193, 9.5, weight="", fill="#546E7A"))
    b.append(text("Phases of the moon", 236, 34, 9.5, weight="", fill="#607D8B"))
    return wrap("\n".join(b))


def earth_seasons() -> str:
    cx, cy, rx, ry = 120.0, 125.0, 92.0, 62.0
    b = [text("ঋতুপরিবর্তন কেন হয়", 8, 22, 13)]
    b.append(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="none" stroke="#90A4AE" stroke-width="1" stroke-dasharray="4,3"/>')
    b.append('<circle cx="120" cy="125" r="20" fill="#FFB300" stroke="#F57F17" stroke-width="1.5"/>')
    for k in range(12):
        a = k * math.pi / 6
        b.append(f'<line x1="{120 + 24 * math.cos(a):.1f}" y1="{125 - 24 * math.sin(a):.1f}" '
                 f'x2="{120 + 30 * math.cos(a):.1f}" y2="{125 - 30 * math.sin(a):.1f}" stroke="#F9A825" stroke-width="1.5"/>')
    tilt = math.radians(23.5)
    for (px, py, date, ax, anch) in ((28, 125, "২১ জুন", 28, "middle"), (212, 125, "২২ ডিসেম্বর", 224, "end"),
                                     (120, 63, "২৩ সেপ্টেম্বর", 120, "middle"), (120, 187, "২১ মার্চ", 120, "middle")):
        b.append(f'<line x1="{px + 14 * math.sin(tilt):.1f}" y1="{py - 14 * math.cos(tilt):.1f}" '
                 f'x2="{px - 14 * math.sin(tilt):.1f}" y2="{py + 14 * math.cos(tilt):.1f}" stroke="#546E7A" stroke-width="1.2" stroke-dasharray="3,2"/>')
        b.append(f'<circle cx="{px}" cy="{py}" r="10" fill="#42A5F5" stroke="#1565C0" stroke-width="1.2"/>')
        dx, dy = 120 - px, 125 - py
        n = math.hypot(dx, dy) or 1.0
        ux, uy = dx / n, dy / n
        p1 = (px + 10 * -uy, py + 10 * ux)
        p2 = (px - 10 * -uy, py - 10 * ux)
        c = (px + 2 * 10 * ux, py + 2 * 10 * uy)
        b.append(f'<path d="M{p1[0]:.1f},{p1[1]:.1f} Q{c[0]:.1f},{c[1]:.1f} {p2[0]:.1f},{p2[1]:.1f} Z" fill="#FFF59D"/>')
        b.append(text(date, ax, (104 if py == 125 else (44 if py < 125 else 210)), 9.5, anchor=anch))
    b.append(text("অক্ষ ২৩.৫° হেলানো থাকায় সূর্যের আলো পড়ার কোণ বদলায় - তাই ঋতু।", 8, 230, 9.5, weight="", fill="#546E7A"))
    labels = [
        ("সূর্য", "Sun - at the centre", 236, 50, 140, 113),
        ("অক্ষ সবসময় একই দিকে হেলানো", "Axis tilted 23.5°, same direction", 236, 84, 217, 112),
        ("কক্ষপথ", "Orbit - one round = 1 year", 236, 118, 185, 81),
    ]
    b += [label(*l) for l in labels]
    b.append(text("২১ জুন: উত্তর গোলার্ধে গ্রীষ্ম", 236, 150, 10))
    b.append(text("২২ ডিসেম্বর: উত্তরে শীত", 236, 166, 10))
    b.append(text("মার্চ ও সেপ্টেম্বরে: দিন-রাত সমান", 236, 182, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def atom_structure() -> str:
    cx, cy = 112.0, 122.0
    b = [text("পরমাণুর বোর মডেল (সোডিয়াম)", 8, 22, 13)]
    for r in (32, 58, 84):
        b.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#90CAF9" stroke-width="1.2"/>')
    for r, name in ((32, "K"), (58, "L"), (84, "M")):
        a = math.radians(160)
        b.append(text(name, cx + (r - 9) * math.cos(a), cy - (r - 9) * math.sin(a) + 3, 8.5, weight="", fill="#607D8B"))
    for (dx, dy, kind) in ((0, 0, "p"), (-9, -4, "n"), (9, -4, "p"), (-9, 5, "n"), (9, 5, "n"), (0, -9, "p"), (0, 9, "p")):
        col = "#E53935" if kind == "p" else "#1E88E5"
        b.append(f'<circle cx="{cx + dx}" cy="{cy + dy}" r="5.5" fill="{col}" stroke="#263238" stroke-width="0.8"/>')
    electrons = [(32, 90), (32, 270)] + [(58, 22.5 + 45 * k) for k in range(8)] + [(84, 30)]
    for r, deg in electrons:
        a = math.radians(deg)
        b.append(f'<circle cx="{cx + r * math.cos(a):.1f}" cy="{cy - r * math.sin(a):.1f}" r="4" fill="#FFEB3B" stroke="#F9A825" stroke-width="1"/>')
    labels = [
        ("ইলেকট্রন (-)", "Electron - negative, in shells", 236, 50, 184, 78),
        ("কক্ষপথ K, L, M", "Shells - K is nearest the nucleus", 236, 80, 128, 149),
        ("নিউক্লিয়াস", "Nucleus - protons + neutrons", 236, 110, 124, 116),
        ("প্রোটন (+)", "Proton - positive", 236, 136, 117, 117),
        ("নিউট্রন", "Neutron - no charge", 236, 158, 103, 118),
    ]
    b += [label(*l) for l in labels]
    b.append(text("পরমাণু নিরপেক্ষ: প্রোটন = ইলেকট্রন", 236, 186, 9.5, weight="", fill="#546E7A"))
    b.append(text("K = ২, L = ৮, M = ১ (মোট ১১)", 236, 200, 9.5, weight="", fill="#546E7A"))
    b.append(text("মূলতন্ত্র ইলেকট্রন = শেষ কক্ষপথের ইলেকট্রন", 236, 214, 9.5, weight="", fill="#546E7A"))
    b.append(text("মৌলের রাসায়নিক ধর্ম এর ওপর নির্ভর করে", 236, 228, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def states_of_matter() -> str:
    b = [text("পদার্থের তিন অবস্থা", 8, 22, 13)]
    for x, bn_, en, fill, stroke in ((12, "কঠিন", "Solid", "#C8E6C9", "#2E7D32"),
                                      (84, "তরল", "Liquid", "#BBDEFB", "#1565C0"),
                                      (156, "গ্যাস", "Gas", "#FFECB3", "#EF6C00")):
        b.append(f'<rect x="{x}" y="62" width="58" height="60" rx="6" fill="{fill}" stroke="{stroke}" stroke-width="1.5"/>')
        b.append(text(bn_, x + 29, 138, 11, anchor="middle"))
        b.append(text(en, x + 29, 150, 9, weight="", fill="#607D8B", anchor="middle"))
    for i in range(5):
        for j in range(5):
            b.append(f'<circle cx="{20 + i * 10.5:.1f}" cy="{70 + j * 10.5:.1f}" r="3.8" fill="#43A047"/>')
    for (x, y) in ((92, 70), (104, 68), (118, 72), (134, 69), (96, 82), (112, 84), (128, 80), (140, 90),
                   (90, 96), (108, 98), (124, 100), (138, 104), (94, 112), (110, 114), (130, 114), (100, 88),
                   (120, 90), (136, 118), (92, 118), (116, 108)):
        b.append(f'<circle cx="{x}" cy="{y}" r="3.8" fill="#1E88E5"/>')
    for (x, y) in ((166, 72), (190, 68), (206, 80), (172, 94), (198, 100), (164, 112), (210, 114)):
        b.append(f'<circle cx="{x}" cy="{y}" r="3.8" fill="#EF6C00"/>')
    for (x1, x2) in ((41, 113), (113, 185)):
        b.append(f'<line x1="{x1 + 7}" y1="54" x2="{x2 - 7}" y2="54" stroke="#546E7A" stroke-width="1.2"/>'
                 + _head(x1, 54, -1, 0, "#546E7A") + _head(x2, 54, 1, 0, "#546E7A"))
    b.append(text("গলন / জমন", 77, 44, 8.5, anchor="middle"))
    b.append(text("বাষ্পীভবন", 149, 36, 8.5, anchor="middle"))
    b.append(text("ঘনীভবন", 149, 46, 8.5, anchor="middle"))
    labels = [
        ("কঠিন", "Solid - fixed shape and volume", 236, 56, 66, 66),
        ("তরল", "Liquid - fixed volume, no shape", 236, 86, 138, 66),
        ("গ্যাস", "Gas - no fixed shape or volume", 236, 116, 210, 66),
    ]
    b += [label(*l) for l in labels]
    facts = ["কণার বিন্যাস: কঠিনে ঘন ও নিয়মিত,", "তরলে কম ঘন, গ্যাসে খুব দূরে দূরে।",
             "আকর্ষণ বল: কঠিন > তরল > গ্যাস", "গলনাঙ্কে কঠিন তরল হয়, স্ফুটনাঙ্কে",
             "তরল গ্যাস হয়।", "ঊর্ধ্বপাতন: কঠিন সরাসরি গ্যাস"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 150 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def chemical_bond() -> str:
    b = [arrow_defs("arrE", "#F57F17"), text("রাসায়নিক বন্ধন: আয়নিক ও সমযোজী", 8, 22, 13)]
    b.append(text("আয়নিক বন্ধন", 14, 44, 11, fill="#C62828"))
    b.append(text("সমযোজী বন্ধন", 128, 44, 11, fill="#1565C0"))
    b.append('<circle cx="42" cy="90" r="17" fill="#CFD8DC" stroke="#546E7A" stroke-width="1.5"/>')
    b.append(text("Na", 42, 95, 12, anchor="middle"))
    b.append('<circle cx="42" cy="67" r="3" fill="#F57F17"/>')
    b.append('<circle cx="100" cy="90" r="17" fill="#A5D6A7" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append(text("Cl", 100, 95, 12, anchor="middle"))
    for k in range(8):
        if k == 4:
            continue
        a = math.radians(k * 45)
        b.append(f'<circle cx="{100 + 22 * math.cos(a):.1f}" cy="{90 - 22 * math.sin(a):.1f}" r="3" fill="#F57F17"/>')
    b.append('<path d="M52,70 Q 66,56 80,76" fill="none" stroke="#F57F17" stroke-width="1.3" marker-end="url(#arrE)"/>')
    b.append('<circle cx="42" cy="170" r="15" fill="#CFD8DC" stroke="#546E7A" stroke-width="1.5"/>')
    b.append(text("Na", 42, 175, 11, anchor="middle"))
    b.append('<circle cx="57" cy="156" r="6.5" fill="#E53935"/>')
    b.append(text("+", 57, 160, 10, fill="#FFFFFF", anchor="middle"))
    b.append('<circle cx="100" cy="170" r="15" fill="#A5D6A7" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append(text("Cl", 100, 175, 11, anchor="middle"))
    b.append('<circle cx="85" cy="156" r="6.5" fill="#1E88E5"/>')
    b.append(text("-", 85, 160, 10, fill="#FFFFFF", anchor="middle"))
    b.append(f'<line x1="60" y1="170" x2="82" y2="170" stroke="#C62828" stroke-width="1.2"/>'
             + _head(60, 170, -1, 0, "#C62828") + _head(82, 170, 1, 0, "#C62828"))
    b.append(text("আকর্ষণ", 71, 200, 9, anchor="middle", fill="#C62828"))
    b.append('<circle cx="160" cy="90" r="17" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<circle cx="192" cy="90" r="17" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append(text("H", 151, 95, 12, anchor="middle"))
    b.append(text("H", 201, 95, 12, anchor="middle"))
    b.append('<circle cx="176" cy="85" r="3" fill="#F57F17"/><circle cx="176" cy="95" r="3" fill="#F57F17"/>')
    b.append(text("H + H = H2", 176, 132, 10.5, anchor="middle"))
    b.append(text("অণু (molecule)", 176, 146, 8.5, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("সমযোজী বন্ধনে ইলেকট্রন জোড়া হয়ে ভাগ হয়", 128, 176, 9.5, weight="", fill="#546E7A"))
    b.append(text("যেমন H2, O2, Cl2, H2O, CH4", 128, 190, 9.5, weight="", fill="#546E7A"))
    labels = [
        ("আয়নিক বন্ধন", "Ionic - electron given and taken", 236, 56, 112, 78),
        ("সমযোজী বন্ধন", "Covalent - electrons shared", 236, 86, 206, 86),
    ]
    b += [label(*l) for l in labels]
    facts = ["আয়নিক: ধাতু + অধাতু (NaCl, MgO)", "সমযোজী: অধাতু + অধাতু (H2, H2O)",
             "বন্ধন হয় বহিঃস্থ ইলেকট্রন", "সাজানোর জন্য - অষ্টক পূরণ করতে।",
             "আয়নিক যৌগ: জলে দ্রবণীয়,", "দ্রবণে বিদ্যুৎ পরিবহন করে।",
             "সমযোজী যৌগ: সাধারণত গলনাঙ্ক কম"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 118 + i * 14 + (14 if i >= 4 else 0), 9.5, weight="bold" if i in (0, 1) else "", fill=INK if i < 2 else "#546E7A"))
    return wrap("\n".join(b))


def ph_scale() -> str:
    b = [text("pH স্কেল: এসিড, নিরপেক্ষ ও ক্ষার", 8, 22, 13)]
    x0, segw, y = 20.0, 13.0, 108
    cols = ["#C62828", "#D32F2F", "#E53935", "#F4511E", "#FB8C00", "#FFA000", "#FFC107", "#9CCC65",
            "#66BB6A", "#43A047", "#26A69A", "#00ACC1", "#1E88E5", "#3949AB", "#5E35B1"]
    for i, c in enumerate(cols):
        b.append(f'<rect x="{x0 + i * segw:.0f}" y="{y}" width="{segw:.0f}" height="24" fill="{c}"/>')
        b.append(f'<text x="{x0 + i * segw + segw / 2:.0f}" y="{y + 40}" font-size="9" {FONT_EN} fill="#37474F" text-anchor="middle">{i}</text>')
    b.append(f'<rect x="{x0:.0f}" y="{y}" width="{segw * 15:.0f}" height="24" fill="none" stroke="#37474F" stroke-width="1"/>')
    b.append(text("এসিড", 50, 172, 11, fill="#C62828"))
    b.append(text("Acid, pH under 7", 50, 184, 9, weight="", fill="#607D8B"))
    b.append(text("নিরপেক্ষ", 118, 172, 11, anchor="middle", fill="#2E7D32"))
    b.append(text("Neutral, pH 7", 118, 184, 9, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("ক্ষার", 200, 172, 11, anchor="end", fill="#4527A0"))
    b.append(text("Base, pH over 7", 200, 184, 9, weight="", fill="#607D8B", anchor="end"))
    for ph, name, ly in ((2, "লেবুর রস", 78), (4, "ভিনেগার", 62), (7, "বিশুদ্ধ পানি", 78), (11, "সাবান", 78), (13, "ধোয়ার সোডা", 62)):
        x = x0 + (ph + 0.5) * segw
        b.append(f'<line x1="{x:.0f}" y1="{y - 2}" x2="{x:.0f}" y2="{ly + 4}" stroke="#78909C" stroke-width="1"/>')
        b.append(text(name, x, ly, 9, anchor="middle", fill="#37474F"))
    labels = [
        ("এসিড", "Acid - sour, litmus turns red", 236, 56, 46, 120),
        ("নিরপেক্ষ", "Neutral - pure water, pH 7", 236, 86, 118, 120),
        ("ক্ষার", "Base - bitter, slippery, pH > 7", 236, 116, 196, 120),
    ]
    b += [label(*l) for l in labels]
    facts = ["লিটমাস: এসিডে লাল, ক্ষারে নীল", "মিথাইল অরেঞ্জ: এসিডে লাল, ক্ষারে হলুদ",
             "ফেনফথ্যালিন: ক্ষারে গোলাপি", "pH কম = H+ বেশি; pH বেশি = OH- বেশি",
             "প্রতি ১ একক pH = H+ ১০ গুণ কম বা বেশি", "রক্তের pH প্রায় ৭.৪"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 146 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def blast_furnace() -> str:
    b = [arrow_defs("arrA", "#C62828"), arrow_defs("arrG", "#78909C"), text("ব্লাস্ট ফার্নেস", 8, 22, 13)]
    b.append('<path d="M98,42 L122,42 L144,120 L136,165 L136,195 L84,195 L84,165 L76,120 Z" fill="#ECEFF1" stroke="#546E7A" stroke-width="2"/>')
    b.append('<path d="M100,50 L120,50 L140,118 L80,118 Z" fill="#B0BEC5" opacity="0.5"/>')
    b.append('<path d="M80,118 L140,118 L134,162 L86,162 Z" fill="#FFAB91" opacity="0.8"/>')
    b.append('<rect x="86" y="164" width="48" height="30" fill="#FFD54F"/>')
    b.append(text("১৫০০°", 110, 150, 9, fill="#BF360C", anchor="middle"))
    b.append(text("গলিত লোহা", 110, 184, 8.5, fill="#3E2723", anchor="middle"))
    b.append('<polygon points="96,30 124,30 122,42 98,42" fill="#90A4AE" stroke="#546E7A" stroke-width="1"/>')
    b.append('<line x1="60" y1="150" x2="84" y2="150" stroke="#C62828" stroke-width="2" marker-end="url(#arrA)"/>')
    b.append(text("গরম বাতাস", 30, 166, 8.5, anchor="middle", fill="#C62828"))
    b.append('<line x1="136" y1="172" x2="172" y2="172" stroke="#78909C" stroke-width="3"/>')
    b.append('<line x1="136" y1="190" x2="172" y2="190" stroke="#F57F17" stroke-width="3"/>')
    b.append('<path d="M130,42 Q 136,32 150,30" fill="none" stroke="#78909C" stroke-width="1.3" marker-end="url(#arrG)"/>')
    b.append(text("গ্যাস", 154, 32, 9, fill="#546E7A"))
    labels = [
        ("আকরিক, কোক্স, চুনাপাথর", "Iron ore, coke, limestone", 236, 50, 122, 46),
        ("গরম বাতাস প্রবেশ", "Hot air blast (tuyeres)", 236, 80, 86, 150),
        ("স্ল্যাগ", "Slag - floats on the iron", 236, 110, 150, 172),
        ("গলিত লোহা", "Molten iron (pig iron)", 236, 140, 150, 190),
    ]
    b += [label(*l) for l in labels]
    facts = ["Fe2O3 + 3CO = 2Fe + 3CO2", "কোক্স জ্বলে CO তৈরি করে, CO আকরিকের",
             "অক্সিজেন নিয়ে লোহা ছাড়ায়।", "চুনাপাথর ময়লা গলে স্ল্যাগ হয়",
             "ঢালাই লোহা (pig iron) এভাবে পাওয়া যায়"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 168 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def fractional_distillation() -> str:
    b = [arrow_defs("arrO", "#6D4C41"), text("ভগ্নাংশন পরিশোধন কলাম", 8, 22, 13)]
    x, w = 96.0, 30.0
    for c, y0, y1 in (("#BBDEFB", 40, 70), ("#B2DFDB", 70, 100), ("#FFF9C4", 100, 130), ("#FFE0B2", 130, 160), ("#FFCCBC", 160, 190)):
        b.append(f'<rect x="{x:.0f}" y="{y0}" width="{w:.0f}" height="{y1 - y0}" fill="{c}" stroke="#78909C" stroke-width="1"/>')
    b.append('<rect x="86" y="192" width="50" height="14" rx="3" fill="#FF8A65" stroke="#BF360C" stroke-width="1"/>')
    b.append(text("চুল্লি", 111, 202, 8, fill="#FFFFFF", anchor="middle"))
    b.append('<line x1="30" y1="170" x2="92" y2="170" stroke="#6D4C41" stroke-width="2.5" marker-end="url(#arrO)"/>')
    b.append(text("অপরিশোধিত তেল", 30, 160, 8.5, fill="#5D4037"))
    for y in (55, 85, 115, 145, 175):
        b.append(f'<line x1="{x + w:.0f}" y1="{y}" x2="150" y2="{y}" stroke="#546E7A" stroke-width="2"/>')
        b.append(f'<circle cx="150" cy="{y}" r="2.5" fill="#546E7A"/>')
    b.append(text("ঠান্ডা", 60, 52, 9, fill="#1565C0") + text("২০°", 60, 64, 9, fill="#1565C0"))
    b.append(text("গরম", 60, 182, 9, fill="#C62828") + text("৪০০°", 60, 194, 9, fill="#C62828"))
    labels = [
        ("পেট্রোলিয়াম গ্যাস, গ্যাসোলিন", "Gas, gasoline - under 40°C", 236, 50, 150, 55),
        ("কেরোসিন", "Kerosene - jet fuel, 170°C", 236, 80, 150, 85),
        ("ডিজেল", "Diesel - 270°C", 236, 110, 150, 115),
        ("লুব্রিকেটিং তেল, মোম", "Lubricating oil, wax", 236, 140, 150, 145),
        ("রিডিম তেল, বিটুমেন", "Residue: bitumen for roads", 236, 170, 150, 175),
    ]
    b += [label(*l) for l in labels]
    facts = ["তাপমাত্রা কমলে ভারী অংশ তরল হয়ে নিচে", "নামে, হালকা অংশ ওপরে উঠে জমা হয়।",
             "এটি পদার্থের তাপীয় পৃথকীকরণ"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 200 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def concave_mirror() -> str:
    y0 = 120.0
    b = [text("গোলীয় দর্পণে আলোক চিত্র", 8, 22, 13)]
    b.append(f'<line x1="14" y1="{y0}" x2="214" y2="{y0}" stroke="#37474F" stroke-width="1"/>')
    b.append('<line x1="150" y1="78" x2="150" y2="162" stroke="#1565C0" stroke-width="3"/>')
    for yy in range(80, 162, 8):
        b.append(f'<line x1="150" y1="{yy}" x2="156" y2="{yy + 5}" stroke="#1565C0" stroke-width="1"/>')
    for x, name in ((90, "C"), (120, "F")):
        b.append(f'<circle cx="{x}" cy="{y0}" r="2.5" fill="#263238"/>' + text(name, x, 114, 11, anchor="middle"))
    b.append(text("P", 156, 172, 11))
    b.append(f'<line x1="60" y1="{y0}" x2="60" y2="90" stroke="#C62828" stroke-width="2.5"/>' + _head(60, 88, 0, -1, "#C62828"))
    b.append(text("বস্তু", 60, 80, 10, anchor="middle", fill="#C62828"))
    b.append(f'<line x1="105" y1="{y0}" x2="105" y2="134" stroke="#6A1B9A" stroke-width="2.5"/>' + _head(105, 136, 0, 1, "#6A1B9A"))
    b.append(text("প্রতিবিম্ব", 105, 160, 10, anchor="middle", fill="#6A1B9A"))
    b.append('<polyline points="60,88 150,88 90,152" fill="none" stroke="#F9A825" stroke-width="1.3"/>')
    b.append('<polyline points="60,88 120,120 150,136 90,136" fill="none" stroke="#F9A825" stroke-width="1.3"/>')
    labels = [
        ("গোলীয় দর্পণ (অবতল)", "Concave mirror", 236, 50, 153, 100),
        ("বক্রতা কেন্দ্র C", "Centre of curvature, C", 236, 80, 90, 120),
        ("ফোকাস F", "Principal focus, F = CP/2", 236, 110, 120, 120),
        ("প্রতিবিম্ব: বাস্তব, উল্টো, ছোট", "Image: real, inverted, diminished", 236, 146, 108, 134),
    ]
    b += [label(*l) for l in labels]
    facts = ["বস্তু C-এর বাইরে: প্রতিবিম্ব F ও C-এর মাঝে,", "বাস্তব, উল্টো, ছোট।",
             "দর্পণ সূত্র: 1/v + 1/u = 1/f, f = R/2", "উত্তল দর্পণে সবসময় ছোট, সোজা, আভাস প্রতিবিম্ব"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 172 + i * 14 + (14 if i >= 2 else 0), 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def electromagnet() -> str:
    b = [arrow_defs("arrF", "#C62828"), text("ইলেকট্রোম্যাগনেট (সোলেনয়েড)", 8, 22, 13)]
    b.append('<rect x="44" y="96" width="150" height="36" rx="6" fill="#B0BEC5" stroke="#546E7A" stroke-width="1.5"/>')
    for i in range(10):
        x = 56 + i * 14
        b.append(f'<path d="M{x},96 A 7,22 0 0 0 {x},132" fill="none" stroke="#8D2F0F" stroke-width="1.5" stroke-dasharray="3,3"/>')
    for i in range(10):
        x = 56 + i * 14
        b.append(f'<path d="M{x},96 A 7,22 0 0 1 {x},132" fill="none" stroke="#D84315" stroke-width="3"/>')
    b.append('<line x1="50" y1="114" x2="188" y2="114" stroke="#C62828" stroke-width="1.2" stroke-dasharray="4,3" marker-end="url(#arrF)"/>')
    b.append(text("N", 40, 90, 12, fill="#C62828"))
    b.append(text("S", 196, 90, 12, fill="#1565C0"))
    for (x1, y1, x2, y2) in ((44, 104, 24, 100), (44, 114, 20, 114), (44, 124, 24, 128)):
        b.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#78909C" stroke-width="3" stroke-linecap="round"/>')
    b.append('<polyline points="194,132 194,186 116,186" fill="none" stroke="#C62828" stroke-width="1.8"/>')
    b.append('<line x1="116" y1="176" x2="116" y2="196" stroke="#37474F" stroke-width="2"/>')
    b.append('<line x1="104" y1="172" x2="104" y2="200" stroke="#37474F" stroke-width="4"/>')
    b.append('<polyline points="104,186 78,186 66,176" fill="none" stroke="#C62828" stroke-width="1.8"/>')
    b.append('<line x1="66" y1="186" x2="44" y2="186" stroke="#C62828" stroke-width="1.8"/>')
    b.append('<line x1="44" y1="186" x2="44" y2="132" stroke="#C62828" stroke-width="1.8"/>')
    b.append('<circle cx="78" cy="186" r="2.5" fill="#37474F"/><circle cx="66" cy="186" r="2.5" fill="#37474F"/>')
    b.append(_head(194, 160, 0, 1, "#C62828") + _head(90, 186, -1, 0, "#C62828"))
    b.append(text("+", 100, 170, 10, fill="#C62828", anchor="middle"))
    b.append(text("-", 120, 170, 10, fill="#1565C0", anchor="middle"))
    b.append(text("ব্যাটারি", 110, 214, 9, anchor="middle"))
    b.append(text("সুইচ", 72, 200, 8.5, anchor="middle"))
    labels = [
        ("সোলেনয়েড", "Solenoid - wire wound in a coil", 236, 50, 160, 98),
        ("মোচাকৃত লোহার কোর", "Soft iron core - stronger magnet", 236, 80, 120, 114),
        ("N ও S মেরু", "Current direction sets the poles", 236, 110, 196, 92),
        ("তড়িৎ প্রবাহ", "Current from the battery", 236, 140, 194, 160),
    ]
    b += [label(*l) for l in labels]
    facts = ["তড়িৎ বন্ধ করলে চুম্বকত্ব হারায়;", "দিক বদলালে মেরু বদলায়।",
             "কয়েল বেশি ও কারেন্ট বেশি = শক্তিশালী", "ব্যবহার: ক্রেন, বৈদ্যুতিক ঘণ্টা, রিলে, MRI"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 170 + i * 14 + (14 if i >= 2 else 0), 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def human_skeleton() -> str:
    bone, edge = "#F5F5F5", "#455A64"

    def line(x1, y1, x2, y2, w=5, c=bone):
        return f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>'

    def bone_line(x1, y1, x2, y2):
        return line(x1, y1, x2, y2, 7, edge) + line(x1, y1, x2, y2, 5)

    cx = 118
    b = [text("মানব কঙ্কাল", 8, 22, 13)]
    b.append(f'<circle cx="{cx}" cy="52" r="15" fill="{bone}" stroke="{edge}" stroke-width="1.5"/>')
    b.append(f'<path d="M{cx - 9},62 L{cx - 7},74 L{cx + 7},74 L{cx + 9},62" fill="{bone}" stroke="{edge}" stroke-width="1.5"/>')
    b.append(f'<circle cx="{cx - 5}" cy="50" r="1.8" fill="{edge}"/><circle cx="{cx + 5}" cy="50" r="1.8" fill="{edge}"/>')
    for k in range(7):
        b.append(f'<rect x="{cx - 3.5}" y="{78 + k * 8}" width="7" height="6" rx="1.5" fill="{bone}" stroke="{edge}" stroke-width="1"/>')
    for s in (-1, 1):
        b.append(bone_line(cx + s * 4, 80, cx + s * 28, 84))
        for k in range(5):
            y = 88 + k * 9
            b.append(f'<path d="M{cx},{y} Q {cx + s * 22},{y + 4} {cx + s * 26},{y + 12}" fill="none" stroke="{edge}" stroke-width="4" stroke-linecap="round"/>')
            b.append(f'<path d="M{cx},{y} Q {cx + s * 22},{y + 4} {cx + s * 26},{y + 12}" fill="none" stroke="{bone}" stroke-width="2.2" stroke-linecap="round"/>')
        hx = cx + s * 44
        b.append(bone_line(cx + s * 28, 86, hx, 124))
        b.append(bone_line(hx, 126, hx + s * 6, 160))
        b.append(f'<circle cx="{hx + s * 6}" cy="167" r="5.5" fill="{bone}" stroke="{edge}" stroke-width="1.2"/>')
    b.append(f'<path d="M{cx - 20},132 Q {cx},126 {cx + 20},132 L {cx + 15},152 Q {cx},146 {cx - 15},152 Z" fill="{bone}" stroke="{edge}" stroke-width="1.5"/>')
    for s in (-1, 1):
        b.append(bone_line(cx + s * 9, 150, cx + s * 12, 192))
        b.append(f'<circle cx="{cx + s * 12}" cy="194" r="4" fill="{bone}" stroke="{edge}" stroke-width="1.2"/>')
        b.append(bone_line(cx + s * 12, 198, cx + s * 13, 226))
        b.append(line(cx + s * 13, 228, cx + s * 13 + s * 14, 230, 4))
    b.append(label_end("করোটিকা (খুলি)", "Skull", 98, 46, 106, 50))
    b.append(label_end("হাতের হাড়", "Arm bones", 60, 124, 74, 124))
    labels = [
        ("কাঁধের হাড়", "Collar bone (clavicle)", 236, 60, 142, 83),
        ("পাঞ্জরাস্থি", "Ribs - guard heart and lungs", 236, 90, 143, 100),
        ("মেরুদণ্ড", "Spine (back bone)", 236, 120, 121, 112),
        ("শ্রোণিচক্র", "Pelvis (hip bone)", 236, 150, 134, 142),
        ("উরুর হাড় (ফিমার)", "Femur - the longest bone", 236, 180, 128, 176),
        ("পায়ের হাড়", "Tibia, fibula", 236, 210, 130, 214),
    ]
    b += [label(*l) for l in labels]
    b.append(text("মোট হাড় ২০৬টি (প্রাপ্তবয়স্ক)", 236, 232, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def kidney_nephron() -> str:
    b = [text("বৃক্ক ও নেফ্রন", 8, 22, 13)]
    b.append('<path d="M70,34 C 100,36 108,70 102,98 C 96,124 70,134 50,128 C 32,122 28,104 36,92 C 42,82 34,72 36,60 C 38,42 52,33 70,34 Z" fill="#EF9A9A" stroke="#C62828" stroke-width="1.5"/>')
    b.append('<path d="M42,78 C 50,70 56,72 58,82 C 60,92 52,100 44,96 C 38,92 38,84 42,78 Z" fill="#FFCDD2" stroke="#E53935" stroke-width="1"/>')
    b.append(f'<line x1="12" y1="66" x2="40" y2="76" stroke="#D32F2F" stroke-width="3"/>' + _head(40, 76, 28, 10, "#D32F2F"))
    b.append(f'<line x1="12" y1="88" x2="40" y2="84" stroke="#1976D2" stroke-width="3"/>' + _head(12, 88, -28, -4, "#1976D2"))
    b.append('<path d="M44,98 C 42,110 40,122 40,136" fill="none" stroke="#FBC02D" stroke-width="3"/>')
    b.append(text("ধমনী", 8, 58, 8.5, fill="#C62828"))
    b.append(text("শিরা", 8, 102, 8.5, fill="#1565C0"))
    b.append(text("মূত্রনালী", 8, 136, 8.5, fill="#F9A825"))
    b.append('<rect x="46" y="140" width="14" height="82" rx="3" fill="#FFF3E0" stroke="#F57F17" stroke-width="1.2"/>')
    b.append('<path d="M184,160 C 170,140 156,180 142,160 C 132,150 126,170 116,160 L 116,204 A 12,12 0 0 1 92,204 L 92,158 C 82,146 76,170 66,164 L 60,164" fill="none" stroke="#6A1B9A" stroke-width="2.5" stroke-linejoin="round"/>')
    b.append('<circle cx="198" cy="160" r="14" fill="#E1BEE7" stroke="#6A1B9A" stroke-width="1.5"/>')
    b.append('<path d="M190,162 C 192,152 204,154 202,162 C 200,170 190,168 192,160" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    b.append('<path d="M196,166 C 200,170 206,164 202,158" fill="none" stroke="#C62828" stroke-width="1.5"/>')
    labels = [
        ("বৃক্ক", "Kidney - about a million nephrons", 236, 50, 92, 60),
        ("গ্লোমেরুলাস", "Glomerulus - blood is filtered", 236, 150, 200, 158),
        ("বোম্যানের ক্যাপসূল", "Bowman's capsule", 236, 176, 208, 148),
        ("হেনলির লুপ", "Loop of Henle", 236, 202, 104, 206),
        ("সংগ্রাহক নালী", "Collecting duct, then the ureter", 236, 228, 53, 220),
    ]
    b += [label(*l) for l in labels]
    facts = ["ধমনীতে রক্ত আসে, মূত্রনালীতে মূত্র যায়", "নেফ্রন = বৃক্কের কার্যকরী একক",
             "ছাঁকন, পুনঃশোষণ, মূত্র তৈরি"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 72 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def human_brain() -> str:
    b = [text("মস্তিষ্কের গঠন", 8, 22, 13)]
    b.append('<path d="M62,78 C 68,40 160,30 196,64 C 222,90 206,134 162,140 L 100,140 C 68,138 56,112 62,78 Z" fill="#FFCCBC" stroke="#D84315" stroke-width="2"/>')
    for d in ("M76,84 Q 100,62 126,82 T 180,78", "M70,104 Q 108,88 148,102 T 200,96", "M84,124 Q 124,108 164,122"):
        b.append(f'<path d="{d}" fill="none" stroke="#EF6C00" stroke-width="1.3"/>')
    b.append('<ellipse cx="168" cy="164" rx="32" ry="20" fill="#FFE0B2" stroke="#EF6C00" stroke-width="1.5"/>')
    for d in ("M140,158 Q 168,150 196,158", "M138,168 Q 168,160 198,168", "M144,176 Q 168,170 192,176"):
        b.append(f'<path d="{d}" fill="none" stroke="#EF6C00" stroke-width="1"/>')
    b.append('<path d="M106,140 L 126,140 L 122,196 L 112,196 Z" fill="#FFCCBC" stroke="#D84315" stroke-width="1.5"/>')
    b.append('<line x1="117" y1="196" x2="119" y2="232" stroke="#D84315" stroke-width="9" stroke-linecap="round"/>')
    b.append('<line x1="117" y1="196" x2="119" y2="232" stroke="#FFCCBC" stroke-width="6" stroke-linecap="round"/>')
    labels = [
        ("বড় মস্তিষ্ক (সেরিব্রাম)", "Cerebrum - thinking, memory, will", 236, 50, 190, 60),
        ("ছোট মস্তিষ্ক (সেরিবেলাম)", "Cerebellum - balance, coordination", 236, 80, 198, 152),
        ("মেডুলা অবলঙগাটা", "Medulla - heartbeat, breathing", 236, 110, 124, 146),
    ]
    b += [label(*l) for l in labels]
    b.append(label_end("সুষুম্নাকাণ্ড", "Spinal cord", 100, 226, 114, 224))
    facts = ["ইচ্ছাকৃত কাজ চালায় সেরিব্রাম;", "হৃদস্পন্দন, শ্বাস-প্রশ্বাস মেডুলা;",
             "ভারসাম্য রাখে সেরিবেলাম।", "স্নায়ুতন্ত্রের কেন্দ্র মস্তিষ্ক - সংবেদন,",
             "সিদ্ধান্ত ও নির্দেশ এখান থেকেই যায়।", "মেরুদণ্ডের ভেতর সুষুম্নাকাণ্ড থাকে।"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 140 + i * 14 + (10 if i >= 3 else 0), 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def human_ear() -> str:
    b = [text("কানের গঠন", 8, 22, 13)]
    b.append('<path d="M54,96 C 26,66 4,96 18,126 C 26,144 44,146 50,132 C 44,130 36,122 38,110 C 40,100 46,96 54,96 Z" fill="#FFCCBC" stroke="#8D6E63" stroke-width="2"/>')
    b.append('<rect x="48" y="100" width="52" height="12" fill="#FFCCBC" stroke="#8D6E63" stroke-width="1.5"/>')
    b.append('<ellipse cx="128" cy="106" rx="26" ry="14" fill="#FFF3E0" stroke="#D7CCC8" stroke-width="1"/>')
    b.append('<line x1="100" y1="92" x2="100" y2="120" stroke="#6D4C41" stroke-width="3"/>')
    b.append('<polyline points="104,106 112,112 124,104 134,110" fill="none" stroke="#5D4037" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>')
    for (x, y) in ((112, 112), (124, 104)):
        b.append(f'<circle cx="{x}" cy="{y}" r="2.5" fill="#8D6E63"/>')
    b.append('<line x1="138" y1="100" x2="138" y2="112" stroke="#6D4C41" stroke-width="2"/>')
    b.append('<path d="M150,106 C 150,86 190,82 200,100 C 206,114 190,128 174,124 C 162,120 160,106 172,102 C 180,99 186,108 180,112" fill="#FFE0B2" stroke="#8D6E63" stroke-width="2"/>')
    for (x, y, r) in ((166, 78, 9), (180, 76, 8), (173, 68, 7)):
        b.append(f'<circle cx="{x}" cy="{y}" r="{r}" fill="none" stroke="#8D6E63" stroke-width="2"/>')
    b.append('<line x1="200" y1="106" x2="222" y2="106" stroke="#F9A825" stroke-width="3"/>')
    b.append('<path d="M114,118 C 104,132 92,146 76,158" fill="none" stroke="#A1887F" stroke-width="5" stroke-linecap="round"/>')
    b.append('<path d="M114,118 C 104,132 92,146 76,158" fill="none" stroke="#D7CCC8" stroke-width="2" stroke-linecap="round"/>')
    b.append(text("কানের লতি", 30, 182, 10, anchor="middle"))
    b.append(text("Pinna", 30, 193, 8.5, weight="", fill="#607D8B", anchor="middle"))
    b.append(text("কর্ণনালী", 74, 92, 9.5, anchor="middle"))
    labels = [
        ("অর্ধবৃত্তাকার নালী", "Semicircular canals - balance", 236, 50, 188, 74),
        ("কক্লিয়া (শামুক)", "Cochlea - hearing starts here", 236, 80, 198, 104),
        ("শ্রবণ স্নায়ু", "Auditory nerve to the brain", 236, 110, 216, 106),
        ("কর্ণপটহ (ইয়ারড্রাম)", "Eardrum - vibrates with sound", 236, 150, 101, 118),
        ("ইউস্টেচিয়ান নালী", "Eustachian tube - equalises air", 236, 180, 96, 142),
        ("তিনটি ছোট হাড়", "Ossicles - malleus, incus, stapes", 236, 210, 118, 110),
    ]
    b += [label(*l) for l in labels]
    b.append(text("শব্দের কম্পন কর্ণপটহে লেগে শ্রবণ স্নায়ু দিয়ে মস্তিষ্কে যায়", 8, 232, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def cell_division() -> str:
    b = [text("কোষ বিভাজন (মাইটোসিস)", 8, 22, 13)]
    xs = [26, 69, 112, 155, 198]
    cy = 100.0
    stages = [("ইন্টারফেজ", "Interphase"), ("মেটাফেজ", "Metaphase"), ("অ্যানাফেজ", "Anaphase"),
              ("টেলোফেজ", "Telophase"), ("দুই কন্যা কোষ", "Daughter cells")]
    for i, x in enumerate(xs):
        bn_, en = stages[i]
        anch = "end" if i == 4 else "middle"
        lx = 224 if i == 4 else x
        if i == 4:
            for dx in (-9, 9):
                b.append(f'<circle cx="{x + dx}" cy="{cy}" r="15" fill="#E3F2FD" stroke="#1E88E5" stroke-width="1.5"/>')
                b.append(f'<circle cx="{x + dx}" cy="{cy}" r="6" fill="#C5CAE9" stroke="#5E35B1" stroke-width="1"/>')
        else:
            b.append(f'<circle cx="{x}" cy="{cy}" r="18" fill="#E3F2FD" stroke="#1E88E5" stroke-width="1.5"/>')
        if i == 0:
            b.append(f'<circle cx="{x}" cy="{cy}" r="9" fill="#C5CAE9" stroke="#5E35B1" stroke-width="1"/>')
            b.append(f'<path d="M{x - 6},{cy} C {x - 4},{cy - 6} {x + 4},{cy + 6} {x + 6},{cy}" fill="none" stroke="#5E35B1" stroke-width="1.2"/>')
        elif i == 1:
            for yy in (-7, -2.5, 2.5, 7):
                b.append(f'<line x1="{x - 2.5}" y1="{cy + yy - 2.5}" x2="{x + 2.5}" y2="{cy + yy + 2.5}" stroke="#C62828" stroke-width="1.5"/>')
                b.append(f'<line x1="{x - 2.5}" y1="{cy + yy + 2.5}" x2="{x + 2.5}" y2="{cy + yy - 2.5}" stroke="#C62828" stroke-width="1.5"/>')
            for yy in (-7, 7):
                b.append(f'<line x1="{x - 17}" y1="{cy}" x2="{x - 3}" y2="{cy + yy}" stroke="#90A4AE" stroke-width="0.8" stroke-dasharray="2,2"/>')
                b.append(f'<line x1="{x + 17}" y1="{cy}" x2="{x + 3}" y2="{cy + yy}" stroke="#90A4AE" stroke-width="0.8" stroke-dasharray="2,2"/>')
        elif i == 2:
            for dx in (-7, 7):
                for dy in (-6, 6):
                    b.append(f'<line x1="{x + dx - 2}" y1="{cy + dy - 2}" x2="{x + dx + 2}" y2="{cy + dy + 2}" stroke="#C62828" stroke-width="1.5"/>')
                b.append(f'<line x1="{x + dx - 2}" y1="{cy - 2}" x2="{x + dx + 2}" y2="{cy + 2}" stroke="#C62828" stroke-width="1.5"/>')
            for dy in (-10, 10):
                b.append(f'<line x1="{x - 17}" y1="{cy}" x2="{x - 9}" y2="{cy + dy}" stroke="#90A4AE" stroke-width="0.8" stroke-dasharray="2,2"/>')
                b.append(f'<line x1="{x + 17}" y1="{cy}" x2="{x + 9}" y2="{cy + dy}" stroke="#90A4AE" stroke-width="0.8" stroke-dasharray="2,2"/>')
        elif i == 3:
            for dx in (-8, 8):
                b.append(f'<circle cx="{x + dx}" cy="{cy}" r="6" fill="#C5CAE9" stroke="#5E35B1" stroke-width="1"/>')
            b.append(f'<path d="M{x - 5},{cy - 18} Q {x},{cy - 13} {x + 5},{cy - 18}" fill="none" stroke="#1E88E5" stroke-width="1.5"/>')
            b.append(f'<path d="M{x - 5},{cy + 18} Q {x},{cy + 13} {x + 5},{cy + 18}" fill="none" stroke="#1E88E5" stroke-width="1.5"/>')
        ly = 138 if i % 2 == 0 else 158
        b.append(text(bn_, lx, ly, 9.5, anchor=anch))
        b.append(text(en, lx, ly + 11, 8, weight="", fill="#607D8B", anchor=anch))
    b.append(text("ধাপ: প্রোফেজ, মেটাফেজ, অ্যানাফেজ, টেলোফেজ, সাইটোকাইনেসিস", 8, 196, 9.5, weight="", fill="#546E7A"))
    b.append(text("মাইটোসিস = অর্ধসূত্রী বিভাজন, মিয়োসিস = সমসূত্রী বিভাজন (৪ কোষ)", 8, 210, 9.5, weight="", fill="#546E7A"))
    b.append(text("অর্ধসূত্রী: ক্রোমোজোম সংখ্যা একই (২n), সমসূত্রী: অর্ধেক (n)", 8, 224, 9.5, weight="", fill="#546E7A"))
    labels = [("দুই কন্যা কোষ", "Two daughter cells - identical", 236, 50, 212, 92)]
    b += [label(*l) for l in labels]
    facts = ["এক কোষ থেকে দুটি হুবহু কোষ", "ক্রোমোজোম সংখ্যা একই থাকে (২n)",
             "দেহের কোষ বাড়ে, ক্ষত সারে এভাবে", "মিয়োসিস (সমসূত্রী): ৪টি কোষ,",
             "ক্রোমোজোম অর্ধেক - জননকোষে হয়।", "ইন্টারফেজে DNA দ্বিগুণ হয়",
             "কোষচক্র = ইন্টারফেজ + মাইটোসিস"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 80 + i * 14 + (12 if i >= 3 else 0), 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def microorganisms() -> str:
    b = [text("অণুজীব: ব্যাকটেরিয়া ও ব্যাকটেরিওফাজ", 8, 22, 13)]
    b.append('<path d="M30,80 C 22,72 16,90 8,80" fill="none" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append('<rect x="30" y="60" width="100" height="40" rx="20" fill="#A5D6A7" stroke="#2E7D32" stroke-width="2"/>')
    b.append('<rect x="35" y="65" width="90" height="30" rx="15" fill="#E8F5E9" stroke="#66BB6A" stroke-width="1"/>')
    b.append('<path d="M62,76 C 66,66 86,68 84,80 C 82,92 64,90 66,80 C 68,74 78,76 76,82" fill="none" stroke="#6A1B9A" stroke-width="2"/>')
    for (x, y) in ((48, 72), (100, 72), (106, 86), (52, 88), (94, 90), (72, 70)):
        b.append(f'<circle cx="{x}" cy="{y}" r="1.8" fill="#2E7D32"/>')
    b.append(text("ব্যাকটেরিয়া", 80, 50, 10.5, anchor="middle"))
    b.append(text("ফ্লাজেলা", 20, 116, 8.5, fill="#2E7D32", anchor="middle"))
    b.append('<polygon points="70,132 86,142 86,160 70,170 54,160 54,142" fill="#CE93D8" stroke="#5E35B1" stroke-width="1.5"/>')
    b.append('<rect x="64" y="170" width="12" height="4" fill="#5E35B1"/>')
    b.append('<path d="M64,176 L76,180 L64,184 L76,188 L64,192 L76,196 L64,200 L76,204" fill="none" stroke="#5E35B1" stroke-width="1.5"/>')
    b.append('<line x1="56" y1="206" x2="84" y2="206" stroke="#5E35B1" stroke-width="3"/>')
    for (x1, y1, x2, y2) in ((58, 206, 46, 222), (82, 206, 94, 222), (66, 206, 60, 224), (74, 206, 80, 224)):
        b.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#5E35B1" stroke-width="1.5"/>')
    b.append(text("ব্যাকটেরিওফাজ", 70, 126, 10.5, anchor="middle"))
    b.append(text("আকারে গোলাকার, দণ্ডাকার, পেঁচানো", 104, 236, 9, weight="", fill="#546E7A"))
    labels = [
        ("ব্যাকটেরিয়া", "one-celled, no nucleus", 236, 50, 128, 70),
        ("কোষপ্রাচীর ও কোষঝিল্লি", "Cell wall and membrane", 236, 76, 120, 66),
        ("নিউক্লিয়োটিড (DNA)", "Nucleoid - a ring of DNA", 236, 102, 84, 80),
        ("ফ্লাজেলা ও রাইবোজোম", "Flagella for moving", 236, 128, 14, 80),
        ("ব্যাকটেরিওফাজ", "A virus that infects bacteria", 236, 160, 86, 150),
        ("লেজ ও লেজের আঁশ", "Tail and fibres - like a syringe", 236, 186, 76, 192),
    ]
    b += [label(*l) for l in labels]
    b.append(text("ভাইরাস কোষ ছাড়া বাঁচে না, নিজে বাড়ে না", 236, 214, 9.5, weight="", fill="#546E7A"))
    b.append(text("উপকার: দই, অ্যান্টিবায়োটিক। অপকার: কলেরা, টিবি", 236, 228, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


# ---------------------------------------------------------------- batch 4: maths, geography, biology
def trigonometry_ratios() -> str:
    b = [text("ত্রিকোণমিতিক অনুপাত", 8, 22, 13)]
    b.append(tri([(60, 180), (60, 70), (210, 180)], "#E3F2FD", "#1565C0", 2))
    b.append('<polyline points="60,170 70,170 70,180" fill="none" stroke="#37474F" stroke-width="1.2"/>')
    b.append('<path d="M188,180 A22,22 0 0 1 192.3,167" fill="none" stroke="#C62828" stroke-width="1.3"/>')
    b.append(text("θ", 184, 170, 11, fill="#C62828"))
    b.append(text("A", 214, 176, 11))
    b.append(text("B", 54, 64, 11))
    b.append(text("C", 54, 186, 11))
    b.append(label_end("লম্ব (a)", "Opposite", 50, 125, 60, 125))
    b.append(text("ভিত্তি (b)", 135, 198, 10.5, anchor="middle"))
    b.append(text("অতিভুজ (c)", 100, 94, 10.5))
    labels = [
        ("অতিভুজ", "Hypotenuse - the longest side", 236, 50, 150, 136),
        ("θ - যে কোণের অনুপাত নেই", "The angle we take ratios of", 236, 80, 196, 172),
    ]
    b += [label(*l) for l in labels]
    b.append(text("sin θ = লম্ব / অতিভুজ", 236, 112, 10.5))
    b.append(text("cos θ = ভিত্তি / অতিভুজ", 236, 130, 10.5))
    b.append(text("tan θ = লম্ব / ভিত্তি", 236, 148, 10.5))
    cols = (236, 276, 318, 360)
    for x, h in zip(cols, ("কোণ", "sin", "cos", "tan")):
        b.append(text(h, x, 174, 9.5))
    rows = [("০°", "০", "১", "০"), ("৩০°", "১/২", "√৩/২", "১/√৩"), ("৪৫°", "১/√২", "১/√২", "১"),
            ("৬০°", "√৩/২", "১/২", "√৩"), ("৯০°", "১", "০", "-")]
    for i, row in enumerate(rows):
        for x, cell in zip(cols, row):
            b.append(text(cell, x, 190 + i * 11, 9, weight="", fill="#37474F"))
    return wrap("\n".join(b))


def angle_types() -> str:
    b = [text("কোণের প্রকার", 8, 22, 13)]

    def rays(vx, vy, degs, r=30):
        out = []
        for d in degs:
            a = math.radians(d)
            out.append(f'<line x1="{vx}" y1="{vy}" x2="{vx + r * math.cos(a):.1f}" y2="{vy - r * math.sin(a):.1f}" stroke="#37474F" stroke-width="2" stroke-linecap="round"/>')
        return "".join(out)

    def arc(vx, vy, r, a0, a1, color="#C62828"):
        x0, y0 = vx + r * math.cos(math.radians(a0)), vy - r * math.sin(math.radians(a0))
        x1, y1 = vx + r * math.cos(math.radians(a1)), vy - r * math.sin(math.radians(a1))
        return f'<path d="M{x0:.1f},{y0:.1f} A{r},{r} 0 0 0 {x1:.1f},{y1:.1f}" fill="none" stroke="{color}" stroke-width="1.3"/>'

    b.append(rays(50, 85, (0, 55)) + arc(50, 85, 12, 0, 55))
    b.append(rays(115, 85, (0, 90)) + '<polyline points="115,75 125,75 125,85" fill="none" stroke="#C62828" stroke-width="1.3"/>')
    b.append(rays(175, 85, (0, 130)) + arc(175, 85, 12, 0, 130))
    b.append(rays(50, 170, (0, 180)) + '<circle cx="50" cy="170" r="2.5" fill="#37474F"/>')
    b.append(rays(115, 170, (0, 40, 90)) + arc(115, 170, 14, 0, 40) + arc(115, 170, 14, 40, 90, "#1565C0"))
    b.append(text("৪০°", 131, 166, 7.5, fill="#C62828", anchor="middle"))
    b.append(text("৫০°", 120, 152, 7.5, fill="#1565C0", anchor="middle"))
    b.append(rays(180, 170, (0, 120, 180)) + arc(180, 170, 14, 0, 120) + arc(180, 170, 14, 120, 180, "#1565C0"))
    b.append(text("১২০°", 191, 160, 7.5, fill="#C62828", anchor="middle"))
    b.append(text("৬০°", 165, 160, 7.5, fill="#1565C0", anchor="middle"))
    for (x, y, bn_, en) in ((50, 117, "সূক্ষ্মকোণ", "Acute, under 90°"), (115, 117, "সমকোণ", "Right, = 90°"),
                            (175, 117, "স্থূলকোণ", "Obtuse, over 90°"), (50, 202, "সরলকোণ", "Straight, 180°"),
                            (115, 202, "পূরক কোণ", "Complementary, 90°"), (178, 202, "সম্পূরক কোণ", "Supplementary, 180°")):
        b.append(text(bn_, x, y, 10.5, anchor="middle"))
        b.append(text(en, x, y + 11, 8, weight="", fill="#607D8B", anchor="middle"))
    facts = ["সূক্ষ্মকোণ ৯০°-এর কম, স্থূলকোণ বেশি", "সমকোণ = ৯০°, সরলকোণ = ১৮০°",
             "পূরক কোণ: দুই কোণের যোগফল ৯০°", "সম্পূরক কোণ: যোগফল ১৮০°",
             "রৈখিক জোড়া: এক রেখায় পাশাপাশি,", "যোগফল ১৮০°", "পূর্ণকোণ = ৩৬০°, শূন্যকোণ = ০°",
             "প্রতিবর্তী কোণ সমান, বিকল্প কোণ সমান"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 52 + i * 16, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def circle_theorems() -> str:
    b = [text("বৃত্তের উপপাদ্য", 8, 22, 13)]
    b.append('<circle cx="62" cy="108" r="40" fill="#E3F2FD" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<line x1="12" y1="148" x2="128" y2="148" stroke="#37474F" stroke-width="2"/>')
    b.append('<line x1="62" y1="108" x2="62" y2="148" stroke="#C62828" stroke-width="2"/>')
    b.append('<polyline points="62,140 70,140 70,148" fill="none" stroke="#C62828" stroke-width="1.2"/>')
    b.append('<circle cx="62" cy="108" r="2.5" fill="#263238"/>')
    b.append(text("O", 56, 102, 10))
    b.append(text("P", 67, 158, 10))
    b.append(text("স্পর্শক", 14, 166, 10))
    b.append(text("স্পর্শবিন্দু P", 14, 178, 8.5, weight="", fill="#607D8B"))
    b.append(text("ব্যাসার্ধ", 66, 128, 9, fill="#C62828"))
    Cx, Cy = 166.3, 70.4
    b.append('<circle cx="180" cy="108" r="40" fill="#E3F2FD" stroke="#1565C0" stroke-width="1.5"/>')
    b.append(f'<line x1="140" y1="108" x2="220" y2="108" stroke="#37474F" stroke-width="1.5"/>')
    b.append(f'<line x1="{Cx}" y1="{Cy}" x2="140" y2="108" stroke="#C62828" stroke-width="1.5"/>')
    b.append(f'<line x1="{Cx}" y1="{Cy}" x2="220" y2="108" stroke="#C62828" stroke-width="1.5"/>')
    ux, uy = (140 - Cx) / 45.8, (108 - Cy) / 45.8
    vx, vy = (220 - Cx) / 65.6, (108 - Cy) / 65.6
    p1 = (Cx + 7 * ux, Cy + 7 * uy)
    p2 = (Cx + 7 * vx, Cy + 7 * vy)
    p3 = (Cx + 7 * ux + 7 * vx, Cy + 7 * uy + 7 * vy)
    b.append(f'<polyline points="{p1[0]:.1f},{p1[1]:.1f} {p3[0]:.1f},{p3[1]:.1f} {p2[0]:.1f},{p2[1]:.1f}" fill="none" stroke="#C62828" stroke-width="1.2"/>')
    b.append('<circle cx="180" cy="108" r="2.5" fill="#263238"/>')
    b.append(text("O", 184, 102, 10))
    b.append(text("A", 132, 122, 10))
    b.append(text("B", 224, 122, 10))
    b.append(text("C", 160, 64, 10))
    b.append(text("৯০°", 176, 92, 8.5, fill="#C62828"))
    labels = [
        ("স্পর্শক", "Tangent - touches at one point", 236, 50, 126, 148),
        ("ব্যাসার্ধ লম্ব স্পর্শকের ওপর", "Radius is perpendicular at P", 236, 80, 62, 130),
    ]
    b += [label(*l) for l in labels]
    facts = ["ব্যাস দ্বারা উৎপন্ন পরিধিস্থ কোণ = সমকোণ", "কেন্দ্রের কোণ = ২ × পরিধিস্থ কোণ",
             "একই চাপের ওপর পরিধিস্থ কোণ সমান", "বহিঃবিন্দু থেকে দুই স্পর্শক সমান",
             "স্পর্শক ও জ্যার ছেদকোণ = কেন্দ্রের অর্ধকোণ"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 110 + i * 16, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def latitude_longitude() -> str:
    cx, cy, R = 105.0, 125.0, 78.0
    b = [text("অক্ষাংশ ও দ্রাঘিমাংশ", 8, 22, 13)]
    b.append(f'<circle cx="{cx}" cy="{cy}" r="{R}" fill="#E3F2FD" stroke="#1565C0" stroke-width="2"/>')
    for lam in (30, 60):
        rx = R * math.sin(math.radians(lam))
        b.append(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx:.1f}" ry="{R}" fill="none" stroke="#90A4AE" stroke-width="1"/>')
    b.append(f'<line x1="{cx}" y1="{cy - R}" x2="{cx}" y2="{cy + R}" stroke="#90A4AE" stroke-width="1"/>')
    for phi, col, dash in ((23.5, "#EF6C00", ""), (66.5, "#78909C", "4,3"), (-23.5, "#EF6C00", ""), (-66.5, "#78909C", "4,3")):
        yy = cy - R * math.sin(math.radians(phi))
        rx = R * math.cos(math.radians(phi))
        d = f' stroke-dasharray="{dash}"' if dash else ""
        b.append(f'<ellipse cx="{cx}" cy="{yy:.1f}" rx="{rx:.1f}" ry="7" fill="none" stroke="{col}" stroke-width="1.2"{d}/>')
    b.append(f'<ellipse cx="{cx}" cy="{cy}" rx="{R}" ry="7" fill="none" stroke="#C62828" stroke-width="2"/>')
    b.append(f'<line x1="{cx}" y1="{cy - R - 10}" x2="{cx}" y2="{cy + R + 10}" stroke="#546E7A" stroke-width="1.5" stroke-dasharray="5,3"/>')
    b.append(text("N", cx + 6, cy - R - 4, 11, fill="#C62828"))
    b.append(text("S", cx + 6, cy + R + 12, 11, fill="#1565C0"))
    b.append(text("কর্কট রেখা", 36, 90, 8, fill="#EF6C00"))
    b.append(text("মকর রেখা", 36, 166, 8, fill="#EF6C00"))
    b.append(text("ভূমধ্যরেখা", 36, 120, 8, fill="#C62828"))
    labels = [
        ("অক্ষাংশ", "Latitude - the horizontal circles", 236, 50, 176, 94),
        ("ভূমধ্যরেখা (০°)", "Equator - 0°, the widest circle", 236, 80, 183, 125),
        ("দ্রাঘিমাংশ", "Longitude - the vertical arcs", 236, 110, 172, 125),
        ("উত্তর মেরু", "North Pole - 90° N", 236, 140, 110, 50),
    ]
    b += [label(*l) for l in labels]
    facts = ["অক্ষাংশ ০° থেকে ৯০° (উত্তর/দক্ষিণ),", "দ্রাঘিমাংশ ০° থেকে ১৮০° (পূর্ব/পশ্চিম)",
             "অক্ষাংশ বলে দেয় গরম-ঠান্ডা, দ্রাঘিমাংশ সময়", "প্রতি ১৫° দ্রাঘিমাংশ = ১ ঘণ্টা",
             "বাংলাদেশ: ২০°-২৭° উত্তর, ৮৮°-৯৩° পূর্ব", "কর্কট ২৩.৫° উ, মকর ২৩.৫° দক্ষিণ"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 166 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def monsoon_winds() -> str:
    b = [arrow_defs("arrS", "#1565C0"), arrow_defs("arrW", "#8D6E63"), text("মৌসুমি বায়ু: গ্রীষ্মে বৃষ্টি, শীতে শুষ্ক", 8, 22, 13)]

    def scene(y0, caption, sun_r, cloud, wet):
        out = [text(caption, 8, y0 - 4, 10.5, fill="#C62828")]
        out.append(f'<rect x="10" y="{y0 + 50}" width="100" height="45" fill="#90CAF9"/>')
        for k in range(3):
            out.append(f'<path d="M{20 + k * 30},{y0 + 72} q 7,-5 14,0 q 7,5 14,0" fill="none" stroke="#42A5F5" stroke-width="1.2"/>')
        out.append(f'<path d="M110,{y0 + 95} L110,{y0 + 60} Q 140,{y0 + 40} 170,{y0 + 55} Q 200,{y0 + 30} 225,{y0 + 50} L225,{y0 + 95} Z" fill="#A5D6A7" stroke="#2E7D32" stroke-width="1.5"/>')
        out.append(f'<line x1="6" y1="{y0 + 95}" x2="226" y2="{y0 + 95}" stroke="#3E2723" stroke-width="2"/>')
        out.append(f'<circle cx="22" cy="{y0 + 14}" r="{sun_r}" fill="#FFB300" stroke="#F57F17" stroke-width="1.2"/>')
        if cloud:
            out.append(f'<g fill="#B0BEC5"><ellipse cx="160" cy="{y0 + 24}" rx="14" ry="9"/><ellipse cx="176" cy="{y0 + 20}" rx="16" ry="11"/><ellipse cx="190" cy="{y0 + 25}" rx="12" ry="8"/></g>')
            for x in (164, 172, 180, 188):
                out.append(f'<line x1="{x}" y1="{y0 + 36}" x2="{x - 3}" y2="{y0 + 46}" stroke="#42A5F5" stroke-width="1.5"/>')
        if wet:
            out.append(f'<path d="M44,{y0 + 36} Q 84,{y0 + 12} 128,{y0 + 26}" fill="none" stroke="#1565C0" stroke-width="1.6" marker-end="url(#arrS)"/>')
            out.append(f'<path d="M36,{y0 + 50} Q 76,{y0 + 28} 122,{y0 + 40}" fill="none" stroke="#1565C0" stroke-width="1.6" marker-end="url(#arrS)"/>')
            out.append(text("কম চাপ", 168, y0 + 62, 9.5, fill="#C62828", anchor="middle"))
            out.append(text("বেশি চাপ", 60, y0 + 76, 9.5, fill="#FFFFFF", anchor="middle"))
        else:
            out.append(f'<path d="M150,{y0 + 36} Q 110,{y0 + 12} 66,{y0 + 26}" fill="none" stroke="#8D6E63" stroke-width="1.6" marker-end="url(#arrW)"/>')
            out.append(f'<path d="M140,{y0 + 50} Q 100,{y0 + 28} 54,{y0 + 40}" fill="none" stroke="#8D6E63" stroke-width="1.6" marker-end="url(#arrW)"/>')
            out.append(text("বেশি চাপ", 168, y0 + 62, 9.5, fill="#C62828", anchor="middle"))
            out.append(text("কম চাপ", 60, y0 + 76, 9.5, fill="#FFFFFF", anchor="middle"))
        return out

    b += scene(40, "গ্রীষ্মকাল", 11, True, True)
    b += scene(138, "শীতকাল", 8, False, False)
    labels = [
        ("দক্ষিণ-পশ্চিম মৌসুমি বায়ু", "SW monsoon, June to September - wet", 236, 60, 126, 66),
        ("উত্তর-পূর্ব মৌসুমি বায়ু", "NE monsoon, October to March - dry", 236, 150, 100, 174),
    ]
    b += [label(*l) for l in labels]
    facts = ["গ্রীষ্মে স্থল দ্রুত গরম, চাপ কমে; সমুদ্র", "থেকে আর্দ্র বাতাস আসে - বৃষ্টি হয়।",
             "শীতে স্থল দ্রুত ঠান্ডা, চাপ বাড়ে; শুষ্ক", "বাতাস স্থল থেকে সমুদ্রে যায়।",
             "কারণ: স্থল ও সমুদ্রের অসম উত্তপ্তি", "বাংলাদেশের কৃষি এই বৃষ্টির ওপর চলে"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 84 + i * 14 + (38 if i >= 2 else 0), 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def tides() -> str:
    b = [arrow_defs("arrP", "#C62828"), text("জোয়ার ও ভাটা", 8, 22, 13)]
    ex, ey = 120.0, 122.0
    b.append(f'<ellipse cx="{ex}" cy="{ey}" rx="64" ry="40" fill="#90CAF9" opacity="0.55" stroke="#42A5F5" stroke-width="1"/>')
    b.append(f'<circle cx="{ex}" cy="{ey}" r="40" fill="#A5D6A7" stroke="#2E7D32" stroke-width="1.5"/>')
    b.append('<path d="M100,104 C 108,96 122,98 124,108 C 126,118 110,122 102,116 Z" fill="#66BB6A"/>')
    b.append('<path d="M128,130 C 138,128 146,138 140,146 C 134,152 124,146 124,138 Z" fill="#66BB6A"/>')
    b.append('<circle cx="212" cy="122" r="9" fill="#BDBDBD" stroke="#757575" stroke-width="1.2"/>')
    b.append('<circle cx="22" cy="122" r="10" fill="#FFB300" stroke="#F57F17" stroke-width="1.2"/>')
    for k in range(8):
        a = k * math.pi / 4
        b.append(f'<line x1="{22 + 13 * math.cos(a):.1f}" y1="{122 - 13 * math.sin(a):.1f}" x2="{22 + 18 * math.cos(a):.1f}" y2="{122 - 18 * math.sin(a):.1f}" stroke="#F9A825" stroke-width="1.3"/>')
    b.append('<line x1="186" y1="122" x2="198" y2="122" stroke="#C62828" stroke-width="2" marker-end="url(#arrP)"/>')
    b.append(text("জোয়ার", 176, 86, 10, fill="#1565C0", anchor="middle"))
    b.append(text("জোয়ার", 64, 86, 10, fill="#1565C0", anchor="middle"))
    b.append(text("ভাটা", 120, 70, 9.5, fill="#5E35B1", anchor="middle"))
    b.append(text("ভাটা", 120, 184, 9.5, fill="#5E35B1", anchor="middle"))
    b.append(text("চাঁদ", 212, 146, 10, anchor="middle"))
    b.append(text("সূর্য", 22, 150, 10, anchor="middle"))
    b.append(text("পৃথিবী", 120, 112, 10, fill="#1B5E20", anchor="middle"))
    labels = [
        ("চাঁদ", "Moon - the main cause of tides", 236, 50, 218, 118),
        ("জোয়ার", "High tide - nearest and farthest", 236, 80, 180, 112),
        ("ভাটা", "Low tide - at the two sides", 236, 110, 148, 86),
        ("সূর্য", "Sun - smaller pull; spring and neap", 236, 140, 30, 116),
    ]
    b += [label(*l) for l in labels]
    facts = ["কারণ: চাঁদের মাধ্যাকর্ষণ জলকে টেনে ফোলায়", "পৃথিবী ঘোরে - দিনে ২ বার জোয়ার ২ বার ভাটা",
             "পর্যায়কাল: ২৪ ঘণ্টা ৫২ মিনিট", "বড় জোয়ার: অমাবস্যা ও পূর্ণিমায় (এক রেখায়)",
             "ছোট জোয়ার: অষ্টমীতে (সমকোণে)"]
    for i, f in enumerate(facts):
        b.append(text(f, 236, 170 + i * 14, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


def solid_shapes() -> str:
    red, blue = "#C62828", "#1565C0"
    b = [text("ঘন, বেলন, শঙ্কু ও গোলক", 8, 22, 13)]
    b.append('<polygon points="20,90 32,78 72,78 60,90" fill="#E3F2FD" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<polygon points="60,90 72,78 72,118 60,130" fill="#90CAF9" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<rect x="20" y="90" width="40" height="40" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append(text("a", 40, 144, 10, fill=red, anchor="middle") + text("a", 66, 108, 10, fill=red))
    b.append(text("ঘন", 46, 164, 10.5, anchor="middle") + text("Cube", 46, 175, 8.5, weight="", fill="#607D8B", anchor="middle"))
    b.append('<rect x="92" y="90" width="32" height="40" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<ellipse cx="108" cy="130" rx="16" ry="5" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<ellipse cx="108" cy="90" rx="16" ry="5" fill="#E3F2FD" stroke="#1565C0" stroke-width="1.5"/>')
    b.append(f'<line x1="108" y1="90" x2="124" y2="90" stroke="{red}" stroke-width="1.2"/>' + text("r", 116, 86, 9, fill=red))
    b.append(f'<line x1="86" y1="92" x2="86" y2="128" stroke="{red}" stroke-width="1"/>' + _head(86, 90, 0, -1, red) + _head(86, 130, 0, 1, red)
             + text("h", 81, 113, 9, fill=red, anchor="end"))
    b.append(text("বেলন", 108, 164, 10.5, anchor="middle") + text("Cylinder", 108, 175, 8.5, weight="", fill="#607D8B", anchor="middle"))
    b.append('<path d="M168,84 L 150,130 A 18,5 0 0 0 186,130 Z" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<ellipse cx="168" cy="130" rx="18" ry="5" fill="#E3F2FD" stroke="#1565C0" stroke-width="1.5"/>')
    b.append(f'<line x1="168" y1="84" x2="168" y2="130" stroke="{red}" stroke-width="1" stroke-dasharray="3,2"/>' + text("h", 164, 110, 9, fill=red, anchor="end"))
    b.append(text("l", 180, 106, 9, fill="#2E7D32"))
    b.append(f'<line x1="168" y1="130" x2="186" y2="130" stroke="{red}" stroke-width="1.2"/>' + text("r", 177, 140, 9, fill=red))
    b.append(text("শঙ্কু", 168, 164, 10.5, anchor="middle") + text("Cone", 168, 175, 8.5, weight="", fill="#607D8B", anchor="middle"))
    b.append('<circle cx="210" cy="108" r="16" fill="#BBDEFB" stroke="#1565C0" stroke-width="1.5"/>')
    b.append('<ellipse cx="210" cy="108" rx="16" ry="4.5" fill="none" stroke="#1565C0" stroke-width="1"/>')
    b.append(f'<line x1="210" y1="108" x2="226" y2="108" stroke="{red}" stroke-width="1.2"/>' + text("r", 218, 103, 9, fill=red))
    b.append(text("গোলক", 210, 164, 10.5, anchor="middle") + text("Sphere", 210, 175, 8.5, weight="", fill="#607D8B", anchor="middle"))
    heads = ["ঘন / Cube", "বেলন / Cylinder", "শঙ্কু / Cone", "গোলক / Sphere"]
    ys = [52, 92, 146, 200]
    for h, y in zip(heads, ys):
        b.append(text(h, 236, y, 11))
    b.append(text("আয়তন = a³, পৃষ্ঠতল = 6a²", 236, 66, 9.5, weight="", fill="#37474F"))
    b.append(text("আয়তন = πr²h", 236, 106, 9.5, weight="", fill="#37474F"))
    b.append(text("বক্রতল = 2πrh, মোট = 2πr(r+h)", 236, 120, 9.5, weight="", fill="#37474F"))
    b.append(text("আয়তন = (1/3)πr²h", 236, 160, 9.5, weight="", fill="#37474F"))
    b.append(text("l² = r² + h², বক্রতল = πrl", 236, 174, 9.5, weight="", fill="#37474F"))
    b.append(text("আয়তন = (4/3)πr³, পৃষ্ঠতল = 4πr²", 236, 214, 9.5, weight="", fill="#37474F"))
    b.append(text("১ ঘনমিটার = ১০০০ লিটার", 236, 232, 9.5, weight="", fill="#546E7A"))
    return wrap("\n".join(b))


BUILDERS = {
    "plant_cell": plant_cell,
    "animal_cell": animal_cell,
    "photosynthesis_leaf": photosynthesis_leaf,
    "human_heart": human_heart,
    "flower_parts": flower_parts,
    "water_cycle": water_cycle,
    "solar_system": solar_system,
    "plant_parts": plant_parts,
    "human_eye": human_eye,
    "digestive_system": digestive_system,
    "respiratory_system": respiratory_system,
    "neuron": neuron,
    "electric_circuit": electric_circuit,
    "light_reflection": light_reflection,
    "earth_layers": earth_layers,
    "dna": dna,
    "lever": lever,
    "fixed_pulley": fixed_pulley,
    "convex_lens": convex_lens,
    "bar_magnet": bar_magnet,
    "triangle_types": triangle_types,
    "circle_parts": circle_parts,
    "pythagoras_theorem": pythagoras_theorem,
    "cartesian_plane": cartesian_plane,
    "rock_cycle": rock_cycle,
    "atmosphere_layers": atmosphere_layers,
    "volcano": volcano,
    "river_course": river_course,
    "eclipse": eclipse,
    "moon_phases": moon_phases,
    "earth_seasons": earth_seasons,
    "atom_structure": atom_structure,
    "states_of_matter": states_of_matter,
    "chemical_bond": chemical_bond,
    "ph_scale": ph_scale,
    "blast_furnace": blast_furnace,
    "fractional_distillation": fractional_distillation,
    "concave_mirror": concave_mirror,
    "electromagnet": electromagnet,
    "human_skeleton": human_skeleton,
    "kidney_nephron": kidney_nephron,
    "human_brain": human_brain,
    "human_ear": human_ear,
    "cell_division": cell_division,
    "microorganisms": microorganisms,
    "trigonometry_ratios": trigonometry_ratios,
    "angle_types": angle_types,
    "circle_theorems": circle_theorems,
    "latitude_longitude": latitude_longitude,
    "monsoon_winds": monsoon_winds,
    "tides": tides,
    "solid_shapes": solid_shapes,
}


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    for name, fn in BUILDERS.items():
        path = os.path.join(OUT, f"{name}.svg")
        with open(path, "w", encoding="utf-8") as f:
            f.write(fn())
        print("wrote", path)


if __name__ == "__main__":
    main()
