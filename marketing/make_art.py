"""Build the store art (game icon, thumbnails, pass icons) from real Studio captures.

Captures come from a Studio play-test of a LOCAL copy of the build (PlaceId 0) through Studio MCP screen_capture
(~1920x1080 JPEG, HUD hidden, posed with ServerStorage.TestHooks). Overlay text only repeats in-game wording, in
the game's own fonts: Creepster (Ui.Title) and Montserrat (Roblox's GothamBold), both OFL, read from the Studio install.

    python make_art.py            # builds every item in ART into marketing/out/
    python make_art.py thumb-1    # builds only the named items
"""
from __future__ import annotations

import sys
import winreg
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
SHOTS = HERE / "shots"
OUT = HERE / "out"

# Ui.Colors in src/client/Ui.luau
PUMPKIN = (255, 140, 26)
TEXT = (240, 232, 216)
FUSE = (255, 214, 90)
GOOD = (90, 230, 120)
INK = (10, 8, 12)

ICON_MARGIN = 0.12  # Roblox rounds icon corners; keep text and the subject inside this margin
ICON_RADIUS = 240 / 512  # pass icons render in a circle: labels stay within this fraction of the side from the centre


def studio_fonts() -> Path:
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\ROBLOX Corporation\Environments\roblox-studio") as k:
        exe = Path(winreg.QueryValueEx(k, "clientExe")[0])
    fonts = exe.parent / "content" / "fonts"
    if not (fonts / "Creepster-Regular.ttf").exists():
        raise SystemExit(f"Creepster not found under {fonts}")
    return fonts


FONTS = studio_fonts()
FONT_FILES = {"title": FONTS / "Creepster-Regular.ttf", "body": FONTS / "Montserrat-Black.ttf",
              "bold": FONTS / "Montserrat-Bold.ttf"}


@dataclass
class Text:
    text: str
    size: int
    fill: tuple = TEXT
    font: str = "title"
    stroke: int = 0  # 0 = size // 14


@dataclass
class Block:
    lines: list[Text]
    xy: tuple[int, int]  # anchor in OUTPUT pixels
    align: str = "left"  # left | right | center (x is that edge / the centre)
    gap: float = 0.04


@dataclass
class Art:
    name: str
    src: str  # file in shots/
    size: tuple[int, int]
    box: tuple[int, int, int, int] | None = None  # crop in SOURCE pixels (aspect must match size); None = centre fit
    exposure: float = 1.0
    contrast: float = 1.06
    saturation: float = 1.15
    vignette: float = 0.35
    blocks: list[Block] = field(default_factory=list)
    icon: bool = False  # square icon: enforce the corner-rounding margin on text


def fit(im: Image.Image, size: tuple[int, int], box: tuple[int, int, int, int] | None) -> Image.Image:
    tw, th = size
    if box is None:
        w, h = im.size
        if w / h > tw / th:
            cw = round(h * tw / th)
            box = ((w - cw) // 2, 0, (w - cw) // 2 + cw, h)
        else:
            ch = round(w * th / tw)
            box = (0, (h - ch) // 2, w, (h - ch) // 2 + ch)
    bw, bh = box[2] - box[0], box[3] - box[1]
    if abs(bw / bh - tw / th) > 0.01:
        raise ValueError(f"crop {box} aspect {bw / bh:.3f} does not match {tw}x{th}")
    return im.crop(box).resize(size, Image.LANCZOS)


def grade(im: Image.Image, a: Art) -> Image.Image:
    im = ImageEnhance.Brightness(im).enhance(a.exposure)
    im = ImageEnhance.Contrast(im).enhance(a.contrast)
    im = ImageEnhance.Color(im).enhance(a.saturation)
    return ImageEnhance.Sharpness(im).enhance(1.1)


def vignette(im: Image.Image, strength: float) -> Image.Image:
    if strength <= 0:
        return im
    w, h = im.size
    mask = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(mask)
    d.ellipse((-w * 0.25, -h * 0.25, w * 1.25, h * 1.25), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(min(w, h) * 0.18))
    dark = Image.new("RGB", (w, h), INK)
    shade = Image.composite(im, Image.blend(im, dark, strength), mask)
    return shade


def draw_block(base: Image.Image, b: Block, icon: bool) -> list[tuple[int, int, int, int]]:
    d = ImageDraw.Draw(base)
    shadow = Image.new("RGBA", base.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    x0, y = b.xy
    placed, boxes = [], []
    for t in b.lines:
        f = ImageFont.truetype(str(FONT_FILES[t.font]), t.size)
        stroke = t.stroke or max(2, t.size // 14)
        l, top, r, bot = d.textbbox((0, 0), t.text, font=f, stroke_width=stroke)
        w = r - l
        x = x0 - w if b.align == "right" else (x0 - w // 2 if b.align == "center" else x0)
        placed.append((x - l, y - top, t, f, stroke))
        boxes.append((x, y, x + w, y + (bot - top)))
        y += (bot - top) + int(t.size * b.gap)
    for x, yy, t, f, stroke in placed:
        off = max(3, t.size // 22)
        sd.text((x + off, yy + off), t.text, font=f, fill=(0, 0, 0, 170), stroke_width=stroke, stroke_fill=(0, 0, 0, 170))
    base.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(max(3, base.size[0] // 300))))
    for x, yy, t, f, stroke in placed:
        d.text((x, yy), t.text, font=f, fill=t.fill, stroke_width=stroke, stroke_fill=INK)
    if icon:
        w, h = base.size
        m = round(min(w, h) * ICON_MARGIN)
        # pass icons show in a circle: every label corner stays within ICON_RADIUS of the centre (policy review)
        r = min(w, h) * ICON_RADIUS
        for bx in boxes:
            if bx[0] < m or bx[1] < m or bx[2] > w - m or bx[3] > h - m:
                raise ValueError(f"icon text {bx} leaves the {m}px corner-rounding margin")
            for cx, cy in ((bx[0], bx[1]), (bx[2], bx[1]), (bx[0], bx[3]), (bx[2], bx[3])):
                if ((cx - w / 2) ** 2 + (cy - h / 2) ** 2) ** 0.5 > r:
                    raise ValueError(f"icon text {bx} leaves the {r:.0f}px circle")
    return boxes


def build(a: Art) -> Path:
    im = Image.open(SHOTS / a.src).convert("RGB")
    im = fit(im, a.size, a.box)
    im = vignette(grade(im, a), a.vignette).convert("RGBA")
    for b in a.blocks:
        draw_block(im, b, a.icon)
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{a.name}.png"
    im.convert("RGB").save(path, optimize=True)
    return path


# The approved shot list (docs/STORE-PAGE.md, "Icon and thumbnails"). Overlay text repeats in-game wording only:
# the lobby sign ("one of you is Big Mike"), the HUD banner (SAVE MAPLE LANE), the police toast, the radio prompt
# ("Call Dr. Ashby"), the shop tab (BIG MIKE MASKS) and the pass names. The BIG MIKE wordmark is cream, never orange
# beside a jack-o'-lantern (IP review, 2026-10-21).
VIP_GOLD = (255, 210, 90)
SPECTRAL = (190, 150, 255)
ART: list[Art] = [
    Art("icon", "icon-field.jpg", (512, 512), box=(700, 119, 1660, 1079), exposure=1.08, vignette=0.3, icon=True),
    Art(
        "thumb-1-big-mike",
        "thumb-chase.jpg",
        (1920, 1080),
        exposure=1.08,
        blocks=[Block([Text("ONE OF YOU IS", 72, font="body"), Text("BIG MIKE", 190)], (80, 56))],
    ),
    Art(
        "thumb-2-save-maple-lane",
        "thumb-rescue.jpg",
        (1920, 1080),
        exposure=1.1,
        blocks=[Block([Text("SAVE MAPLE LANE", 150, fill=PUMPKIN)], (80, 50))],
    ),
    Art(
        "thumb-3-police",
        "thumb-police.jpg",
        (1920, 1080),
        exposure=1.08,
        blocks=[Block([Text("THE POLICE ARE HERE!", 140)], (960, 40), align="center")],
    ),
    Art(
        "thumb-4-dr-ashby",
        "thumb-ashby.jpg",
        (1920, 1080),
        exposure=1.05,
        blocks=[Block([Text("CALL DR. ASHBY", 120, fill=FUSE)], (1860, 50), align="right")],
    ),
    Art(
        "thumb-5-masks",
        "thumb-masks.jpg",
        (1920, 1080),
        exposure=1.05,
        vignette=0.25,
        blocks=[
            Block([Text("BIG MIKE MASKS", 130)], (960, 24), align="center"),
            Block([Text("VIP", 76, fill=VIP_GOLD, font="body")], (512, 955), align="center"),
            Block([Text("MONSTER PACK", 70, fill=SPECTRAL, font="body")], (1420, 960), align="center"),
        ],
    ),
    Art(
        "pass-vip",
        "pass-vip.jpg",
        (512, 512),
        box=(530, 220, 1330, 1020),  # the mask over his shoulders, clear of the sickle (no pumpkin-and-blade motif)
        exposure=1.05,
        vignette=0.3,
        icon=True,
        blocks=[Block([Text("VIP", 84, fill=VIP_GOLD, font="body")], (256, 372), align="center")],
    ),
    Art(
        "pass-2x-candy",
        "pass-2x.jpg",
        (512, 512),
        box=(420, 0, 1499, 1079),
        exposure=0.95,
        vignette=0.3,
        icon=True,
        blocks=[Block([Text("2x", 130, fill=FUSE, font="body"), Text("CANDY", 64, font="body")], (256, 66), align="center", gap=0.0)],
    ),
    Art(
        "pass-monster-pack",
        "pass-monster.jpg",
        (512, 512),
        box=(460, 79, 1460, 1079),
        exposure=1.05,
        vignette=0.3,
        icon=True,
        blocks=[Block([Text("MONSTER PACK", 40, fill=SPECTRAL, font="body")], (256, 100), align="center")],
    ),
]


def main(argv: list[str]) -> int:
    want = set(argv)
    for a in ART:
        if want and a.name not in want:
            continue
        p = build(a)
        print(p.name, Image.open(p).size, p.stat().st_size)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
