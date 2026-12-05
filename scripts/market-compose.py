#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow", "pyobjc-framework-Cocoa"]
# ///
"""Compose Psybeam's App Store screenshots from the raw simulator captures.

A search result shows the first panels at thumbnail size, so each one burns its claim into the picture: a heavy white
headline and a bright subline on Psybeam's night canvas, over the real screen in its device's real frame (`frames`),
with the traveler's blue and the local's green glowing behind it.

Captions:  marketing/captions/<locale>.json ("order" lists the screens, each with "title" and "subtitle")
Captures:  marketing/appstore/raw/<locale>/<screen>.png (iPhone, 1320x2868) and raw/ipad/<locale>/<screen>.png
           (iPad, 2064x2752), from scripts/capture-screenshots.sh
Panels:    store/shots/{iphone,ipad}/<locale>/NN-<screen>.png, which `midgar shots psybeam --apply` uploads

  uv run scripts/market-compose.py                    # both devices, every locale
  uv run scripts/market-compose.py ipad --locale ja
  uv run scripts/market-compose.py --cpp [page ...]     # custom product pages, from raw/cpp/<page>
"""
import io
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile

import AppKit
import Foundation
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "marketing/appstore/raw")
CAPTIONS = os.path.join(ROOT, "marketing/captions")
OUT = os.path.join(ROOT, "store/shots")
CPP = os.path.join(ROOT, "marketing/appstore/cpp")
CPP_CAPTIONS = os.path.join(CPP, "_captions")

BLUE = (64, 150, 255)
GREEN = (56, 214, 150)
CANVAS_TOP = (6, 9, 30)
CANVAS_BOTTOM = (5, 26, 36)
HEADLINE_INK = (255, 255, 255)
SUBLINE_INK = (214, 240, 246)


def locales():
    return sorted(f[:-5] for f in os.listdir(CAPTIONS) if f.endswith(".json"))


def captions(locale, folder=CAPTIONS):
    with open(os.path.join(folder, locale + ".json")) as f:
        book = json.load(f)
    return [(screen, book[screen]["title"], book[screen]["subtitle"]) for screen in book["order"]]


def render_text(text, size, weight, rgb, max_width, line_height):
    """One centred block of text drawn through AppKit, returned as an RGBA image the width of
    the column and exactly as tall as the text."""
    font = AppKit.NSFont.systemFontOfSize_weight_(size, weight)
    paragraph = AppKit.NSMutableParagraphStyle.alloc().init()
    paragraph.setAlignment_(AppKit.NSTextAlignmentCenter)
    paragraph.setLineHeightMultiple_(line_height)
    color = AppKit.NSColor.colorWithSRGBRed_green_blue_alpha_(rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, 1)
    attributes = {
        AppKit.NSFontAttributeName: font,
        AppKit.NSForegroundColorAttributeName: color,
        AppKit.NSParagraphStyleAttributeName: paragraph,
    }
    string = Foundation.NSAttributedString.alloc().initWithString_attributes_(text, attributes)
    bounds = string.boundingRectWithSize_options_context_(
        (max_width, 100000), AppKit.NSStringDrawingUsesLineFragmentOrigin, None)
    height = int(math.ceil(bounds.size.height)) + 6
    rep = AppKit.NSBitmapImageRep.alloc().initWithBitmapDataPlanes_pixelsWide_pixelsHigh_bitsPerSample_samplesPerPixel_hasAlpha_isPlanar_colorSpaceName_bytesPerRow_bitsPerPixel_(
        None, max_width, height, 8, 4, True, False, AppKit.NSCalibratedRGBColorSpace, 0, 0)
    context = AppKit.NSGraphicsContext.graphicsContextWithBitmapImageRep_(rep)
    AppKit.NSGraphicsContext.saveGraphicsState()
    AppKit.NSGraphicsContext.setCurrentContext_(context)
    string.drawWithRect_options_context_(((0, 0), (max_width, height)), AppKit.NSStringDrawingUsesLineFragmentOrigin, None)
    context.flushGraphics()
    AppKit.NSGraphicsContext.restoreGraphicsState()
    png = rep.representationUsingType_properties_(AppKit.NSBitmapImageFileTypePNG, None)
    return Image.open(io.BytesIO(bytes(png))).convert("RGBA")


def fitted(text, size, weight, ink, column, line_height, lines):
    """Steps the type down until the text holds within `lines` lines, so a long translation
    still sits above the screen instead of running into it."""
    while True:
        image = render_text(text, size, weight, ink, column, line_height)
        if image.height <= lines * size * line_height * 1.3 + 6 or size <= 36:
            return image
        size = round(size * 0.94)


def canvas_for(width, height):
    base = Image.new("RGB", (1, height))
    for y in range(height):
        t = y / max(1, height - 1)
        base.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(CANVAS_TOP, CANVAS_BOTTOM)))
    return base.resize((width, height)).convert("RGBA")


def glow(canvas, center, radius, alpha, rgb):
    layer = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(layer).ellipse(
        [center[0] - radius, center[1] - radius, center[0] + radius, center[1] + radius], fill=alpha)
    layer = layer.filter(ImageFilter.GaussianBlur(radius / 2))
    canvas.paste(Image.new("RGB", canvas.size, rgb), (0, 0), layer)


def framed(master, width):
    """The master inside its device's real frame, drawn by the `frames` CLI from Apple's bezel art, trimmed to the
    device and scaled to `width` across, so a panel never fakes a device with a rounded rectangle."""
    out_dir = tempfile.mkdtemp(prefix="psybeam-frames-")
    try:
        result = subprocess.run(["frames", "--json", "-o", out_dir, master], capture_output=True, text=True)
        if result.returncode != 0:
            sys.exit(f"frames failed for {master}: {result.stderr.strip() or result.stdout.strip()}")
        device = Image.open(json.loads(result.stdout)["output"]).convert("RGBA")
        device = device.crop(device.split()[3].getbbox())
        return device.resize((width, round(device.height * width / device.width)), Image.LANCZOS)
    finally:
        shutil.rmtree(out_dir, ignore_errors=True)


def halo(canvas, box, radius, blur, alpha):
    """The traveler's blue and the local's green blooming under the screen, the two sides of a conversation."""
    for rgb, dx in ((BLUE, -50), (GREEN, 50)):
        layer = Image.new("L", canvas.size, 0)
        x0, y0, x1, y1 = box
        ImageDraw.Draw(layer).rounded_rectangle([x0 + dx, y0, x1 + dx, y1], radius=radius, fill=alpha)
        layer = layer.filter(ImageFilter.GaussianBlur(blur))
        canvas.paste(Image.new("RGB", canvas.size, rgb), (0, 0), layer)


def compose(capture, headline, subline, spec):
    W, H = spec["size"]
    canvas = canvas_for(W, H)
    glow(canvas, (int(W * 0.1), -int(H * 0.04)), int(W * 0.55), 46, BLUE)
    glow(canvas, (int(W * 0.95), int(H * 0.2)), int(W * 0.42), 30, GREEN)

    column = W - 2 * spec["margin"]
    head = fitted(headline, spec["head"], AppKit.NSFontWeightHeavy, HEADLINE_INK, column, 1.02, 2)
    sub = fitted(subline, spec["sub"], AppKit.NSFontWeightSemibold, SUBLINE_INK, column, 1.12, 2)
    y = spec["top"]
    canvas.paste(head, (spec["margin"], y), head)
    y += head.height + spec["gap"]
    canvas.paste(sub, (spec["margin"], y), sub)
    y = max(spec["shot_top"], y + sub.height + spec["after_text"])

    shot = framed(capture, spec["shot_width"])
    x = (W - shot.width) // 2
    halo(canvas, [x + 40, y + 60, x + shot.width - 40, min(H, y + shot.height)], spec["radius"], 90, 60)
    canvas.paste(shot, (x, y), shot)
    return canvas.convert("RGB").crop((0, 0, W, H))


SPECS = {
    "iphone": {"size": (1320, 2868), "margin": 80, "top": 140, "head": 104, "sub": 52, "gap": 28,
               "after_text": 70, "shot_top": 600, "shot_width": 1110, "radius": 70},
    "ipad": {"size": (2064, 2752), "margin": 160, "top": 190, "head": 140, "sub": 68, "gap": 36,
             "after_text": 90, "shot_top": 760, "shot_width": 1460, "radius": 70},
}


def emit(locale, device):
    source = os.path.join(RAW, "ipad", locale) if device == "ipad" else os.path.join(RAW, locale)
    if not os.path.isdir(source):
        print(f"  {device}/{locale}: no captures, skipped")
        return
    folder = os.path.join(OUT, device, locale)
    os.makedirs(folder, exist_ok=True)
    names = []
    for index, (screen, headline, subline) in enumerate(captions(locale), start=1):
        path = os.path.join(source, screen + ".png")
        if not os.path.exists(path):
            sys.exit(f"missing capture {path}")
        name = f"{index:02d}-{screen}.png"
        compose(path, headline, subline, SPECS[device]).save(os.path.join(folder, name), optimize=True)
        names.append(name)
        print(f"  {device}/{locale}/{name}")
    for stale in sorted(set(os.listdir(folder)) - set(names)):
        if stale.endswith(".png"):
            os.remove(os.path.join(folder, stale))
            print(f"  {device}/{locale}/{stale} removed (not in the captions)")


def emit_page(page):
    """One custom product page's iPhone set, from its own captions and captures, into its folder under cpp/."""
    source = os.path.join(RAW, "cpp", page)
    folder = os.path.join(CPP, page)
    os.makedirs(folder, exist_ok=True)
    for index, (screen, headline, subline) in enumerate(captions(page, CPP_CAPTIONS), start=1):
        path = os.path.join(source, screen + ".png")
        if not os.path.exists(path):
            sys.exit(f"missing capture {path}")
        name = f"{index:02d}-{screen}.png"
        compose(path, headline, subline, SPECS["iphone"]).save(os.path.join(folder, name), optimize=True)
        print(f"  cpp/{page}/{name}")


def main():
    args = sys.argv[1:]
    if args[:1] == ["--cpp"]:
        for page in args[1:] or sorted(f[:-5] for f in os.listdir(CPP_CAPTIONS) if f.endswith(".json")):
            emit_page(page)
        return
    wanted = None
    if "--locale" in args:
        i = args.index("--locale")
        wanted = [args[i + 1]]
        del args[i:i + 2]
    for device in args or ["iphone", "ipad"]:
        for locale in wanted or locales():
            emit(locale, device)


if __name__ == "__main__":
    main()
