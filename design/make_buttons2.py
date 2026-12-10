import math, os
from PIL import Image, ImageDraw, ImageFont, ImageChops

ROOT = "/home/user/Doubao/chats/38459619828366594/VideoPlayer/design"
ASSETS = os.path.join(ROOT, "assets")
os.makedirs(ASSETS, exist_ok=True)

CJK_BOLD = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
CJK_REG = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
DIGIT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

def font(path, size):
    return ImageFont.truetype(path, size=size)

WHITE = (255, 255, 255, 255)
DARK = (10, 10, 12, 255)

def arc_head_layer(N, r, stroke, color, gap_a=250, gap_b=300, head=0.52, head_w=0.62, draw_head=True):
    layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = cy = N / 2
    d.arc([cx - r, cy - r, cx + r, cy + r], gap_b, gap_a + 360, fill=color, width=max(1, int(round(stroke))))
    if draw_head:
        a = math.radians(gap_a + 360)
        end = (cx + r * math.cos(a), cy + r * math.sin(a))
        t = (-math.sin(a), math.cos(a))
        L = r * head
        w = L * head_w
        tip = (end[0] + t[0] * L * 0.18, end[1] + t[1] * L * 0.18)
        base = (end[0] - t[0] * L * 0.82, end[1] - t[1] * L * 0.82)
        p = (t[1], -t[0])
        d.polygon([tip, (base[0] + p[0] * w, base[1] + p[1] * w), (base[0] - p[0] * w, base[1] - p[1] * w)], fill=color)
    return layer

def mirror(img):
    return img.transpose(Image.FLIP_LEFT_RIGHT)

def make_icon(S, style, forward):
    k = 4
    N = S * k
    cx = cy = N / 2
    base = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(base)
    dir_layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dir_layer)
    num_x, num_y, num_size, num_color = cx, cy, N * 0.30, WHITE

    if style == "knock":
        # 06 实心三角，数字镂空
        tri = Image.new("L", (N, N), 0)
        dt = ImageDraw.Draw(tri)
        dt.polygon([(0.10 * N, cy), (0.87 * N, 0.09 * N), (0.87 * N, 0.91 * N)], fill=255)
        if forward:
            tri = mirror(tri)
            num_x = 0.40 * N
        else:
            num_x = 0.60 * N
        txt = Image.new("L", (N, N), 0)
        ImageDraw.Draw(txt).text((num_x, cy + 0.01 * N), "5", font=font(DIGIT_BOLD, int(N * 0.34)), fill=255, anchor="mm")
        mask = ImageChops.subtract(tri, txt)
        out = Image.new("RGBA", (N, N), (0, 0, 0, 0))
        out.putalpha(mask)
        white = Image.new("RGBA", (N, N), WHITE)
        white.putalpha(mask)
        return white.resize((S, S), Image.LANCZOS)

    if style == "bigfive":
        dd.polygon([(0.10 * N, cy), (0.30 * N, cy - 0.20 * N), (0.30 * N, cy + 0.20 * N)], fill=WHITE)
        if forward:
            dir_layer = mirror(dir_layer)
        base.alpha_composite(dir_layer)
        num_x = 0.60 * N if not forward else 0.40 * N
        num_size = N * 0.46
    elif style == "pill":
        d.rounded_rectangle([0.03 * N, 0.255 * N, 0.97 * N, 0.745 * N], radius=0.245 * N,
                            outline=WHITE, width=int(N * 0.048))
        dd.polygon([(0.16 * N, cy), (0.32 * N, cy - 0.115 * N), (0.32 * N, cy + 0.115 * N)], fill=WHITE)
        if forward:
            dir_layer = mirror(dir_layer)
        base.alpha_composite(dir_layer)
        num_x = 0.635 * N if not forward else 0.365 * N
        num_size = N * 0.30
    elif style == "halo":
        # 上方一段弧 + 箭头，数字在弧下；先画「快进」朝向，快退再镜像
        r = N * 0.355
        d.arc([cx - r, cy - r, cx + r, cy + r], 200, 340, fill=WHITE, width=int(N * 0.062))
        a = math.radians(340)
        end = (cx + r * math.cos(a), cy + r * math.sin(a))
        t = (-math.sin(a), math.cos(a))
        L = r * 0.52
        w = L * 0.60
        p2 = (t[1], -t[0])
        tip = (end[0] + t[0] * L * 0.20, end[1] + t[1] * L * 0.20)
        b2 = (end[0] - t[0] * L * 0.80, end[1] - t[1] * L * 0.80)
        d.polygon([tip, (b2[0] + p2[0] * w, b2[1] + p2[1] * w), (b2[0] - p2[0] * w, b2[1] - p2[1] * w)], fill=WHITE)
        if not forward:
            base = mirror(base)
        num_size = N * 0.32
        num_y = cy + N * 0.055
    elif style == "stamp":
        d.rounded_rectangle([0.035 * N, 0.035 * N, 0.965 * N, 0.965 * N], radius=0.235 * N, fill=WHITE)
        dd.polygon([(0.30 * N, 0.335 * N), (0.63 * N, 0.335 * N), (0.63 * N, 0.19 * N)], fill=WHITE) if False else None
        # 黑色箭头（指向左），三角
        dd.polygon([(0.255 * N, 0.335 * N), (0.735 * N, 0.185 * N), (0.735 * N, 0.485 * N)], fill=DARK)
        if forward:
            dir_layer = mirror(dir_layer)
        base.alpha_composite(dir_layer)
        num_size = N * 0.30
        num_color = DARK
        num_y = 0.665 * N
    else:
        raise ValueError(style)

    if style in ("knock",):
        return base.resize((S, S), Image.LANCZOS)

    d = ImageDraw.Draw(base)
    d.text((num_x, num_y + N * 0.008), "5", font=font(DIGIT_BOLD, int(num_size)), fill=num_color, anchor="mm")
    return base.resize((S, S), Image.LANCZOS)

STYLES = [
    ("06", "实心三角", "整块三角里把 5 镂空，负形数字，最像播放器浮层键", "knock"),
    ("07", "大数字", "不画环，只留一个大 5 和一枚三角，26pt 下最清楚", "bigfive"),
    ("08", "胶囊", "圆角胶囊框住「◀ 5」，横向排，像一枚跳转标签", "pill"),
    ("09", "弧顶", "上方一道弧线加箭头，5 放在弧下，最轻的一款", "halo"),
    ("10", "反白方章", "白色圆角方块，黑箭头黑 5，黑白对比拉满", "stamp"),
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
    d.text((80, 66), "快退 / 快进按钮 · 第二批 5 款", font=font(CJK_BOLD, 54), fill=(255, 255, 255))
    d.text((80, 146), "编号 6–10，和第一批不重复。右侧小图是 26pt 实际大小。", font=font(CJK_REG, 26), fill=(142, 142, 147))

    for i, (code, name, desc, back, forward) in enumerate(icons):
        y = 230 + i * 330
        d.rounded_rectangle([80, y, 1420, y + 280], radius=24, fill=(20, 20, 24))
        d.text((120, y + 42), code, font=font(DIGIT_BOLD, 44), fill=(10, 132, 255))
        d.text((120, y + 112), name, font=font(CJK_BOLD, 30), fill=(255, 255, 255))
        d.text((120, y + 158), desc, font=font(CJK_REG, 22), fill=(142, 142, 147))

        big = 168
        img.paste(back.resize((big, big), Image.LANCZOS), (700, y + 56), back.resize((big, big), Image.LANCZOS))
        img.paste(forward.resize((big, big), Image.LANCZOS), (900, y + 56), forward.resize((big, big), Image.LANCZOS))
        d.text((700 + big / 2, y + 238), "快退", font=font(CJK_REG, 20), fill=(142, 142, 147), anchor="mm")
        d.text((900 + big / 2, y + 238), "快进", font=font(CJK_REG, 20), fill=(142, 142, 147), anchor="mm")

        small = 52
        img.paste(back.resize((small, small), Image.LANCZOS), (1180, y + 92), back.resize((small, small), Image.LANCZOS))
        img.paste(forward.resize((small, small), Image.LANCZOS), (1252, y + 92), forward.resize((small, small), Image.LANCZOS))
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
        img.paste(back.resize((42, 42), Image.LANCZOS), (cx - 75, y + 10), back.resize((42, 42), Image.LANCZOS))
        img.paste(forward.resize((42, 42), Image.LANCZOS), (cx + 33, y + 10), forward.resize((42, 42), Image.LANCZOS))
        r = 31
        d.ellipse([cx - r, y + 51 - r, cx + r, y + 51 + r], fill=(255, 255, 255))
        d.polygon([(cx - 8, y + 38), (cx - 8, y + 64), (cx + 15, y + 51)], fill=(10, 10, 12))
    img.save(path)
    print("saved", path)

if __name__ == "__main__":
    icons = build()
    sheet(icons, os.path.join(ROOT, "快进退按钮-5款-第二批.png"))
    context_sheet(icons, os.path.join(ROOT, "快进退按钮-控制条效果-第二批.png"))
