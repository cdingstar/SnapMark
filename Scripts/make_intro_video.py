#!/usr/bin/env python3
from __future__ import annotations

import math
import plistlib
import subprocess
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parents[1]
WIDTH = 1920
HEIGHT = 1080
FPS = 30
VERSION = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
DMG_NAME = f"SnapMark-{VERSION}.dmg"
DOWNLOAD_URL = f"https://github.com/cdingstar/SnapMark/blob/main/dist/{DMG_NAME}"
OUT_DIR = ROOT / "Docs/Video"
VIDEO_PATH = OUT_DIR / f"SnapMark-{VERSION}-20s-intro.mp4"
SRT_PATH = OUT_DIR / f"SnapMark-{VERSION}-20s-intro.srt"
POSTER_PATH = OUT_DIR / f"SnapMark-{VERSION}-20s-intro-poster.png"


@dataclass(frozen=True)
class Scene:
    key: str
    duration: float
    title: str
    body: str
    subtitle: str
    image: str | None = None


SCENES = [
    Scene(
        key="intro",
        duration=2.2,
        title="SnapMark",
        body="截图、标注、分享，一步完成",
        subtitle="SnapMark：你的 macOS 截图标注工具。",
    ),
    Scene(
        key="capture",
        duration=2.2,
        title="快速截图",
        body="区域 / 窗口 / 全屏",
        subtitle="区域、窗口、全屏，快速开始截图。",
        image="Docs/Images/final-ui/02-capture-selection-annotated.png",
    ),
    Scene(
        key="markup",
        duration=2.2,
        title="一站式标注",
        body="Arrow · Rect · Text · Mosaic · Lens · Pen",
        subtitle="截图后直接标注：箭头、矩形、文字、马赛克、放大镜和 Pen。",
        image="Docs/Images/final-ui/03-editor-window-annotated.png",
    ),
    Scene(
        key="edit",
        duration=2.0,
        title="精细编辑",
        body="颜色、字号、缩放比例都可控",
        subtitle="颜色、文字大小和缩放比例，按需要精确调整。",
        image="Docs/Images/final-ui/04-color-picker-annotated.png",
    ),
    Scene(
        key="share",
        duration=2.0,
        title="复制 / 保存 / 分享",
        body="系统分享、拖拽复制、自动保存",
        subtitle="复制、保存、拖拽到别处，或通过系统分享发送。",
        image="Docs/Images/final-ui/08-share-panel-annotated.png",
    ),
    Scene(
        key="settings",
        duration=2.0,
        title="贴合你的习惯",
        body="快捷键、保存目录、开机启动",
        subtitle="快捷键、存储目录和启动方式都可以自定义。",
        image="Docs/Images/final-ui/05-settings-window-annotated.png",
    ),
    Scene(
        key="creators",
        duration=2.0,
        title="为开发者和创作者",
        body="少解释，多截图；少来回，多清晰",
        subtitle="适合反馈 bug、写文档、分享想法。",
        image="Docs/Images/final-ui/07-about-dialog-annotated.png",
    ),
    Scene(
        key="summary",
        duration=2.2,
        title="Capture. Mark. Share.",
        body="轻量、快速、常驻菜单栏",
        subtitle="Capture. Mark. Share. 轻量快速，随时可用。",
        image="Docs/Images/final-ui/09-final-ui-map.png",
    ),
    Scene(
        key="download",
        duration=2.2,
        title="Download Now",
        body=f"安装包：{DMG_NAME}",
        subtitle=f"安装包已准备好：{DMG_NAME}。",
    ),
]


def font(size: int, weight: str = "regular") -> ImageFont.FreeTypeFont:
    candidates = [
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/System/Library/Fonts/STHeiti Light.ttc",
        "/Library/Fonts/Arial Unicode.ttf",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/Supplemental/Songti.ttc",
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
    ]
    for candidate in candidates:
        try:
            return ImageFont.truetype(candidate, size=size)
        except OSError:
            continue
    return ImageFont.load_default()


FONT_HERO = font(96)
FONT_TITLE = font(62)
FONT_BODY = font(34)
FONT_SMALL = font(25)
FONT_SUBTITLE = font(34)
FONT_META = font(21)


def ease(value: float) -> float:
    value = max(0.0, min(1.0, value))
    return value * value * (3 - 2 * value)


def alpha_paste(base: Image.Image, layer: Image.Image, xy: tuple[int, int]) -> None:
    base.alpha_composite(layer, xy)


def gradient_background(frame_index: int) -> Image.Image:
    image = Image.new("RGBA", (WIDTH, HEIGHT), "#070b12")
    draw = ImageDraw.Draw(image, "RGBA")
    offset = math.sin(frame_index / FPS * 0.9)

    for radius, color, center in [
        (560, (107, 70, 255, 90), (140 + int(offset * 36), 130)),
        (660, (30, 132, 255, 72), (1540 - int(offset * 42), 720)),
        (470, (88, 44, 230, 60), (940, 260 + int(offset * 24))),
    ]:
        glow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow, "RGBA")
        cx, cy = center
        for i in range(radius, 0, -16):
            a = int(color[3] * (1 - i / radius) ** 1.8)
            gd.ellipse((cx - i, cy - i, cx + i, cy + i), fill=(*color[:3], a))
        image.alpha_composite(glow)

    for y in range(0, HEIGHT, 4):
        shade = int(10 + 22 * y / HEIGHT)
        draw.rectangle((0, y, WIDTH, y + 4), fill=(shade, shade + 2, shade + 8, 34))

    draw.line((0, HEIGHT - 118, WIDTH, HEIGHT - 118), fill=(255, 255, 255, 28), width=2)
    draw.text((68, HEIGHT - 83), "SnapMark", fill=(154, 82, 255, 255), font=FONT_BODY)
    draw.text((228, HEIGHT - 83), "– your everyday screenshot & markup tool.", fill=(210, 218, 235, 210), font=FONT_BODY)
    return image


def rounded_card(size: tuple[int, int], radius: int, fill: tuple[int, int, int, int], outline=(255, 255, 255, 42)) -> Image.Image:
    card = Image.new("RGBA", size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(card, "RGBA")
    draw.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=fill, outline=outline, width=2)
    return card


def draw_text(draw: ImageDraw.ImageDraw, xy: tuple[int, int], text: str, fill, font_obj, spacing: int = 4) -> None:
    draw.multiline_text(xy, text, fill=fill, font=font_obj, spacing=spacing)


def wrap_text(text: str, max_chars: int) -> str:
    words = text.split(" ")
    if len(words) == 1:
        lines = []
        line = ""
        for char in text:
            if len(line) >= max_chars:
                lines.append(line)
                line = ""
            line += char
        if line:
            lines.append(line)
        return "\n".join(lines)

    lines: list[str] = []
    line = ""
    for word in words:
        next_line = word if not line else f"{line} {word}"
        if len(next_line) > max_chars:
            lines.append(line)
            line = word
        else:
            line = next_line
    if line:
        lines.append(line)
    return "\n".join(lines)


def contain_on_canvas(source: Image.Image, size: tuple[int, int], background=(8, 12, 18, 255)) -> Image.Image:
    canvas = Image.new("RGBA", size, background)
    scale = min(size[0] / source.width, size[1] / source.height)
    resized = source.resize((int(source.width * scale), int(source.height * scale)), Image.Resampling.LANCZOS)
    canvas.alpha_composite(resized, ((size[0] - resized.width) // 2, (size[1] - resized.height) // 2))
    return canvas


def animated_image(source: Image.Image, size: tuple[int, int], progress: float, pan: float = 0.0) -> Image.Image:
    fitted = contain_on_canvas(source, size)
    zoom = 1.0 + 0.052 * ease(progress)
    resized = fitted.resize((int(size[0] * zoom), int(size[1] * zoom)), Image.Resampling.LANCZOS)
    max_x = resized.width - size[0]
    max_y = resized.height - size[1]
    crop_x = int(max_x * (0.5 + 0.28 * pan))
    crop_y = int(max_y * (0.5 + 0.18 * math.sin(progress * math.pi * 2)))
    return resized.crop((crop_x, crop_y, crop_x + size[0], crop_y + size[1]))


def paste_screenshot_card(base: Image.Image, source: Image.Image, box: tuple[int, int, int, int], progress: float, pan: float = 0.0) -> None:
    x, y, w, h = box
    shadow = rounded_card((w, h), 30, (0, 0, 0, 150), (0, 0, 0, 0)).filter(ImageFilter.GaussianBlur(18))
    alpha_paste(base, shadow, (x + 16, y + 20))

    card = rounded_card((w, h), 30, (12, 18, 28, 230))
    visual = animated_image(source, (w - 36, h - 36), progress, pan)
    mask = Image.new("L", visual.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, visual.width - 1, visual.height - 1), radius=22, fill=255)
    visual_masked = Image.new("RGBA", visual.size, (0, 0, 0, 0))
    visual_masked.paste(visual, (0, 0), mask)
    card.alpha_composite(visual_masked, (18, 18))
    alpha_paste(base, card, (x, y))


def draw_lower_subtitle(base: Image.Image, subtitle: str) -> None:
    draw = ImageDraw.Draw(base, "RGBA")
    text_value = wrap_text(subtitle, 42)
    bbox = draw.multiline_textbbox((0, 0), text_value, font=FONT_SUBTITLE, spacing=8)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    x = (WIDTH - tw) // 2
    y = HEIGHT - 182 - th // 2
    pad_x, pad_y = 32, 18
    draw.rounded_rectangle((x - pad_x, y - pad_y, x + tw + pad_x, y + th + pad_y), radius=24, fill=(0, 0, 0, 132), outline=(255, 255, 255, 32), width=1)
    draw.multiline_text((x, y), text_value, fill=(244, 248, 255, 245), font=FONT_SUBTITLE, spacing=8, align="center")


def draw_time_badge(base: Image.Image, start: float, end: float) -> None:
    draw = ImageDraw.Draw(base, "RGBA")
    text_value = f"{start:04.1f}s–{end:04.1f}s"
    draw.rounded_rectangle((28, 26, 188, 62), radius=12, fill=(72, 60, 185, 130), outline=(168, 150, 255, 80), width=1)
    draw.text((48, 31), text_value, fill=(245, 246, 255, 236), font=FONT_META)


def draw_brand_icon(base: Image.Image, icon: Image.Image, x: int, y: int, size: int) -> None:
    resized = icon.resize((size, size), Image.Resampling.LANCZOS)
    shadow = Image.new("RGBA", (size + 64, size + 64), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow, "RGBA")
    sd.rounded_rectangle((32, 32, 32 + size, 32 + size), radius=36, fill=(86, 69, 255, 160))
    shadow = shadow.filter(ImageFilter.GaussianBlur(24))
    alpha_paste(base, shadow, (x - 32, y - 24))
    alpha_paste(base, resized, (x, y))


def draw_text_block(base: Image.Image, scene: Scene, progress: float, x: int, y: int, accent=(114, 92, 255, 255)) -> None:
    draw = ImageDraw.Draw(base, "RGBA")
    dx = int((1 - ease(progress)) * -34)
    draw.text((x + dx, y), scene.title, fill=accent, font=FONT_TITLE)
    draw.multiline_text((x + dx, y + 86), wrap_text(scene.body, 23), fill=(245, 248, 255, 235), font=FONT_BODY, spacing=10)


def draw_markup_animation(base: Image.Image, progress: float) -> None:
    draw = ImageDraw.Draw(base, "RGBA")
    p = ease(progress)
    x0, y0 = 1000, 430
    x1, y1 = 1378, 620
    mx = int(x0 + (x1 - x0) * p)
    my = int(y0 + (y1 - y0) * p)
    draw.line((x0, y0, mx, my), fill=(255, 76, 98, 220), width=10)
    if p > 0.82:
        draw.line((x1, y1, x1 - 44, y1 - 6), fill=(255, 76, 98, 220), width=10)
        draw.line((x1, y1, x1 - 22, y1 - 38), fill=(255, 76, 98, 220), width=10)
    rect_alpha = int(180 * min(1, progress * 1.8))
    draw.rounded_rectangle((1004, 675, 1310, 825), radius=10, outline=(45, 132, 255, rect_alpha), width=6)


def draw_download_card(base: Image.Image, icon: Image.Image, progress: float) -> None:
    draw = ImageDraw.Draw(base, "RGBA")
    draw_brand_icon(base, icon, 250, 330, 210)
    draw.text((510, 348), "SnapMark", fill=(255, 255, 255, 250), font=FONT_HERO)
    draw.text((512, 470), "Capture. Mark. Share.", fill=(139, 88, 255, 255), font=FONT_TITLE)

    card_x, card_y, card_w, card_h = 610, 610, 1040, 230
    shadow = rounded_card((card_w, card_h), 34, (0, 0, 0, 180), (0, 0, 0, 0)).filter(ImageFilter.GaussianBlur(22))
    alpha_paste(base, shadow, (card_x + 20, card_y + 24))
    draw.rounded_rectangle((card_x, card_y, card_x + card_w, card_y + card_h), radius=34, fill=(45, 75, 215, 235), outline=(138, 159, 255, 120), width=2)
    draw.rounded_rectangle((card_x + 32, card_y + 48, card_x + 154, card_y + 170), radius=26, fill=(255, 255, 255, 28), outline=(255, 255, 255, 78), width=2)
    draw.line((card_x + 93, card_y + 72, card_x + 93, card_y + 124), fill=(255, 255, 255, 230), width=8)
    draw.line((card_x + 68, card_y + 104, card_x + 93, card_y + 130, card_x + 118, card_y + 104), fill=(255, 255, 255, 230), width=8)
    draw.line((card_x + 58, card_y + 146, card_x + 128, card_y + 146), fill=(255, 255, 255, 230), width=8)

    url_lines = "github.com/cdingstar/SnapMark/blob/main/dist/\n" + DMG_NAME
    draw.text((card_x + 196, card_y + 48), "下载链接", fill=(255, 255, 255, 238), font=FONT_SMALL)
    draw.multiline_text((card_x + 196, card_y + 86), url_lines, fill=(255, 255, 255, 250), font=FONT_BODY, spacing=7)
    pulse = int(22 * (0.5 + 0.5 * math.sin(progress * math.pi * 2)))
    draw.rounded_rectangle((card_x, card_y, card_x + card_w, card_y + card_h), radius=34, outline=(170, 188, 255, 90 + pulse), width=3)


def render_scene(scene: Scene, progress: float, frame_index: int, source: Image.Image | None, icon: Image.Image, scene_start: float, scene_end: float) -> Image.Image:
    base = gradient_background(frame_index)
    draw = ImageDraw.Draw(base, "RGBA")
    draw_time_badge(base, scene_start, scene_end)

    if scene.key == "intro":
        draw_brand_icon(base, icon, 250, 310, 210)
        draw.text((510, 328), "SnapMark", fill=(255, 255, 255, 255), font=FONT_HERO)
        draw.text((514, 458), "Screenshot & Markup", fill=(238, 243, 255, 238), font=FONT_TITLE)
        draw.text((514, 540), "Made Simple.", fill=(150, 86, 255, 255), font=FONT_TITLE)
        draw.rounded_rectangle((1218, 278, 1808, 640), radius=36, fill=(255, 255, 255, 18), outline=(255, 255, 255, 36), width=2)
        if (ROOT / "Docs/Images/snapmark-ui-overview.png").exists():
            overview = Image.open(ROOT / "Docs/Images/snapmark-ui-overview.png").convert("RGBA")
            paste_screenshot_card(base, overview, (1240, 300, 546, 318), progress, 0.1)
    elif scene.key == "download":
        draw_download_card(base, icon, progress)
    else:
        accent = (78, 134, 255, 255) if scene.key in {"markup", "summary", "creators"} else (151, 89, 255, 255)
        draw_text_block(base, scene, progress, 70, 215, accent)
        if source is not None:
            if scene.key == "summary":
                paste_screenshot_card(base, source, (635, 120, 1160, 690), progress, -0.2)
            elif scene.key == "markup":
                paste_screenshot_card(base, source, (690, 116, 1080, 690), progress, 0.15)
                draw_markup_animation(base, progress)
            else:
                paste_screenshot_card(base, source, (680, 130, 1050, 650), progress, -0.1)

        if scene.key == "capture":
            p = ease(progress)
            sx, sy = 1008, 220
            ex, ey = 1486, 620
            draw.rounded_rectangle((sx, sy, sx + (ex - sx) * p, sy + (ey - sy) * p), radius=8, outline=(82, 156, 255, 220), width=5)
            draw.ellipse((1470, 502, 1504, 536), fill=(255, 255, 255, 180), outline=(82, 156, 255, 220), width=3)
        elif scene.key == "share":
            for i, color in enumerate([(88, 180, 255, 170), (152, 90, 255, 170), (255, 204, 82, 150)]):
                y = 345 + i * 92
                draw.line((594, y, 735, y + 28), fill=color, width=5)
        elif scene.key == "settings":
            draw.rounded_rectangle((732, 736, 1640, 798), radius=20, outline=(107, 173, 255, 180), width=4)

    draw_lower_subtitle(base, scene.subtitle)
    return base


def srt_time(seconds: float) -> str:
    millis = int(round(seconds * 1000))
    h = millis // 3_600_000
    millis %= 3_600_000
    m = millis // 60_000
    millis %= 60_000
    s = millis // 1000
    ms = millis % 1000
    return f"{h:02}:{m:02}:{s:02},{ms:03}"


def write_srt() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    cursor = 0.0
    chunks = []
    for index, scene in enumerate(SCENES, 1):
        start = cursor
        end = cursor + scene.duration
        chunks.append(f"{index}\n{srt_time(start)} --> {srt_time(end)}\n{scene.subtitle}\n")
        cursor = end
    SRT_PATH.write_text("\n".join(chunks), encoding="utf-8")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    icon = Image.open(ROOT / "Resources/SnapMarkIcon-1024.png").convert("RGBA")
    sources = {
        scene.image: Image.open(ROOT / scene.image).convert("RGBA")
        for scene in SCENES
        if scene.image
    }
    write_srt()

    total_frames = int(round(sum(scene.duration for scene in SCENES) * FPS))
    ffmpeg = [
        "ffmpeg",
        "-y",
        "-f", "rawvideo",
        "-pix_fmt", "rgba",
        "-s:v", f"{WIDTH}x{HEIGHT}",
        "-r", str(FPS),
        "-i", "-",
        "-f", "lavfi",
        "-i", "anullsrc=channel_layout=stereo:sample_rate=48000",
        "-shortest",
        "-c:v", "libx264",
        "-preset", "medium",
        "-crf", "18",
        "-pix_fmt", "yuv420p",
        "-c:a", "aac",
        "-b:a", "96k",
        "-movflags", "+faststart",
        str(VIDEO_PATH),
    ]

    process = subprocess.Popen(ffmpeg, stdin=subprocess.PIPE)
    assert process.stdin is not None

    frame_index = 0
    elapsed = 0.0
    poster_saved = False
    for scene in SCENES:
        frames = int(round(scene.duration * FPS))
        source = sources.get(scene.image)
        for local_frame in range(frames):
            progress = local_frame / max(1, frames - 1)
            frame = render_scene(scene, progress, frame_index, source, icon, elapsed, elapsed + scene.duration)
            if not poster_saved and scene.key == "intro" and progress > 0.42:
                frame.convert("RGB").save(POSTER_PATH)
                poster_saved = True
            process.stdin.write(frame.tobytes())
            frame_index += 1
        elapsed += scene.duration

    process.stdin.close()
    return_code = process.wait()
    if return_code != 0:
        raise SystemExit(return_code)

    print(f"video: {VIDEO_PATH}")
    print(f"srt: {SRT_PATH}")
    print(f"poster: {POSTER_PATH}")
    print(f"frames: {frame_index}/{total_frames}")
    print(f"download: {DOWNLOAD_URL}")


if __name__ == "__main__":
    main()
