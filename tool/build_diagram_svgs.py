#!/usr/bin/env python3
"""Builds the ready-made textbook-style drawings (Bangla + English labels).

Every picture: figure on the left, labels in a column on the right with a
leader line to the part. Output: assets/diagrams/<id>.svg
"""
from __future__ import annotations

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
