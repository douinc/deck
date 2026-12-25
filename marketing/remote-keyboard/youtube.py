#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow", "playwright", "numpy", "qrcode"]
# ///
"""Render the landscape film with the store assets and an original 120 BPM score.
Requires the render.py dependencies plus NumPy and qrcode.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
import wave
import qrcode

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

from render import ROOT, GOLD, THREE, TIMELINE, prepare_scene, ensure_three, add_motion, assemble, encode, stamp


def score(path, duration):
    rate = 48000
    track = np.zeros((duration * rate, 2))
    random = np.random.default_rng(26)

    def note(at, pitch, length, volume, pan=0, voice="bell"):
        start = round(at * rate)
        section = track[start:start + round(rate * length)]
        t = np.arange(len(section)) / rate
        phase = 2*np.pi * 440 * 2**((pitch-69)/12) * t
        if voice == "kick":
            sound = np.sin(2*np.pi*(51*t + 2.4*(1-np.exp(-38*t))))
        elif voice == "hat":
            sound = np.diff(random.normal(size=len(t)+1))
        elif voice == "bass":
            sound = np.sin(phase) + .23*np.sin(phase*2)
        else:
            sound = np.sin(phase + .45*np.sin(phase*2)*np.exp(-9*t)) + .15*np.sin(phase*3)
        envelope = (1-np.exp(-600*t))*np.exp(-5*t/length)
        section += (sound*volume*envelope)[:,None] * np.array([1-pan,1+pan])

    harmony = [(38,57,61,64,66), (45,56,59,61,64), (42,57,61,64,68), (40,56,59,62,66)]
    for bar in range(duration//2):
        start = bar * 2
        root, *chord = harmony[bar%4] if bar<14 else harmony[0]
        for pitch in chord:
            note(start,pitch,2.3,.045)
        if bar == duration//2 - 1:
            break
        note(start,root,1.15,.26,voice="bass")
        note(start+.86,root+12,.53,.13,voice="bass")
        note(start+1.5,root,.65,.16,voice="bass")
        for beat in (0,1,1.75):
            note(start+beat,0,.42,.36,voice="kick")
        for beat in (.5,1.5):
            note(start+beat,0,.17,.075,voice="hat")
            note(start+beat,52,.13,.12)
        if 11 <= bar < 14:
            continue
        for i in range(8):
            note(start+.25*i,0,.07,.015 if i%2==0 else .035,.2,voice="hat")
        for i, delay in enumerate((.25,.625,1.25,1.625)):
            pitch = chord[(i+bar//2)%4]+12
            note(start+delay,pitch,.62,.078,(-1)**i*.28)
            note(start+delay+.375,pitch,.52,.02,(-1)**(i+1)*.42)
    track[-rate:] *= np.linspace(1,0,rate)[:,None]
    with wave.open(str(path),'wb') as output:
        output.setparams((2,2,rate,0,'NONE','NONE'))
        output.writeframes((np.tanh(track)*32767).astype('<i2').tobytes())


def end_card(page, tmp):
    # Encode the actual download destinations used in the landing page.
    page.goto((GOLD.parent/'index.html').as_uri())
    stores = page.locator('.hero .stores a').evaluate_all(
        "links => links.map(a => ({href:a.href, badge:a.querySelector('img').src}))")
    if len(stores) != 2:
        raise ValueError('Expected both store links in the hero')
    for index, store in enumerate(stores):
        path = tmp / f'store-{index}.png'
        code = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_Q, box_size=8)
        code.add_data(store['href'])
        code.make_image().save(path)
        store['qr'] = path.as_uri()
    return stores


def setup(page, scene, stores):
    apple = scene not in ('trackpad','dictation','scroll')
    prepare_scene(page, 'remote' if scene == 'end' else scene, apple, 1080)
    page.add_style_tag(path=ROOT/'demo.css')
    page.add_style_tag(path=ROOT/'youtube.css')
    if scene == 'watch':
        page.add_script_tag(path=THREE)
        page.evaluate((ROOT/'watch.js').read_text())
    elif scene != 'end':
        add_motion(page, scene)
    page.evaluate((ROOT/'youtube.js').read_text(), {
        'scene': scene, 'stores': stores, 'logo': (GOLD/'appstore/captures/logo.png').as_uri()
    })


def film(tmp):
    shots = {**TIMELINE, 'end': (8, [('whoosh-short',0)])}
    cues, clips = [], []
    elapsed = 0
    with sync_playwright() as pw:
        browser = pw.chromium.launch(channel='chrome', args=['--allow-file-access-from-files','--enable-unsafe-swiftshader'])
        page = browser.new_page(viewport={'width':1920,'height':1080})
        stores = end_card(page, tmp)
        for scene,(duration,sounds) in shots.items():
            setup(page,scene,stores)
            cues.extend((name,elapsed*1000+ms) for name,ms in sounds)
            elapsed += duration
            for k in range(duration*30):
                page.evaluate('t=>filmFrame(t)',k/30)
                (tmp/f'{scene}-{k:03}.jpg').write_bytes(page.screenshot(type='jpeg',quality=97))
            clip = tmp/f'{scene}.mp4'
            encode('-framerate',30,'-i',tmp/f'{scene}-%03d.jpg','-c:v','libx264','-crf',15,
                   '-preset','fast','-vf','scale=in_range=full:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709',
                   '-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',
                   '-color_range','tv','-pix_fmt','yuv420p','-g',60,clip)
            clips.append(clip)
        browser.close()
    score(tmp/'score.wav',elapsed)
    assemble(tmp,clips,cues,elapsed,ROOT/'Deck-YouTube.mp4',tmp/'score.wav')


if __name__ == '__main__':
    ensure_three()
    with TemporaryDirectory() as directory:
        film(Path(directory))
    # The landing page's poster: the cursor snapping, from the first scene
    with TemporaryDirectory() as directory:
        still = Path(directory)/'poster.png'
        encode('-ss',2.1,'-i',ROOT/'Deck-YouTube.mp4','-frames:v',1,still)
        Image.open(still).convert('RGB').resize((1280,720),Image.Resampling.LANCZOS).save(
            GOLD.parent/'public/web/remote-poster.webp',quality=86,method=6)
    stamp('film')
