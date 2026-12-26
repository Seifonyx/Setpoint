# draws the barcode photos for the UI tests (ios/UITests/CameraTests.swift): a pack with a made-up EAN-13, tilted on a
# table, and the same one lying on its side. Run: python tools/labels/barcode.py ios/UITests/Labels
import os, random, sys
from PIL import Image, ImageDraw, ImageFilter
L = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011']
P = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL']
def ean13(d12):
    code = d12 + str(-sum(int(c) * (3 if i % 2 else 1) for i, c in enumerate(d12)) % 10)
    inv = lambda s: ''.join('10'[int(c)] for c in s)
    left = ''.join(L[int(c)] if p == 'L' else inv(L[int(c)])[::-1] for c, p in zip(code[1:7], P[int(code[0])]))
    return code, '101' + left + '01010' + ''.join(inv(L[int(c)]) for c in code[7:]) + '101'
def photo(code, bars, turn):
    random.seed(7); W, H = 1500, 1100
    table = Image.effect_noise((W, H), 28).convert('RGB').point(lambda v: int(v * 0.75) + 20)
    pack = Image.new('RGB', (900, 620), (196, 62, 48)); d = ImageDraw.Draw(pack)
    d.rectangle((130, 150, 770, 500), fill=(250, 250, 248))
    for i, b in enumerate(bars):
        if b == '1': d.rectangle((165 + i * 6, 180, 170 + i * 6, 430), fill=(20, 20, 20))
    for i, c in enumerate(code): d.text((180 + i * 42, 445), c, fill=(20, 20, 20), font_size=34)
    pack = pack.convert('RGBA').rotate(turn, expand=True, resample=Image.BICUBIC)
    table.paste(pack, ((W - pack.width) // 2, (H - pack.height) // 2), pack)
    return table.filter(ImageFilter.GaussianBlur(1))
code, bars = ean13('622999900017')
print(code)
photo(code, bars, 9).save(os.path.join(sys.argv[1], 'barcode.jpg'), quality=82)
photo(code, bars, 90).save(os.path.join(sys.argv[1], 'barcode-side.jpg'), quality=82)
