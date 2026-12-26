# draws the plate for the UI tests (ios/UITests/PlateTests.swift). Run: python tools/labels/plate.py ios/UITests/Labels/plate.jpg
import sys, random
from PIL import Image, ImageDraw, ImageFilter
random.seed(4); W,H=1200,900
im=Image.new('RGB',(W,H),(150,108,74)); d=ImageDraw.Draw(im)
for y in range(0,H,6): d.line((0,y,W,y+random.randint(-6,6)),fill=(150+random.randint(-10,10),108+random.randint(-8,8),74+random.randint(-8,8)),width=5)
sh=Image.new('L',(W,H),0); ImageDraw.Draw(sh).ellipse((215,80,1005,870),fill=150); im.paste((60,40,26),mask=sh.filter(ImageFilter.GaussianBlur(22)))
d.ellipse((210,60,990,840),fill=(244,242,236)); d.ellipse((275,125,925,775),fill=(252,251,247),outline=(226,222,212),width=5)
for _ in range(2600):
    x,y=random.gauss(450,75),random.gauss(350,65)
    if ((x-450)/150)**2+((y-350)/130)**2<1:
        c=random.randint(228,252); d.ellipse((x-9,y-4,x+9,y+4),fill=(c,c-4,c-18),outline=(214,206,186))
d.ellipse((590,250,850,470),fill=(176,104,48)); d.ellipse((610,262,832,452),fill=(203,133,66))
for i in range(6): d.line((640+i*32,275,620+i*32,440),fill=(98,54,24),width=8)
for _ in range(420):
    x,y=random.gauss(600,95),random.gauss(620,42)
    if ((x-600)/190)**2+((y-620)/88)**2<1:
        r=random.randint(9,19); c=random.choice([(86,142,58),(120,176,76),(62,112,46),(206,58,42),(172,206,130)]); d.ellipse((x-r,y-r*.7,x+r,y+r*.7),fill=c)
im.filter(ImageFilter.GaussianBlur(1.1)).save(sys.argv[1],quality=82)
