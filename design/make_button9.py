import math, os
from PIL import Image, ImageDraw, ImageFont

ROOT = "/home/user/Doubao/chats/38459619828366594/VideoPlayer/design"
ASSETS = os.path.join(ROOT, "assets")
os.makedirs(ASSETS, exist_ok=True)
CJK_BOLD = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
CJK_REG = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
DIGIT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
W = (255, 255, 255, 255)

def halo(N, span, r_ratio, cy_ratio, stroke, num, num_y, forward,
         head=0.55, head_w=0.62):
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy, r = N / 2, N * cy_ratio, N * r_ratio
    a0, a1 = 270 - span / 2, 270 + span / 2
    d.arc([cx - r, cy - r, cx + r, cy + r], a0, a1, fill=W, width=max(1, int(N * stroke)))
    a = math.radians(a1)
    end = (cx + r * math.cos(a), cy + r * math.sin(a))
    t = (-math.sin(a), math.cos(a))
    L, w = r * head, r * head * head_w
    p = (t[1], -t[0])
    tip = (end[0] + t[0] * L * 0.2, end[1] + t[1] * L * 0.2)
    b = (end[0] - t[0] * L * 0.8, end[1] - t[1] * L * 0.8)
    d.polygon([tip, (b[0] + p[0] * w, b[1] + p[1] * w), (b[0] - p[0] * w, b[1] - p[1] * w)], fill=W)

    if not forward:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(DIGIT, int(N * num))
    d.text((cx, N * num_y), "5", font=f, fill=W, anchor="mm")
    return img.resize((320, 320), Image.LANCZOS)

VARIANTS = [
    ("9A", "弧 140°", "原方案收紧：弧更厚、数字更大、间距更匀", dict(span=140, r_ratio=0.355, cy_ratio=0.455, stroke=0.068, num=0.36, num_y=0.685)),
    ("9B", "弧 165°", "弧包得更满，像一圈盖子；数字略小，整体更稳", dict(span=165, r_ratio=0.35, cy_ratio=0.47, stroke=0.066, num=0.33, num_y=0.70)),
    ("9C", "弧 118°", "开口最大，箭头更突出；数字最大，最醒目", dict(span=118, r_ratio=0.36, cy_ratio=0.44, stroke=0.072, num=0.40, num_y=0.675)),
]

def build():
    out = []
    for code, span_txt, desc, kw in VARIANTS:
        back = halo(1280, forward=False, **kw)
        fwd = halo(1280, forward=True, **kw)
        back.save(os.path.join(ASSETS, f"style{code}-back.png"))
        fwd.save(os.path.join(ASSETS, f"style{code}-forward.png"))
        out.append((code, span_txt, desc, back, fwd))
    return out

def sheet(items, path):
    Wd, H = 1100, 880
    img = Image.new("RGB", (Wd, H), (10, 10, 12))
    d = ImageDraw.Draw(img)
    d.text((60, 48), "第 9 款 · 重画", font=ImageFont.truetype(CJK_BOLD, 46), fill=(255, 255, 255))
    d.text((60, 116), "同一方向的三档比例，挑一个（9A / 9B / 9C）", font=ImageFont.truetype(CJK_REG, 24), fill=(142, 142, 147))

    for i, (code, span_txt, desc, back, fwd) in enumerate(items):
        y = 190 + i * 220
        d.rounded_rectangle([60, y, 1040, y + 186], radius=20, fill=(20, 20, 24))
        d.text((90, y + 30), code, font=ImageFont.truetype(DIGIT, 36), fill=(10, 132, 255))
        d.text((90, y + 88), span_txt, font=ImageFont.truetype(CJK_BOLD, 24), fill=(255, 255, 255))
        d.text((90, y + 130), desc, font=ImageFont.truetype(CJK_REG, 19), fill=(142, 142, 147))

        big = 140
        img.paste(back.resize((big, big), Image.LANCZOS), (430, y + 22), back.resize((big, big), Image.LANCZOS))
        img.paste(fwd.resize((big, big), Image.LANCZOS), (600, y + 22), fwd.resize((big, big), Image.LANCZOS))
        d.text((430 + big / 2, y + 178), "快退", font=ImageFont.truetype(CJK_REG, 18), fill=(142, 142, 147), anchor="mm")
        d.text((600 + big / 2, y + 178), "快进", font=ImageFont.truetype(CJK_REG, 18), fill=(142, 142, 147), anchor="mm")

        img.paste(back.resize((52, 52), Image.LANCZOS), (800, y + 56), back.resize((52, 52), Image.LANCZOS))
        img.paste(fwd.resize((52, 52), Image.LANCZOS), (866, y + 56), fwd.resize((52, 52), Image.LANCZOS))
        d.text((859, y + 132), "26pt 实际大小", font=ImageFont.truetype(CJK_REG, 18), fill=(110, 110, 116), anchor="mm")
    img.save(path)
    print("saved", path)

def context(items, path):
    Wd, H = 1100, 720
    img = Image.new("RGB", (Wd, H), (8, 8, 10))
    d = ImageDraw.Draw(img)
    d.text((60, 44), "控制条上的实际效果", font=ImageFont.truetype(CJK_BOLD, 38), fill=(255, 255, 255))
    d.text((60, 104), "50pt 点击区，图标 26pt", font=ImageFont.truetype(CJK_REG, 20), fill=(142, 142, 147))
    for i, (code, span_txt, desc, back, fwd) in enumerate(items):
        y = 180 + i * 170
        d.text((60, y + 18), code, font=ImageFont.truetype(DIGIT, 30), fill=(10, 132, 255))
        cx = 600
        img.paste(back.resize((42, 42), Image.LANCZOS), (cx - 75, y + 2), back.resize((42, 42), Image.LANCZOS))
        img.paste(fwd.resize((42, 42), Image.LANCZOS), (cx + 33, y + 2), fwd.resize((42, 42), Image.LANCZOS))
        r = 31
        d.ellipse([cx - r, y + 43 - r, cx + r, y + 43 + r], fill=(255, 255, 255))
        d.polygon([(cx - 8, y + 30), (cx - 8, y + 56), (cx + 15, y + 43)], fill=(10, 10, 12))
    img.save(path)
    print("saved", path)

if __name__ == "__main__":
    items = build()
    sheet(items, os.path.join(ROOT, "第9款-重画.png"))
    context(items, os.path.join(ROOT, "第9款-控制条.png"))
