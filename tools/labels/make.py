"""Nutrition labels as photos, for the iPhone's label reading test (ios/UITests/LabelTests.swift).

Each label is a page drawn by Edge or Chrome, then made to look photographed: tilted, seen from an angle, unevenly lit,
blurred, noisy, small in the picture or lying on its side. The numbers are made up; the layouts are the real ones.
Run: python tools/labels/make.py   (needs Pillow, and Edge or Chrome; writes ios/UITests/Labels/*.jpg)
"""
import os, random, subprocess, sys, tempfile, time
from PIL import Image, ImageFilter, ImageEnhance, ImageDraw, ImageChops

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
OUT = os.path.join(ROOT, 'ios', 'UITests', 'Labels')
BROWSER = next(p for p in [r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe', r'C:\Program Files\Google\Chrome\Application\chrome.exe', '/usr/bin/google-chrome', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'] if os.path.exists(p))

US_CSS = 'body{margin:0;background:#fff;font-family:Arial}.b{width:560px;margin:24px;border:3px solid #000;padding:10px;font-size:27px}h1{font-size:64px;margin:0;font-weight:900}.r{display:flex;justify-content:space-between;border-top:2px solid #000;padding:4px 0}.i{padding-left:28px}.t{border-top:16px solid #000}.k{display:flex;justify-content:space-between;align-items:flex-end;font-weight:900;font-size:44px}.k b{font-size:62px;line-height:1}small{font-size:19px;line-height:1.2;display:block;border-top:10px solid #000;padding-top:6px}'
def us(serv, g, kcal, rows, foot=True):
    h = f'<div class=b><h1>Nutrition Facts</h1><div class=r>8 servings per container</div><div style="display:flex;justify-content:space-between;font-weight:900"><span>Serving size</span><span>{serv} ({g}g)</span></div><div class=t style="font-size:20px;font-weight:700">Amount per serving</div><div class=k><span>Calories</span><b>{kcal}</b></div><div class=r style="border-top:8px solid #000;justify-content:flex-end;font-size:20px;font-weight:700">% Daily Value*</div>'
    for ind, name, amt, dv in rows: h += f'<div class="r {"i" if ind else ""}"><span>{"<b>"+name+"</b>" if not ind else name} {amt}</span><b>{dv}</b></div>'
    if foot: h += '<small>* The % Daily Value (DV) tells you how much a nutrient in a serving of food contributes to a daily diet. 2,000 calories a day is used for general nutrition advice.</small>'
    return US_CSS, h + '</div>'
EU_CSS = 'body{margin:0;background:%s;color:%s;font-family:%s}table{margin:26px;border-collapse:collapse;font-size:26px}td,th{border:1.5px solid;padding:7px 14px;text-align:right}td:first-child,th:first-child{text-align:left}.i td:first-child{padding-left:32px}'
def table(rows, bg='#fff', fg='#111', font='Arial', rtl=False):
    h = f'<table dir={"rtl" if rtl else "ltr"}>'
    for i, r in enumerate(rows):
        ind = r[0].startswith('>'); r = [r[0].lstrip('>')] + list(r[1:]); tag = 'th' if i == 0 else 'td'
        h += f'<tr class="{"i" if ind else ""}">' + ''.join(f'<{tag}>{c}</{tag}>' for c in r) + '</tr>'
    return EU_CSS % (bg, fg, font), h + '</table>'

US = us('2/3 cup', 55, 230, [(0, 'Total Fat', '8g', '10%'), (1, 'Saturated Fat', '1g', '5%'), (1, 'Trans Fat', '0g', ''), (0, 'Cholesterol', '0mg', '0%'), (0, 'Sodium', '160mg', '7%'), (0, 'Total Carbohydrate', '37g', '13%'), (1, 'Dietary Fiber', '4g', '14%'), (1, 'Total Sugars', '12g', ''), (0, 'Protein', '3g', ''), (0, 'Calcium', '260mg', '20%'), (0, 'Iron', '8mg', '45%')])
BAR = us('1 bar', 60, 210, [(0, 'Total Fat', '7g', '9%'), (1, 'Saturated Fat', '2.5g', '13%'), (0, 'Sodium', '190mg', '8%'), (0, 'Total Carbohydrate', '22g', '8%'), (1, 'Dietary Fiber', '5g', '18%'), (1, 'Total Sugars', '3g', ''), (0, 'Protein', '20g', '')], False)
EU_ROWS = [('Typical values', 'Per 100g', 'Per 30g serving', '%RI*'), ('Energy', '2190kJ', '657kJ', '8%'), ('', '525kcal', '158kcal', '8%'), ('Fat', '29.5g', '8.9g', '13%'), ('>of which saturates', '14.2g', '4.3g', '22%'), ('Carbohydrate', '57.0g', '17.1g', '7%'), ('>of which sugars', '48.0g', '14.4g', '16%'), ('Fibre', '2.1g', '0.6g', ''), ('Protein', '6.6g', '2.0g', '4%'), ('Salt', '0.25g', '0.08g', '1%')]
EU = table(EU_ROWS)
DARK = table(EU_ROWS, '#5b1f2b', '#f7ead2', 'Georgia')
PER100 = table([('Average nutritional values', 'per 100 g'), ('Energy', '1046 kJ / 250 kcal'), ('Fat', '10 g'), ('>of which saturated', '3,5 g'), ('Carbohydrates', '32 g'), ('>of which sugars', '1,2 g'), ('Protein', '8 g'), ('Salt', '1,1 g')], '#f3efe2', '#23407a', 'Verdana')
DRINK = table([('Nutrition', 'per 100ml'), ('Energy', '180kJ/42kcal'), ('Fat', '0g'), ('Carbohydrate', '10.6g'), ('>of which sugars', '10.6g'), ('Protein', '0g'), ('Salt', '0g')], '#c8102e', '#fff')
BOTH = table([('Nutrition Facts', 'Serving Size 25 g', 'القيمة الغذائية'), ('Calories', '130 kcal', 'السعرات الحرارية'), ('Total Fat', '7 g', 'إجمالي الدهون'), ('Saturated Fat', '3 g', 'دهون مشبعة'), ('Trans Fat', '0 g', 'دهون متحولة'), ('Sodium', '170 mg', 'صوديوم'), ('Total Carbohydrate', '15 g', 'إجمالي الكربوهيدرات'), ('Sugars', '1 g', 'سكريات'), ('Protein', '2 g', 'بروتين')])
AR = table([('العناصر الغذائية', 'لكل 100 جم'), ('الطاقة', '450 سعر حراري'), ('بروتين', '7.5 جم'), ('كربوهيدرات', '60 جم'), ('سكريات', '12 جم'), ('دهون كلية', '20 جم'), ('دهون مشبعة', '9 جم'), ('ألياف غذائية', '3 جم'), ('صوديوم', '320 مجم')], font='Tahoma', rtl=True)

def draw(css, html):
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
        p, png = os.path.join(d, 'l.html'), os.path.join(d, 'l.png')
        open(p, 'w', encoding='utf-8').write(f'<!doctype html><meta charset=utf-8><style>{css}</style>{html}')
        subprocess.run([BROWSER, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--force-device-scale-factor=2', '--window-size=900,1100', '--user-data-dir=' + os.path.join(d, 'p'), '--no-first-run', f'--screenshot={png}', 'file:///' + p.replace('\\', '/')], check=True, capture_output=True, timeout=90)
        for _ in range(60): # Edge can hand the work to another process and return first
            if os.path.exists(png) and os.path.getsize(png): break
            time.sleep(.5)
        time.sleep(.3); im = Image.open(png).convert('RGB'); im.load()
    # cut to what's drawn
    bg = Image.new('RGB', im.size, im.getpixel((2, 2)))
    x0, y0, x1, y1 = ImageChops.difference(im, bg).getbbox()
    return im.crop((max(0, x0 - 40), max(0, y0 - 40), min(im.width, x1 + 40), min(im.height, y1 + 40)))

def solve(a, b): # small linear system, for the perspective
    n = len(b); m = [r[:] + [v] for r, v in zip(a, b)]
    for i in range(n):
        p = max(range(i, n), key=lambda r: abs(m[r][i])); m[i], m[p] = m[p], m[i]
        for r in range(n):
            if r != i:
                f = m[r][i] / m[i][i]; m[r] = [x - f * y for x, y in zip(m[r], m[i])]
    return [m[i][n] / m[i][i] for i in range(n)]

def photo(im, size=(1512, 2016), fill=0.86, tilt=0, lean=0, blur=0, noise=0, light=1.0, shade=False, glare=False, turn=0, seed=1):
    rnd = random.Random(seed); W, H = size
    k = fill * min(W / im.width, H / im.height); w, h = im.width * k, im.height * k
    im = im.resize((int(w), int(h)), Image.LANCZOS)
    layer, mask = Image.new('RGB', size), Image.new('L', size)
    at = (int((W - w) / 2), int((H - h) / 2)); layer.paste(im, at); mask.paste(255, (at[0], at[1], at[0] + im.width, at[1] + im.height))
    if lean:
        d = lean * W; src = [(0, 0), (W, 0), (W, H), (0, H)]; dst = [(d, d * .4), (W, 0), (W - d * .3, H), (0, H - d)]
        A, B = [], []
        for (X, Y), (x, y) in zip(dst, src):
            A += [[X, Y, 1, 0, 0, 0, -x * X, -x * Y], [0, 0, 0, X, Y, 1, -y * X, -y * Y]]; B += [x, y]
        c = solve(A, B); layer, mask = (i.transform(size, Image.PERSPECTIVE, c, Image.BICUBIC) for i in (layer, mask))
    if tilt: layer, mask = (i.rotate(tilt, Image.BICUBIC) for i in (layer, mask))
    table = Image.effect_noise((W // 6, H // 6), 40).resize(size, Image.BICUBIC); table = Image.merge('RGB', [table.point(lambda v, m=m: int(v * m)) for m in (.72, .55, .42)])
    out = Image.composite(layer, table, mask)
    if shade or glare:
        g = Image.new('L', size, 0); dr = ImageDraw.Draw(g)
        if shade: dr.polygon([(0, 0), (W * .6, 0), (W * .25, H), (0, H)], fill=110)
        if glare: dr.ellipse([W * .55, H * .1, W * 1.05, H * .42], fill=120)
        g = g.filter(ImageFilter.GaussianBlur(W * .07)); out = Image.composite(Image.new('RGB', size, (255, 255, 255) if glare else (0, 0, 0)), out, g)
    out = ImageEnhance.Brightness(out).enhance(light)
    if blur: out = out.filter(ImageFilter.GaussianBlur(blur))
    if noise: out = Image.blend(out, Image.merge('RGB', [Image.effect_noise(size, 90) for _ in range(3)]), noise)
    return out.rotate(turn, expand=True) if turn else out

MADE = [
    ('us-straight', US, dict()), ('us-angle', US, dict(tilt=7, lean=.07, shade=True, noise=.05)), ('bar-dim', BAR, dict(tilt=-4, light=.5, noise=.09, blur=1.0)),
    ('eu-table', EU, dict(tilt=-3, lean=.04)), ('eu-dark-pack', DARK, dict(tilt=5, glare=True, noise=.05)), ('per100-far', PER100, dict(fill=.42, tilt=3, blur=.7, noise=.05)),
    ('drink-red', DRINK, dict(tilt=-6, lean=.05)), ('english-arabic', BOTH, dict(tilt=2, shade=True)), ('arabic', AR, dict(tilt=-2)), ('eu-sideways', EU, dict(turn=90)),
]
os.makedirs(OUT, exist_ok=True); cache = {}
photo(Image.new('RGB', (900, 500), '#e8e2d4'), size=(900, 1200), tilt=4).save(os.path.join(OUT, 'label-none.jpg'), quality=60) # a photo with no label
for i, (name, page, how) in enumerate(MADE):
    if len(sys.argv) > 1 and name not in sys.argv[1:]: continue
    key = page[1]; cache[key] = cache.get(key) or draw(*page)
    f = os.path.join(OUT, f'label-{name}.jpg'); photo(cache[key], seed=i, **how).save(f, quality=72, optimize=True); print(name, os.path.getsize(f) // 1024, 'KB')
