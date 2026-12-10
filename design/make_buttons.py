import math, os
from PIL import Image, ImageDraw, ImageFont

ROOT = "/home/user/Doubao/chats/38459619828366594/VideoPlayer/design"
ASSETS = os.path.join(ROOT, "assets")
os.makedirs(ASSETS, exist_ok=True)

CJK_BOLD = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
CJK_REG = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
DIGIT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

def font(path, size, index=0):
    return ImageFont.truetype(path, size=size, index=index)

def arrow_layer(N, r, stroke, color, head_ratio=0.52, head_width=0.62, gap_a=250, gap_b=300):
    """画一个「逆时针」观感的圆环箭头：开口在上，头在左上。"""
    layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = cy = N / 2
    box = [cx - r, cy - r, cx + r, cy + r]
    d.arc(box, gap_b, gap_a + 360, fill=color, width=max(1, int(round(stroke))))

    end_a = math.radians(gap_a + 360)
    end = (cx + r * math.cos(end_a), cy + r * math.sin(end_a))
    t = (-math.sin(end_a), math.cos(end_a))
    L = r * head_ratio
    w = L * head_width
    tip = (end[0] + t[0] * L * 0.18, end[1] + t[1] * L * 0.18)
    base_p = (end[0] - t[0] * L * 0.82, end[1] - t[1] * L * 0.82)
    perp = (t[1], -t[0])
    d.polygon([tip,
               (base_p[0] + perp[0] * w, base_p[1] + perp[1] * w),
               (base_p[0] - perp[0] * w, base_p[1] - perp[1] * w)],
              fill=color)
    return layer

def make_icon(S, style, forward):
    k = 4
    N = S * k
    img = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = N / 2
    white = (255, 255, 255, 255)
    dark = (10, 10, 12, 255)

    if style == "ring":
        img.alpha_composite(arrow_layer(N, N * 0.335, N * 0.072, white))
        num_size = N * 0.32
        num_color = white
        num_y = cy
    elif style == "bold":
        img.alpha_composite(arrow_layer(N, N * 0.335, N * 0.098, white, head_ratio=0.50, gap_a=245, gap_b=315))
        num_size = N * 0.315
        num_color = white
        num_y = cy
    elif style == "solid":
        r = N * 0.335
        d.ellipse([cx - r - N * 0.045, cy - r - N * 0.045, cx + r + N * 0.045, cy + r + N * 0.045], fill=white)
        img.alpha_composite(arrow_layer(N, r, N * 0.064, dark, head_ratio=0.50, head_width=0.54, gap_a=220, gap_b=320))
        num_size = N * 0.30
        num_color = dark
        num_y = cy
    elif style == "double":
        w = N * 0.15
        h = N * 0.26
        gap = N * 0.085
        for dx in (gap / 2 + w / 2, -gap / 2 - w / 2):
            x = cx + dx
            d.polygon([(x + w / 2, cy - h / 2 - N * 0.08),
                       (x + w / 2, cy + h / 2 - N * 0.08),
                       (x - w / 2, cy - N * 0.08)], fill=white)
        num_size = N * 0.30
        num_color = white
        num_y = cy + N * 0.21
    elif style == "key":
        pad = N * 0.055
        d.rounded_rectangle([pad, pad, N - pad, N - pad], radius=N * 0.23,
                            fill=(255, 255, 255, 26), outline=(255, 255, 255, 52),
                            width=max(1, int(N * 0.011)))
        img.alpha_composite(arrow_layer(N, N * 0.175, N * 0.050, white, head_ratio=0.62, gap_a=235, gap_b=315),
                            dest=(0, -int(N * 0.06)))
        num_size = N * 0.26
        num_color = white
        num_y = cy + N * 0.205
    else:
        raise ValueError(style)

    if forward:
        img = img.transpose(Image.FLIP_LEFT_RIGHT)

    d = ImageDraw.Draw(img)
    f = font(DIGIT_BOLD, int(num_size))
    d.text((cx, num_y + N * 0.008), "5", font=f, fill=num_color, anchor="mm")
    return img.resize((S, S), Image.LANCZOS)

STYLES = [
    ("01", "系统同款", "细圆环 + 数字居中，和 Apple 的 10/15 秒图标同一套观感", "ring"),
    ("02", "加粗强调", "环更粗、数字更大，26pt 下更清楚，但比系统图标重", "bold"),
    ("03", "实心圆底", "白底镂空箭头，对比最强，像视频浮层上的按钮", "solid"),
    ("04", "双三角", "传统 ◀◀ 快退，数字放在下方，一眼看出是跳转", "double"),
    ("05", "键帽", "半透明圆角底，箭头和数字上下排，像实体按键", "key"),
]

def build(S=320):
    out = []
    for code, name, desc, style in STYLES:
        back = make_icon(S, style, False)
        forward = make_icon(S, style, True)
        back.save(os.path.join(ASSETS, f"style{code}-back.png"))
        forward.save(os.path.join(ASSETS, f"style{code}-forward.png"))
        out.append((code, name, desc, back, forward))
    return out

def sheet(icons, path):
    W, H = 1500, 1990
    img = Image.new("RGB", (W, H), (10, 10, 12))
    d = ImageDraw.Draw(img)
    d.text((80, 66), "快退 / 快进按钮 · 5 款", font=font(CJK_BOLD, 54), fill=(255, 255, 255))
    d.text((80, 146), "编号 1–5，选一个我照它做。右侧小图是 26pt 实际大小。", font=font(CJK_REG, 26), fill=(142, 142, 147))

    for i, (code, name, desc, back, forward) in enumerate(icons):
        y = 230 + i * 330
        d.rounded_rectangle([80, y, 1420, y + 280], radius=24, fill=(20, 20, 24))
        d.text((120, y + 42), code, font=font(DIGIT_BOLD, 44), fill=(10, 132, 255))
        d.text((120, y + 112), name, font=font(CJK_BOLD, 30), fill=(255, 255, 255))
        d.text((120, y + 158), desc, font=font(CJK_REG, 22), fill=(142, 142, 147))

        big = 168
        back_big = back.resize((big, big), Image.LANCZOS)
        forward_big = forward.resize((big, big), Image.LANCZOS)
        img.paste(back_big, (700, y + 56), back_big)
        img.paste(forward_big, (900, y + 56), forward_big)
        d.text((700 + big / 2, y + 238), "快退", font=font(CJK_REG, 20), fill=(142, 142, 147), anchor="mm")
        d.text((900 + big / 2, y + 238), "快进", font=font(CJK_REG, 20), fill=(142, 142, 147), anchor="mm")

        small = 52
        b2 = back.resize((small, small), Image.LANCZOS)
        f2 = forward.resize((small, small), Image.LANCZOS)
        img.paste(b2, (1180, y + 92), b2)
        img.paste(f2, (1252, y + 92), f2)
        d.text((1242, y + 170), "26pt 实际大小", font=font(CJK_REG, 20), fill=(110, 110, 116), anchor="mm")

    img.save(path)
    print("saved", path)

def context_sheet(icons, path):
    W, H = 1100, 820
    img = Image.new("RGB", (W, H), (8, 8, 10))
    d = ImageDraw.Draw(img)
    d.text((60, 46), "放在控制条上的实际效果", font=font(CJK_BOLD, 40), fill=(255, 255, 255))
    d.text((60, 108), "50pt 点击区，图标 26pt，中间是播放键", font=font(CJK_REG, 22), fill=(142, 142, 147))

    for i, (code, name, desc, back, forward) in enumerate(icons):
        y = 180 + i * 122
        d.text((60, y + 22), code, font=font(DIGIT_BOLD, 30), fill=(10, 132, 255))
        d.text((122, y + 24), name, font=font(CJK_REG, 24), fill=(200, 200, 205))

        cx = 640
        b = back.resize((42, 42), Image.LANCZOS)
        f = forward.resize((42, 42), Image.LANCZOS)
        img.paste(b, (cx - 54 - 21, y + 10), b)
        img.paste(f, (cx + 54 - 21, y + 10), f)

        # 播放键
        r = 31
        d.ellipse([cx - r, y + 51 - r, cx + r, y + 51 + r], fill=(255, 255, 255))
        d.polygon([(cx - 8, y + 38), (cx - 8, y + 64), (cx + 15, y + 51)], fill=(10, 10, 12))

    img.save(path)
    print("saved", path)

if __name__ == "__main__":
    icons = build()
    sheet(icons, os.path.join(ROOT, "快进退按钮-5款.png"))
    context_sheet(icons, os.path.join(ROOT, "快进退按钮-控制条效果.png"))
