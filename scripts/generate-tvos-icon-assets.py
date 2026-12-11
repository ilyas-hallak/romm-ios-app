#!/usr/bin/env python3
"""Regenerate the romm-tv App Icon & Top Shelf Image brand assets from the RomM logo SVGs.

Source of truth: ~/Privat/Projects/harness/state/assets/romm-tv-icon/{isotipo,logotipo}.svg
(same logo as the iPhone app icon). Rasterizes via macOS QuickLook (qlmanage), since the
repo has no other SVG renderer, and composites the layers with Pillow.

Run: python3 scripts/generate-tvos-icon-assets.py
"""

import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops, ImageMath

# qlmanage (macOS QuickLook) is the only SVG rasterizer available in this environment.
# It always flattens the canvas against an opaque white matte, so anything meant to be
# transparent (the page background, the punched-out button holes) comes back as solid
# white instead. None of the logo's own colors are anywhere near white, so pixels close
# to white are de-matted back to transparent after rasterizing. Edge pixels are also
# color-decontaminated (un-blended against the white matte), otherwise a faint light
# fringe is left wherever an anti-aliased edge met the matte.
WHITE_DEMATTE_START = 246  # channel value where de-matting begins (opaque below this)
WHITE_DEMATTE_END = 255


def dematte_white(image: Image.Image) -> Image.Image:
    r, g, b, _ = image.convert("RGBA").split()
    min_channel = ImageChops.darker(ImageChops.darker(r, g), b)
    span = WHITE_DEMATTE_END - WHITE_DEMATTE_START
    lut = [
        255 if v <= WHITE_DEMATTE_START else round(255 * (255 - v) / span)
        for v in range(256)
    ]
    alpha = min_channel.point(lut)

    alpha_f = alpha.convert("F")
    alpha_safe = ImageMath.lambda_eval(lambda v: ImageMath.imagemath_max(v["a"], 1.0), a=alpha_f)

    def decontaminate(channel: Image.Image) -> Image.Image:
        channel_f = channel.convert("F")
        true_f = ImageMath.lambda_eval(
            lambda v: 255.0 * (v["c"] - 255.0 + v["a"]) / v["a_safe"],
            c=channel_f,
            a=alpha_f,
            a_safe=alpha_safe,
        )
        return true_f.convert("L")

    return Image.merge("RGBA", (decontaminate(r), decontaminate(g), decontaminate(b), alpha))

REPO_ROOT = Path(__file__).resolve().parent.parent
ASSET_SOURCE_DIR = Path("~/Privat/Projects/harness/state/assets/romm-tv-icon").expanduser()
ISOTIPO_SVG = ASSET_SOURCE_DIR / "isotipo.svg"
LOGOTIPO_SVG = ASSET_SOURCE_DIR / "logotipo.svg"

BRAND_ASSETS = (
    REPO_ROOT
    / "romm"
    / "romm-tv"
    / "Assets.xcassets"
    / "App Icon & Top Shelf Image.brandassets"
)

SVG_NS = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG_NS)

BG_TOP = "#553f99"  # medium purple, matches the isotipo body
BG_BOTTOM = "#38286a"  # dark purple, matches the isotipo body


def tag(name: str) -> str:
    return f"{{{SVG_NS}}}{name}"


def split_isotipo_layers() -> tuple[str, str]:
    """Split isotipo.svg into (silhouette_without_buttons, buttons_only) SVG strings."""
    tree = ET.parse(ISOTIPO_SVG)
    root = tree.getroot()

    silhouette = ET.fromstring(ET.tostring(root))
    for circle in silhouette.findall(tag("circle")):
        silhouette.remove(circle)

    buttons = ET.fromstring(ET.tostring(root))
    for path in buttons.findall(tag("path")):
        buttons.remove(path)

    return ET.tostring(silhouette, encoding="unicode"), ET.tostring(buttons, encoding="unicode")


def rasterize_svg(svg_text: str, pixel_size: int) -> Image.Image:
    """Rasterize an SVG string to a square transparent PNG of pixel_size x pixel_size."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        svg_path = tmp_path / "input.svg"
        svg_path.write_text(svg_text)
        subprocess.run(
            ["qlmanage", "-t", "-s", str(pixel_size), "-o", str(tmp_path), str(svg_path)],
            check=True,
            capture_output=True,
        )
        out_path = tmp_path / "input.svg.png"
        image = dematte_white(Image.open(out_path))
        if image.size != (pixel_size, pixel_size):
            image = image.resize((pixel_size, pixel_size), Image.LANCZOS)
        return image.copy()


def rasterize_svg_file(svg_path: Path, pixel_height: int) -> Image.Image:
    """Rasterize an SVG file, scaled to a target pixel height, keeping its own aspect ratio."""
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        subprocess.run(
            ["qlmanage", "-t", "-s", str(pixel_height * 6), "-o", str(tmp_path), str(svg_path)],
            check=True,
            capture_output=True,
        )
        out_path = tmp_path / f"{svg_path.name}.png"
        image = dematte_white(Image.open(out_path))
        scale = pixel_height / image.height
        new_size = (max(1, round(image.width * scale)), pixel_height)
        return image.resize(new_size, Image.LANCZOS)


def linear_gradient(width: int, height: int, top_hex: str, bottom_hex: str) -> Image.Image:
    """A fully opaque vertical gradient, used as the back layer / top shelf background."""

    def hex_to_rgb(value: str) -> tuple[int, int, int]:
        value = value.lstrip("#")
        return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))

    top = hex_to_rgb(top_hex)
    bottom = hex_to_rgb(bottom_hex)
    base = Image.new("RGB", (1, height))
    pixels = base.load()
    for y in range(height):
        t = y / max(1, height - 1)
        pixels[0, y] = tuple(round(top[c] + (bottom[c] - top[c]) * t) for c in range(3))
    return base.resize((width, height))


def paste_centered(canvas: Image.Image, content: Image.Image, target_content_height: int) -> None:
    scale = target_content_height / content.height
    resized = content.resize(
        (max(1, round(content.width * scale)), target_content_height), Image.LANCZOS
    )
    x = (canvas.width - resized.width) // 2
    y = (canvas.height - resized.height) // 2
    canvas.alpha_composite(resized, (x, y))


def write_png(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, "PNG")


def write_json(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content.strip() + "\n")


LAYER_CONTENTS_JSON = """
{
  "info" : {
    "version" : 1,
    "author" : "xcode"
  }
}
"""


def imagestack_contents_json() -> str:
    return """
{
  "layers" : [
    {
      "filename" : "Front.imagestacklayer"
    },
    {
      "filename" : "Middle.imagestacklayer"
    },
    {
      "filename" : "Back.imagestacklayer"
    }
  ],
  "info" : {
    "version" : 1,
    "author" : "xcode"
  }
}
"""


def scaled_imageset_contents_json(filename_1x: str, filename_2x: str) -> str:
    return f"""
{{
  "images" : [
    {{
      "idiom" : "tv",
      "scale" : "1x",
      "filename" : "{filename_1x}"
    }},
    {{
      "idiom" : "tv",
      "scale" : "2x",
      "filename" : "{filename_2x}"
    }}
  ],
  "info" : {{
    "version" : 1,
    "author" : "xcode"
  }}
}}
"""


def single_scale_imageset_contents_json(filename: str) -> str:
    return f"""
{{
  "images" : [
    {{
      "idiom" : "tv",
      "filename" : "{filename}"
    }}
  ],
  "info" : {{
    "version" : 1,
    "author" : "xcode"
  }}
}}
"""


def top_shelf_contents_json(filename_1x: str, filename_2x: str) -> str:
    return f"""
{{
  "images" : [
    {{
      "idiom" : "tv",
      "scale" : "1x",
      "filename" : "{filename_1x}"
    }},
    {{
      "idiom" : "tv",
      "scale" : "2x",
      "filename" : "{filename_2x}"
    }},
    {{
      "idiom" : "tv-marketing",
      "scale" : "1x",
      "filename" : "{filename_1x}"
    }},
    {{
      "idiom" : "tv-marketing",
      "scale" : "2x",
      "filename" : "{filename_2x}"
    }}
  ],
  "info" : {{
    "version" : 1,
    "author" : "xcode"
  }}
}}
"""


def brandassets_contents_json() -> str:
    return """
{
  "assets" : [
    {
      "size" : "1280x768",
      "idiom" : "tv",
      "filename" : "App Icon - App Store.imagestack",
      "role" : "primary-app-icon"
    },
    {
      "size" : "400x240",
      "idiom" : "tv",
      "filename" : "App Icon.imagestack",
      "role" : "primary-app-icon"
    },
    {
      "size" : "2320x720",
      "idiom" : "tv",
      "filename" : "Top Shelf Image Wide.imageset",
      "role" : "top-shelf-image-wide"
    },
    {
      "size" : "1920x720",
      "idiom" : "tv",
      "filename" : "Top Shelf Image.imageset",
      "role" : "top-shelf-image"
    }
  ],
  "info" : {
    "version" : 1,
    "author" : "xcode"
  }
}
"""


def build_app_icon_layers(width: int, height: int, mark_height_ratio: float, silhouette: Image.Image, buttons: Image.Image) -> tuple[Image.Image, Image.Image, Image.Image]:
    back = linear_gradient(width, height, BG_TOP, BG_BOTTOM).convert("RGBA")

    mark_height = round(height * mark_height_ratio)
    middle = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    paste_centered(middle, silhouette, mark_height)

    front = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    paste_centered(front, buttons, mark_height)

    return back, middle, front


def recolor(image: Image.Image, hex_color: str) -> Image.Image:
    """Replace every opaque pixel's color, keeping the existing alpha (for single-tone marks)."""
    r, g, b = (int(hex_color.lstrip("#")[i : i + 2], 16) for i in (0, 2, 4))
    _, _, _, alpha = image.split()
    solid = Image.new("RGBA", image.size, (r, g, b, 255))
    solid.putalpha(alpha)
    return solid


# The official icon+wordmark lockup, from the RomM web app's nav bar (AppNav.vue):
# isotipo at 32px height, logotipo at 22px height, 10px gap, vertically centered.
LOCKUP_WORDMARK_TO_MARK_RATIO = 22 / 32
LOCKUP_GAP_TO_MARK_RATIO = 10 / 32


def build_top_shelf(width: int, height: int, isotipo_png: Image.Image, logotipo_png: Image.Image) -> Image.Image:
    canvas = linear_gradient(width, height, BG_TOP, BG_BOTTOM).convert("RGBA")

    # The wordmark ships as brand-purple-on-white print art; recolor it to the icon's
    # lightest tone so it reads against the purple gradient instead of disappearing into it.
    logotipo_png = recolor(logotipo_png, "#ede4f1")

    mark_height = round(height * 0.46)
    mark = isotipo_png.resize(
        (round(isotipo_png.width * mark_height / isotipo_png.height), mark_height), Image.LANCZOS
    )
    wordmark_height = round(mark_height * LOCKUP_WORDMARK_TO_MARK_RATIO)
    wordmark = logotipo_png.resize(
        (round(logotipo_png.width * wordmark_height / logotipo_png.height), wordmark_height),
        Image.LANCZOS,
    )

    gap = round(mark_height * LOCKUP_GAP_TO_MARK_RATIO)
    lockup_width = mark.width + gap + wordmark.width
    start_x = (width - lockup_width) // 2
    mark_y = (height - mark.height) // 2
    wordmark_y = mark_y + (mark.height - wordmark.height) // 2

    canvas.alpha_composite(mark, (start_x, mark_y))
    canvas.alpha_composite(wordmark, (start_x + mark.width + gap, wordmark_y))
    return canvas


def main() -> None:
    if BRAND_ASSETS.exists():
        shutil.rmtree(BRAND_ASSETS)

    silhouette_svg, buttons_svg = split_isotipo_layers()
    silhouette_2x = rasterize_svg(silhouette_svg, 2048)
    buttons_2x = rasterize_svg(buttons_svg, 2048)

    write_json(BRAND_ASSETS.parent / "Contents.json", LAYER_CONTENTS_JSON)
    write_json(BRAND_ASSETS / "Contents.json", brandassets_contents_json())

    # App Icon (Home Screen): 400x240 @1x, 800x480 @2x, image stack with 3 parallax layers.
    stack = BRAND_ASSETS / "App Icon.imagestack"
    write_json(stack / "Contents.json", imagestack_contents_json())
    for layer_name in ("Front", "Middle", "Back"):
        write_json(stack / f"{layer_name}.imagestacklayer" / "Contents.json", LAYER_CONTENTS_JSON)

    back_1x, middle_1x, front_1x = build_app_icon_layers(400, 240, 0.74, silhouette_2x, buttons_2x)
    back_2x, middle_2x, front_2x = build_app_icon_layers(800, 480, 0.74, silhouette_2x, buttons_2x)

    for layer_name, img_1x, img_2x in (
        ("Front", front_1x, front_2x),
        ("Middle", middle_1x, middle_2x),
        ("Back", back_1x, back_2x),
    ):
        imageset = stack / f"{layer_name}.imagestacklayer" / "Content.imageset"
        filename_1x = f"AppIcon-{layer_name}@1x.png"
        filename_2x = f"AppIcon-{layer_name}@2x.png"
        write_json(imageset / "Contents.json", scaled_imageset_contents_json(filename_1x, filename_2x))
        write_png(img_1x, imageset / filename_1x)
        write_png(img_2x, imageset / filename_2x)

    # App Icon (App Store): 1280x768, single scale, same 3 layers.
    store_stack = BRAND_ASSETS / "App Icon - App Store.imagestack"
    write_json(store_stack / "Contents.json", imagestack_contents_json())
    for layer_name in ("Front", "Middle", "Back"):
        write_json(
            store_stack / f"{layer_name}.imagestacklayer" / "Contents.json", LAYER_CONTENTS_JSON
        )

    back_store, middle_store, front_store = build_app_icon_layers(
        1280, 768, 0.74, silhouette_2x, buttons_2x
    )
    for layer_name, img in (
        ("Front", front_store),
        ("Middle", middle_store),
        ("Back", back_store),
    ):
        imageset = store_stack / f"{layer_name}.imagestacklayer" / "Content.imageset"
        filename = f"AppIcon-AppStore-{layer_name}.png"
        write_json(imageset / "Contents.json", single_scale_imageset_contents_json(filename))
        write_png(img, imageset / filename)

    # Top Shelf Image: 1920x720 @1x, 3840x1440 @2x.
    isotipo_mark_2x = rasterize_svg(silhouette_svg, 2048)
    isotipo_full_2x = Image.new("RGBA", (2048, 2048), (0, 0, 0, 0))
    isotipo_full_2x.alpha_composite(silhouette_2x, (0, 0))
    isotipo_full_2x.alpha_composite(buttons_2x, (0, 0))
    logotipo_2x = rasterize_svg_file(LOGOTIPO_SVG, 600)

    top_shelf_1x = build_top_shelf(1920, 720, isotipo_full_2x, logotipo_2x)
    top_shelf_2x = build_top_shelf(3840, 1440, isotipo_full_2x, logotipo_2x)
    top_shelf_set = BRAND_ASSETS / "Top Shelf Image.imageset"
    write_json(
        top_shelf_set / "Contents.json",
        top_shelf_contents_json("TopShelf@1x.png", "TopShelf@2x.png"),
    )
    write_png(top_shelf_1x, top_shelf_set / "TopShelf@1x.png")
    write_png(top_shelf_2x, top_shelf_set / "TopShelf@2x.png")

    # Top Shelf Image Wide: 2320x720 @1x, 4640x1440 @2x.
    top_shelf_wide_1x = build_top_shelf(2320, 720, isotipo_full_2x, logotipo_2x)
    top_shelf_wide_2x = build_top_shelf(4640, 1440, isotipo_full_2x, logotipo_2x)
    top_shelf_wide_set = BRAND_ASSETS / "Top Shelf Image Wide.imageset"
    write_json(
        top_shelf_wide_set / "Contents.json",
        top_shelf_contents_json("TopShelfWide@1x.png", "TopShelfWide@2x.png"),
    )
    write_png(top_shelf_wide_1x, top_shelf_wide_set / "TopShelfWide@1x.png")
    write_png(top_shelf_wide_2x, top_shelf_wide_set / "TopShelfWide@2x.png")

    print(f"Wrote brand assets to {BRAND_ASSETS}")


if __name__ == "__main__":
    main()
