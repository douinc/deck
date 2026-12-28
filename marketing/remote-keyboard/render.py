#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "playwright"]
# ///
"""Build store stills and films using the golden store panels. Requires Pillow, Playwright, Chrome and FFmpeg."""
from pathlib import Path
import json
import sys
from hashlib import sha256
from tempfile import TemporaryDirectory
import subprocess
from io import BytesIO
from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parent
GOLD = ROOT.parent
sys.path.insert(0, str(GOLD.parent / "scripts"))
from assets import stamp  # noqa: E402
THREE = Path("/tmp/deck-three.min.js")
SOUNDS = ROOT.parents[1] / "video/assets/sfx"
STILLS = ["remote", "keyboard", "shortcut", "scroll", "watch", "aim", "trackpad", "dictation"]
DEMO_FRAMES = {"keyboard": 3.07, "shortcut": 2.4, "aim": 2.08, "trackpad": 1.94, "dictation": 3.32}
# Duration in seconds and local sound cues in milliseconds.
TIMELINE = {
    "aim": (4, [("pop", 1900), ("click", 2670)]),
    "trackpad": (4, [("pop", 1900), ("click", 2670)]),
    "keyboard": (4, [("click", 300)] + [("click-soft", 1000 + round(i*1000/6)) for i in range(13)]),
    "dictation": (4, [("click", 300), ("pop", 950)]),
    "shortcut": (4, [("click", 300), ("click-soft", 1100), ("click", 2150)]),
    "scroll": (3, [("click-soft", 200)]),
    "watch": (5, [("whoosh-short", 1500), ("click", 1760), ("whoosh-short", 3900), ("click", 4160)]),
}
THREE_SHA256 = "170c6789f43217c96b3170f4b42fafe135de7f7cd48497a4218f9757ee1d49fa"


def encode(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *map(str, args)], check=True)


def frame(page, size):
    page.evaluate("document.fonts.ready")
    image = Image.open(BytesIO(page.screenshot())).convert("RGB")
    return image.resize(size, Image.Resampling.LANCZOS)


def prepare_scene(page, scene, apple, height):
    source = GOLD / ("appstore" if apple or scene == "watch" else "play") / "index.html"
    panel = {"remote": 1, "watch": 6}.get(scene, 2)
    page.goto(f"{source.as_uri()}?p={panel}")
    page.add_style_tag(content=f".panel {{height:{height}px}}")
    page.add_style_tag(path=ROOT / "scenes.css")
    capture = "deckhome"
    if scene == "trackpad":
        capture = "deckpad"
    elif scene == "scroll":
        capture = "deckscroll"
    if scene in ("aim", "trackpad"):
        page.evaluate("document.querySelector('.on').append(document.querySelector('.on .cursor'))")
    template = "keyboard" if scene in ("aim", "trackpad", "dictation") else scene
    page.evaluate((ROOT / "scenes.js").read_text(), {
        "scene": template, "apple": apple,
        "capture": (ROOT / "captures" / f"{capture}.png").as_uri(),
    })
    if scene == "watch":
        product = "watch-product.png" if apple else "pixel-watch.png"
        page.locator(".on .watch img").evaluate(
            "async (img, url) => { img.src = url; await img.decode() }",
            (ROOT / "captures" / product).as_uri(),
        )
    else:
        if not apple:
            page.locator(".on .phone").evaluate("n=>n.classList.add('android')")
        page.add_script_tag(path=GOLD / "appstore/rings.js")
    if page.locator(".on h1").evaluate("n=>n.offsetHeight > 480"):
        page.add_style_tag(content=".on h1{font-size:200px}")


def add_motion(page, scene):
    """Animates the scene, with the thumb on the buttons where the app draws them."""
    layout = json.loads((ROOT / "captures/layout.json").read_text())
    page.evaluate((ROOT / "motion.js").read_text(), {"scene": scene, "layout": layout})


def build(browser, folder, size, video_size, tmp):
    apple = folder == "app-store"
    height = 2868 if apple else 2347
    out = ROOT / folder
    out.mkdir(exist_ok=True)
    page = browser.new_page(viewport={"width": 1320, "height": height})
    clips = []
    cues = []
    elapsed = 0
    for scene in dict.fromkeys([*TIMELINE, *STILLS]):
        prepare_scene(page, scene, apple, height)
        if scene == "scroll":
            page.locator(".on .questions").evaluate("n=>n.scrollTop=222")
        if scene in STILLS and scene not in DEMO_FRAMES:
            index = STILLS.index(scene)
            frame(page, size).save(out / f"{index+1:02}-{scene}.png")
        if scene not in TIMELINE:
            continue
        duration, effects = TIMELINE[scene]
        if scene == "watch" and not apple:
            effects = [("whoosh-short", 0)]
        cues.extend((name, elapsed*1000 + ms) for name, ms in effects)
        elapsed += duration
        pattern = str(tmp / f"{folder}-{scene}-%02d.jpg")
        if scene == "watch":
            if apple:
                page.add_script_tag(path=THREE)
                page.evaluate((ROOT / "watch.js").read_text())
            animate = "watchFrame"
        else:
            page.add_style_tag(path=ROOT / "demo.css")
            add_motion(page, scene)
            animate = "phoneFrame"
            if scene in DEMO_FRAMES:
                still_time = DEMO_FRAMES[scene]
                page.evaluate("t=>phoneFrame(t)", still_time)
                index = STILLS.index(scene)
                frame(page, size).save(out / f"{index+1:02}-{scene}.png")
                if apple and scene == "shortcut":
                    phone = Image.open(BytesIO(page.locator(".on .phone img").screenshot())).convert("RGB")
                    phone.save(GOLD.parent / "public/web/shortcut.webp", quality=88, method=6)
        for k in range(duration * 30):
            page.evaluate(f"t=>window.{animate}(t)", k / 30)
            Path(pattern % k).write_bytes(page.screenshot(type="jpeg", quality=95))
        clip = tmp / f"{folder}-{scene}.mp4"
        encode("-framerate", 30, "-i", pattern, "-vf", f"scale={video_size[0]}:{video_size[1]}:flags=lanczos,setsar=1",  # App Store Connect rejects non-square pixels
               "-c:v", "libx264", "-preset", "veryfast", "-crf", 16, "-pix_fmt", "yuv420p", clip)
        clips.append(clip)
    page.close()
    assemble(tmp, clips, cues, elapsed, out / "preview.mp4")


def assemble(tmp, clips, cues, elapsed, target, music=None):
    manifest = tmp / "clips.txt"
    manifest.write_text("".join(f"file '{p}'\n" for p in clips))
    inputs = []
    tracks = []
    for i, (name, delay) in enumerate(cues, 1):
        inputs.extend(["-i", SOUNDS / f"{name}.mp3"])
        tracks.append(f"[{i}:a]adelay={delay}:all=1[a{i}]")
    mix = "".join(f"[a{i}]" for i in range(1, len(cues)+1))
    mastering = "volume=0.4"
    if music:
        inputs.extend(["-i", music])
        tracks.append(f"[{len(cues)+1}:a]volume=2.7[bed]")
        mix += "[bed]"
        mastering = "volume=0.62,alimiter=limit=0.78:level=false:latency=true"
    tracks.append(f"{mix}amix=inputs={len(tracks)}:normalize=0,{mastering},apad[audio]")
    encode("-f", "concat", "-safe", 0, "-i", manifest, *inputs,
           "-filter_complex", ";".join(tracks), "-map", "0:v", "-map", "[audio]",
           "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-ar", 48000, "-ac", 2, "-t", elapsed,
           "-movflags", "+faststart", target)


def render(folder, size, video_size):
    with TemporaryDirectory() as tmp, sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel="chrome", args=["--allow-file-access-from-files","--enable-unsafe-swiftshader"])
        build(browser, folder, size, video_size, Path(tmp))
        browser.close()


def share_image():
    """public/web/og.png: the landing page's opening, laid out for link previews."""
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(channel="chrome", args=["--allow-file-access-from-files"])
        page = browser.new_page(viewport={"width": 1200, "height": 630}, locale="en-US")
        # Served from disk, so the site's root-relative links and language redirect don't apply
        page.goto((GOLD.parent / "index.html").as_uri())
        page.add_style_tag(content="""
            .hero nav, .hero .note { display:none }
            .hero { height:630px; overflow:hidden }
            .hero .wrap { width:auto; max-width:none; margin:0 112px; padding-left:0; padding-right:0 }
            .hero .top { padding-top:28px; padding-bottom:0 }
            .hero .split { display:block; padding:44px 0 0 }
            .hero h1 { font-size:104px }
            .hero .lead { width:400px; font-size:20px; line-height:1.3; margin-top:24px }
            .hero .stage { position:absolute; right:112px; top:50px }
            .hero .phone { --w:250px; margin:0 }
        """)
        page.evaluate("() => { window.dispatchEvent(new Event('resize')); return document.fonts.ready }")
        page.wait_for_timeout(500)
        page.screenshot(path=GOLD.parent / "public/web/og.png")
        browser.close()


def ensure_three():
    if not THREE.exists():
        subprocess.run(["curl", "-fsSL", "https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.min.js",
                        "-o", THREE], check=True)
    if sha256(THREE.read_bytes()).hexdigest() != THREE_SHA256:
        raise ValueError(f"Unexpected Three.js build at {THREE}")


if __name__ == "__main__":
    from concurrent.futures import ThreadPoolExecutor
    ensure_three()
    with ThreadPoolExecutor(3) as pool:
        jobs = [pool.submit(share_image),
                pool.submit(render, "app-store", (1320,2868), (886,1920)),
                pool.submit(render, "google-play", (1080,1920), (1080,1920))]
        for job in jobs:
            job.result()
    stamp("panels")
