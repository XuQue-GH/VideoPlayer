# -*- coding: utf-8 -*-
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import math

W, H = 2380, 2200
PANEL_W, PANEL_H = 700, 1517
GAP = 80
MARGIN = 60
TOP = 220

BG = (8, 8, 10)
PANEL_BG = (12, 12, 16)
PANEL_EDGE = (48, 48, 55)
TEXT = (245, 245, 247)
SUB = (152, 152, 160)
BLUE = (10, 132, 255)
ORANGE = (255, 159, 10)
PURPLE = (191, 90, 242)
GREEN = (48, 209, 88)
RED = (255, 69, 58)
CARD = (28, 28, 32)

FONT_R = "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
FONT_M = "/usr/share/fonts/opentype/noto/NotoSansCJK-Medium.ttc"
FONT_B = "/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"

def font(path, size, index=0):
    return ImageFont.truetype(path, size, index=index)

f_title = font(FONT_B, 58, 2)
f_sub = font(FONT_R, 28, 2)
f_panel_title = font(FONT_M, 32, 2)
f_label = font(FONT_R, 25, 2)
f_label_b = font(FONT_M, 26, 2)
f_small = font(FONT_R, 21, 2)
f_tiny = font(FONT_R, 18, 2)
f_num = font(FONT_B, 24, 2)
f_icon = font(FONT_R, 30, 2)

img = Image.new("RGB", (W, H), BG)
d = ImageDraw.Draw(img)

def rounded(draw, box, r, fill=None, outline=None, width=2):
    draw.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)

def text_c(draw, x, y, s, fnt, fill, anchor="mm"):
    draw.text((x, y), s, font=fnt, fill=fill, anchor=anchor)

def alpha_layer():
    return Image.new("RGBA", (W, H), (0, 0, 0, 0))

def blend(layer):
    img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))

def vgrad(draw, box, top_color, bottom_color):
    x0, y0, x1, y1 = box
    h = max(1, y1 - y0)
    for i in range(h):
        t = i / h
        c = tuple(int(top_color[j] * (1 - t) + bottom_color[j] * t) for j in range(4))
        draw.line([(x0, y0 + i), (x1, y0 + i)], fill=c)

def screen_origin(i):
    return MARGIN + i * (PANEL_W + GAP), TOP

def draw_phone(draw, ox, oy, with_video=True):
    # 外框
    rounded(draw, (ox, oy, ox + PANEL_W, oy + PANEL_H), 66, fill=PANEL_BG, outline=PANEL_EDGE, width=3)
    # 屏幕
    rounded(draw, (ox + 8, oy + 8, ox + PANEL_W - 8, oy + PANEL_H - 8), 58, fill=(0, 0, 0))
    # 灵动岛
    rounded(draw, (ox + PANEL_W / 2 - 78, oy + 22, ox + PANEL_W / 2 + 78, oy + 62), 20, fill=(0, 0, 0))
    if with_video:
        # 抽象画面：深色渐变 + 光斑
        vgrad(draw, (ox + 8, oy + 8, ox + PANEL_W - 8, oy + PANEL_H - 8), (26, 38, 50, 255), (8, 10, 14, 255))
        layer = alpha_layer()
        ld = ImageDraw.Draw(layer)
        ld.ellipse((ox + 70, oy + 300, ox + 520, oy + 760), fill=(40, 90, 120, 70))
        ld.ellipse((ox + 260, oy + 780, ox + 720, oy + 1180), fill=(120, 60, 40, 55))
        ld.ellipse((ox - 120, oy + 980, ox + 260, oy + 1360), fill=(30, 70, 90, 50))
        layer = layer.filter(ImageFilter.GaussianBlur(60))
        img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))
        text_c(d, ox + PANEL_W / 2, oy + 760, "视频画面", font(FONT_M, 30, 2), (255, 255, 255, 60))
        text_c(d, ox + PANEL_W / 2, oy + 806, "单击显示 / 隐藏控件", f_small, (255, 255, 255, 50))

def gradient_overlay(ox, oy, box, top_a, bottom_a, color=(0, 0, 0)):
    x0, y0, x1, y1 = box
    layer = alpha_layer()
    ld = ImageDraw.Draw(layer)
    h = max(1, y1 - y0)
    for i in range(h):
        t = i / h
        a = int(top_a * (1 - t) + bottom_a * t)
        ld.line([(ox + x0, oy + y0 + i), (ox + x1, oy + y0 + i)], fill=color + (a,))
    global img
    img.paste(Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB"), (0, 0))

def dashed_rect(draw, box, color, dash=12, gap=8, width=3, radius=16):
    x0, y0, x1, y1 = box
    # 四边虚线
    def dash_line(p0, p1):
        length = math.hypot(p1[0] - p0[0], p1[1] - p0[1])
        if length == 0: return
        steps = int(length // (dash + gap)) + 1
        for i in range(steps):
            s = i * (dash + gap) / length
            e = min(1, (i * (dash + gap) + dash) / length)
            draw.line([(p0[0] + (p1[0] - p0[0]) * s, p0[1] + (p1[1] - p0[1]) * s),
                       (p0[0] + (p1[0] - p0[0]) * e, p0[1] + (p1[1] - p0[1]) * e)], fill=color, width=width)
    dash_line((x0 + radius, y0), (x1 - radius, y0))
    dash_line((x0 + radius, y1), (x1 - radius, y1))
    dash_line((x0, y0 + radius), (x0, y1 - radius))
    dash_line((x1, y0 + radius), (x1, y1 - radius))
    draw.arc((x0, y0, x0 + 2 * radius, y0 + 2 * radius), 180, 270, fill=color, width=width)
    draw.arc((x1 - 2 * radius, y0, x1, y0 + 2 * radius), 270, 360, fill=color, width=width)
    draw.arc((x0, y1 - 2 * radius, x0 + 2 * radius, y1), 90, 180, fill=color, width=width)
    draw.arc((x1 - 2 * radius, y1 - 2 * radius, x1, y1), 0, 90, fill=color, width=width)

def tag(draw, x, y, n, color=RED):
    r = 17
    draw.ellipse((x - r, y - r, x + r, y + r), fill=color)
    text_c(draw, x, y + 1, str(n), f_num, (255, 255, 255))

def chevron(draw, cx, cy, size, color, direction="left", width=4):
    if direction == "left":
        draw.line([(cx + size * 0.3, cy - size * 0.5), (cx - size * 0.25, cy), (cx + size * 0.3, cy + size * 0.5)], fill=color, width=width, joint="curve")
    else:
        draw.line([(cx - size * 0.3, cy - size * 0.5), (cx + size * 0.25, cy), (cx - size * 0.3, cy + size * 0.5)], fill=color, width=width, joint="curve")

def lock_icon(draw, cx, cy, s, color):
    draw.rounded_rectangle((cx - s * 0.42, cy - s * 0.05, cx + s * 0.42, cy + s * 0.55), radius=s * 0.12, outline=color, width=3)
    draw.arc((cx - s * 0.3, cy - s * 0.55, cx + s * 0.3, cy + s * 0.2), 180, 360, fill=color, width=3)

def play_icon(draw, cx, cy, s, color):
    draw.polygon([(cx - s * 0.32, cy - s * 0.45), (cx + s * 0.5, cy), (cx - s * 0.32, cy + s * 0.45)], fill=color)

def pause_icon(draw, cx, cy, s, color):
    draw.rounded_rectangle((cx - s * 0.34, cy - s * 0.4, cx - s * 0.08, cy + s * 0.4), radius=3, fill=color)
    draw.rounded_rectangle((cx + s * 0.08, cy - s * 0.4, cx + s * 0.34, cy + s * 0.4), radius=3, fill=color)

def skip_icon(draw, cx, cy, s, color, forward=True):
    # 圆弧箭头 + 数字 5
    box = (cx - s * 0.52, cy - s * 0.52, cx + s * 0.52, cy + s * 0.52)
    if forward:
        draw.arc(box, 300, 210, fill=color, width=3)
        # 箭头
        draw.polygon([(cx + s * 0.52, cy - s * 0.34), (cx + s * 0.3, cy - s * 0.5), (cx + s * 0.46, cy - s * 0.06)], fill=color)
    else:
        draw.arc(box, 30, -120, fill=color, width=3)
        draw.polygon([(cx - s * 0.52, cy - s * 0.34), (cx - s * 0.3, cy - s * 0.5), (cx - s * 0.46, cy - s * 0.06)], fill=color)
    text_c(draw, cx, cy + 2, "5", font(FONT_M, int(s * 0.62), 2), color)

def draw_controls(ox, oy, annotate=False, faint=False):
    """按 393x852pt 的实际布局画顶部栏、进度条、播放控制、工具条。"""
    s = PANEL_W / 393.0
    alpha = 0.55 if faint else 1.0
    def col(c):
        return tuple(int(v * alpha) for v in c)
    # 上下渐变压暗
    gradient_overlay(ox, oy, (8, 8, PANEL_W - 8, 8 + int(150 * s)), 235, 0)
    bottom_top = PANEL_H - 8 - int(300 * s)
    gradient_overlay(ox, oy, (8, bottom_top, PANEL_W - 8, PANEL_H - 8), 0, 245)

    # 顶部栏
    top_y = oy + 8 + int(59 * s) + int(2 * s) + 22
    close_cx = ox + 8 + int(8 * s) + int(22 * s)
    lock_cx = ox + PANEL_W - 8 - int(8 * s) - int(22 * s)
    chevron(d, close_cx, top_y, 20, col(TEXT))
    text_c(d, ox + PANEL_W / 2, top_y, "IMG_6304", font(FONT_M, 22, 2), col(TEXT))
    lock_icon(d, lock_cx, top_y, 24, col(TEXT))

    # 底部列
    safe_bottom = int(34 * s)
    col_bottom = oy + PANEL_H - 8 - safe_bottom - int(4 * s)
    col_h = int(182 * s)
    col_top = col_bottom - col_h
    left = ox + 8 + int(16 * s)
    right = ox + PANEL_W - 8 - int(16 * s)

    time_y = col_top + int(9 * s)
    text_c(d, left, time_y, "0:12", font(FONT_R, 17, 2), col(TEXT), anchor="lm")
    text_c(d, right, time_y, "-0:22", font(FONT_R, 17, 2), col(TEXT), anchor="rm")

    scrub_y = col_top + int(18 * s) + int(30 * s) / 2
    track_l, track_r = left, right
    d.rounded_rectangle((track_l, scrub_y - 2, track_r, scrub_y + 2), radius=2, fill=(255, 255, 255, int(60 * alpha)))
    prog_x = track_l + (track_r - track_l) * 0.35
    d.rounded_rectangle((track_l, scrub_y - 2, prog_x, scrub_y + 2), radius=2, fill=col(BLUE))
    d.ellipse((prog_x - 8, scrub_y - 8, prog_x + 8, scrub_y + 8), fill=col(TEXT))

    transport_cy = col_top + int(18 * s) + int(30 * s) + int(2 * s) + int(38 * s)
    center_x = ox + PANEL_W / 2
    back_cx = center_x - int(100 * s)
    fwd_cx = center_x + int(100 * s)
    skip_icon(d, back_cx, transport_cy, 26, col(TEXT), forward=False)
    d.ellipse((center_x - int(31 * s), transport_cy - int(31 * s), center_x + int(31 * s), transport_cy + int(31 * s)), fill=(255, 255, 255, int(28 * alpha)))
    pause_icon(d, center_x, transport_cy, 30, col(TEXT))
    skip_icon(d, fwd_cx, transport_cy, 26, col(TEXT), forward=True)

    util_top = col_top + int(18 * s) + int(30 * s) + int(76 * s) + int(6 * s)
    utility_items = [("1×", "倍速"), ("▭", "画面"), ("↻", "循环"), ("♪", "音轨"), ("≡", "列表")]
    util_w = (right - left) / 5.0
    for i, (icon, label) in enumerate(utility_items):
        cx = left + util_w * (i + 0.5)
        text_c(d, cx, util_top + int(18 * s), icon, font(FONT_R, 20, 2), col(TEXT))
        text_c(d, cx, util_top + int(40 * s), label, font(FONT_R, 14, 2), col(SUB))
    return {
        "top_y": top_y, "close": (close_cx, top_y), "lock": (lock_cx, top_y),
        "col_top": col_top, "time_y": time_y, "scrub_y": scrub_y, "prog_x": prog_x,
        "transport_cy": transport_cy, "center_x": center_x,
        "util_top": util_top, "util_w": util_w, "left": left, "right": right,
        "col_bottom": col_bottom,
    }

def panel_header(draw, ox, oy, index, title, subtitle):
    text_c(draw, ox + PANEL_W / 2, oy - 60, title, f_panel_title, TEXT)
    text_c(draw, ox + PANEL_W / 2, oy - 28, subtitle, f_small, SUB)
    # 面板序号放在标题左侧的浅色小字里，不再单独画圆点

def legend(draw, ox, oy, items, cols=1, col_w=None):
    y = oy
    col_w = col_w or PANEL_W
    for i, (color, head, tail) in enumerate(items):
        cx = ox
        cy = y + i * 42
        draw.ellipse((cx, cy - 7, cx + 14, cy + 7), fill=color)
        draw.text((cx + 26, cy), head, font=f_label_b, fill=TEXT, anchor="lm")
        w = draw.textlength(head, font=f_label_b)
        draw.text((cx + 26 + w + 8, cy), tail, font=f_label, fill=SUB, anchor="lm")

# ---------------- 标题 ----------------
text_c(d, MARGIN, 62, "视频播放页 · 操作区域", font(FONT_B, 62, 2), TEXT, anchor="lm")
text_c(d, MARGIN, 120, "按 iPhone 14 Pro（393×852pt）实际布局绘制；控件 3 秒无操作自动隐藏", f_sub, SUB, anchor="lm")

# ---------------- 面板 1：控件分区 ----------------
ox, oy = screen_origin(0)
draw_phone(d, ox, oy)
info = draw_controls(ox, oy)
panel_header(d, ox, oy, 1, "控件分区", "显示控件时的固定布局")

# 命中区虚线
dashed_rect(d, (info["close"][0] - 39, info["top_y"] - 39, info["close"][0] + 39, info["top_y"] + 39), BLUE, width=2)
dashed_rect(d, (info["lock"][0] - 39, info["top_y"] - 39, info["lock"][0] + 39, info["top_y"] + 39), GREEN, width=2)
dashed_rect(d, (info["left"], info["col_top"] - 6, info["right"], info["col_bottom"] + 6), ORANGE, width=2, radius=18)
# 控件标注
tag(d, info["close"][0] - 34, info["top_y"] - 56, 1)
tag(d, info["center_x"], info["top_y"] - 56, 2)
tag(d, info["lock"][0] + 36, info["top_y"] - 56, 3)
tag(d, info["right"] - 2, info["col_top"] - 26, 4)
tag(d, info["center_x"] + 62, info["transport_cy"] - 42, 5)
tag(d, info["right"] - 2, info["util_top"] - 18, 6)

legend(d, ox, oy + PANEL_H + 40, [
    (BLUE, "1  返回", "44×44pt，关闭播放页"),
    (SUB, "2  标题", "居中，过长自动省略"),
    (GREEN, "3  锁定", "44×44pt，隐藏其余控件"),
    (ORANGE, "4  底部控制区", "时间 / 进度 / 播放 / 工具"),
    (SUB, "5  播放控制", "后退 5s · 播放暂停 · 前进 5s"),
    (SUB, "6  工具区", "倍速 / 画面 / 循环 / 音轨 / 列表"),
    (SUB, "注", "「音轨」仅多音轨文件出现，单音轨时隐藏"),
])

# ---------------- 面板 2：点按 ----------------
ox, oy = screen_origin(1)
draw_phone(d, ox, oy)
draw_controls(ox, oy, faint=True)
panel_header(d, ox, oy, 2, "点按区域", "单击、双击、长按")

# 全屏单击
dashed_rect(d, (ox + 22, oy + 92, ox + PANEL_W - 22, oy + 1105), TEXT, width=2, radius=30)

# 左右半屏
half_top, half_bottom = oy + 200, oy + 980
d.rounded_rectangle((ox + 22, half_top, ox + PANEL_W / 2 - 8, half_bottom), radius=24, fill=(10, 132, 255, 46), outline=BLUE, width=2)
d.rounded_rectangle((ox + PANEL_W / 2 + 8, half_top, ox + PANEL_W - 22, half_bottom), radius=24, fill=(255, 159, 10, 46), outline=ORANGE, width=2)
text_c(d, ox + PANEL_W * 0.27, half_top + 60, "双击", font(FONT_M, 30, 2), TEXT)
text_c(d, ox + PANEL_W * 0.27, half_top + 102, "后退 5 秒", font(FONT_M, 28, 2), TEXT)
text_c(d, ox + PANEL_W * 0.73, half_top + 60, "双击", font(FONT_M, 30, 2), TEXT)
text_c(d, ox + PANEL_W * 0.73, half_top + 102, "前进 5 秒", font(FONT_M, 28, 2), TEXT)
# 双击提示图标
chevron(d, ox + PANEL_W * 0.37, half_top + 170, 26, (255, 255, 255, 150), "left")
chevron(d, ox + PANEL_W * 0.63, half_top + 170, 26, (255, 255, 255, 150), "right")

# 长按
long_box = (ox + PANEL_W / 2 - 205, oy + 470, ox + PANEL_W / 2 + 205, oy + 552)
d.rounded_rectangle(long_box, radius=41, fill=(0, 0, 0, 150), outline=PURPLE, width=2)
text_c(d, ox + PANEL_W / 2, oy + 496, "长按任意处", f_label_b, TEXT)
text_c(d, ox + PANEL_W / 2, oy + 530, "2× 快进，松开恢复", f_label, PURPLE)

legend(d, ox, oy + PANEL_H + 40, [
    (SUB, "单击", "整屏都是热区，只切换控件显隐"),
    (BLUE, "双击左半", "后退 5 秒（可在设置里关闭）"),
    (ORANGE, "双击右半", "前进 5 秒（可在设置里关闭）"),
    (PURPLE, "长按", "按住 2× 播放，松手回 1×"),
    (SUB, "边界", "左右以屏幕中线分界，与按钮位置无关"),
])

# ---------------- 面板 3：滑动 ----------------
ox, oy = screen_origin(2)
draw_phone(d, ox, oy)
draw_controls(ox, oy, faint=True)
panel_header(d, ox, oy, 3, "滑动区域", "上下调亮度/音量，横拖找进度")

# 左右半屏上下滑
vtop, vbottom = oy + 210, oy + 990
d.rounded_rectangle((ox + 22, vtop, ox + PANEL_W / 2 - 8, vbottom), radius=24, fill=(10, 132, 255, 38), outline=BLUE, width=2)
d.rounded_rectangle((ox + PANEL_W / 2 + 8, vtop, ox + PANEL_W - 22, vbottom), radius=24, fill=(255, 159, 10, 38), outline=ORANGE, width=2)
for cx, color, title, sub in [
    (ox + PANEL_W * 0.27, BLUE, "上下滑", "调亮度"),
    (ox + PANEL_W * 0.73, ORANGE, "上下滑", "调音量"),
]:
    text_c(d, cx, vtop + 58, title, font(FONT_M, 30, 2), TEXT)
    text_c(d, cx, vtop + 100, sub, font(FONT_M, 28, 2), TEXT)
    # 上下箭头
    d.line([(cx, vtop + 150), (cx, vtop + 220)], fill=(255, 255, 255, 170), width=4)
    d.polygon([(cx - 12, vtop + 158), (cx, vtop + 136), (cx + 12, vtop + 158)], fill=(255, 255, 255, 170))
    d.polygon([(cx - 12, vtop + 212), (cx, vtop + 234), (cx + 12, vtop + 212)], fill=(255, 255, 255, 170))

# 横拖
hbar_top, hbar_bottom = oy + 640, oy + 900
d.rounded_rectangle((ox + 22, hbar_top, ox + PANEL_W - 22, hbar_bottom), radius=24, fill=(191, 90, 242, 38), outline=PURPLE, width=2)
text_c(d, ox + PANEL_W / 2, hbar_top + 50, "横向拖动：找进度", font(FONT_M, 30, 2), TEXT)
text_c(d, ox + PANEL_W / 2, hbar_top + 90, "拖动时上方弹出小窗预览目标帧", f_label, PURPLE)
d.line([(ox + 120, hbar_top + 160), (ox + PANEL_W - 120, hbar_top + 160)], fill=(255, 255, 255, 160), width=4)
d.polygon([(ox + 134, hbar_top + 148), (ox + 110, hbar_top + 160), (ox + 134, hbar_top + 172)], fill=(255, 255, 255, 160))
d.polygon([(ox + PANEL_W - 134, hbar_top + 148), (ox + PANEL_W - 110, hbar_top + 160), (ox + PANEL_W - 134, hbar_top + 172)], fill=(255, 255, 255, 160))

# 预览小窗示意
pv_w, pv_h = 220, 172
pv_x = ox + PANEL_W / 2 - pv_w / 2
pv_y = hbar_top - pv_h - 14
d.rounded_rectangle((pv_x, pv_y, pv_x + pv_w, pv_y + pv_h), radius=14, fill=(20, 20, 24), outline=(255, 255, 255, 60), width=2)
# 小窗里的“帧”
vgrad(d, (pv_x + 4, pv_y + 4, pv_x + pv_w - 4, pv_y + pv_h - 40), (40, 60, 78, 255), (18, 22, 28, 255))
text_c(d, pv_x + pv_w / 2, pv_y + pv_h - 24, "预览 0:12", font(FONT_R, 17, 2), (235, 235, 240))

# 底部 HUD
hud_w = 300
hud_x = ox + PANEL_W / 2 - hud_w / 2
hud_y = oy + 1030
d.rounded_rectangle((hud_x, hud_y, hud_x + hud_w, hud_y + 62), radius=31, fill=(0, 0, 0, 170))
text_c(d, ox + PANEL_W / 2, hud_y + 31, "0:12  +0:08", font(FONT_M, 22, 2), TEXT)

legend(d, ox, oy + PANEL_H + 40, [
    (BLUE, "左半屏上下滑", "调屏幕亮度（系统亮度）"),
    (ORANGE, "右半屏上下滑", "调播放音量（0–100）"),
    (PURPLE, "横向拖动", "按位移映射进度，松手才跳转"),
    (TEXT, "小窗预览", "目标时间有缓存帧就直接显示"),
    (SUB, "方向锁定", "手指移动超过 12pt 才判定方向，避免误触"),
])

# 页脚
footer = "控件层与手势层分离：按钮各自响应点按，空白处的单击/双击/长按/拖动统一由手势层处理；锁定后手势全部关闭，只保留左上角解锁。"
text_c(d, W / 2, H - 40, footer, f_small, SUB)

img.save("/home/user/Doubao/chats/38459619828366594/VideoPlayer/design/播放页操作区域.png", quality=95)
print("saved", img.size)
