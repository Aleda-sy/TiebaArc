#!/usr/bin/env python3
"""Create compatible app icon variants and editable source layers from the approved reference."""
from pathlib import Path
import json

from PIL import Image, ImageChops, ImageDraw, ImageOps


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "assets/branding/source/tiebaarc-reference.png"
LAYERS = ROOT / "assets/branding/layers"
APP_ICON = ROOT / "App/Resources/Assets.xcassets/AppIcon.appiconset"
MARK = ROOT / "App/Resources/Assets.xcassets/TiebaArcMark.imageset"
SIZE = (1024, 1024)


def background_cutout(image: Image.Image) -> Image.Image:
    work = image.convert("RGB").copy()
    key = (1, 2, 3)
    ImageDraw.floodfill(work, (0, 0), key, thresh=42)
    rgba = image.convert("RGBA")
    pixels = rgba.load()
    mask = work.load()
    for y in range(rgba.height):
        for x in range(rgba.width):
            if mask[x, y] == key:
                pixels[x, y] = (0, 0, 0, 0)
    return rgba


def write_json(path: Path, value: dict) -> None:
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def main() -> None:
    if not SOURCE.is_file():
        raise SystemExit(f"Missing icon reference: {SOURCE}")
    reference = Image.open(SOURCE).convert("RGBA").resize(SIZE, Image.Resampling.LANCZOS)

    # Preserve the reference's pale-blue crescent as a separate editable overlay.
    rgb = reference.convert("RGB")
    red, green, blue = rgb.split()
    blue_red = ImageChops.subtract(blue, red)
    luminance = ImageOps.grayscale(rgb)
    arc_mask = ImageChops.multiply(
        blue_red.point(lambda value: 255 if value >= 12 else 0),
        luminance.point(lambda value: 255 if value >= 168 else 0),
    )
    arc = Image.new("RGBA", SIZE, (130, 184, 255, 0))
    arc.putalpha(arc_mask)
    foreground = background_cutout(reference)
    foreground.putalpha(ImageChops.subtract(foreground.getchannel("A"), arc_mask))

    LAYERS.mkdir(parents=True, exist_ok=True)
    (APP_ICON).mkdir(parents=True, exist_ok=True)
    MARK.mkdir(parents=True, exist_ok=True)

    reference.save(APP_ICON / "AppIcon-Light.png", optimize=True)
    dark = Image.new("RGBA", SIZE, (27, 30, 36, 255))
    dark.alpha_composite(foreground)
    dark.alpha_composite(arc)
    dark.convert("RGB").save(APP_ICON / "AppIcon-Dark.png", optimize=True)
    tinted = Image.new("RGBA", SIZE, (255, 255, 255, 0))
    tinted.putalpha(foreground.getchannel("A"))
    tinted.save(APP_ICON / "AppIcon-Tinted.png", optimize=True)

    foreground.save(LAYERS / "Foreground.png", optimize=True)
    arc.save(LAYERS / "ArcHighlight.png", optimize=True)
    Image.new("RGBA", SIZE, (246, 248, 252, 255)).save(LAYERS / "Background-Light.png", optimize=True)
    Image.new("RGBA", SIZE, (27, 30, 36, 255)).save(LAYERS / "Background-Dark.png", optimize=True)
    tinted.save(LAYERS / "Foreground-Monochrome.png", optimize=True)
    reference.save(MARK / "TiebaArcMark.png", optimize=True)

    write_json(APP_ICON / "Contents.json", {
        "images": [
            {"filename": "AppIcon-Light.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
            {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": "AppIcon-Dark.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
            {"appearances": [{"appearance": "luminosity", "value": "tinted"}], "filename": "AppIcon-Tinted.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"},
        ],
        "info": {"author": "xcode", "version": 1},
    })
    write_json(MARK / "Contents.json", {
        "images": [{"filename": "TiebaArcMark.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
    })


if __name__ == "__main__":
    main()
