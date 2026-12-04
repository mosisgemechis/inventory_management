import os
import math
from PIL import Image, ImageDraw, ImageFont

WIDTH = 1080
HEIGHT = 1920

def draw_background(draw):
    # Ceiling & upper wall
    draw.rectangle([0, 0, WIDTH, 1200], fill=(32, 44, 56))
    
    # Wooden acoustic slat accent wall in middle
    slat_color = (65, 45, 32)
    slat_highlight = (85, 60, 42)
    for x in range(350, 750, 24):
        draw.rectangle([x, 200, x + 16, 1200], fill=slat_color)
        draw.line([x, 200, x, 1200], fill=slat_highlight, width=2)

    # Floor (hardwood perspective)
    floor_y = 1200
    draw.rectangle([0, floor_y, WIDTH, HEIGHT], fill=(45, 32, 22))
    for i in range(15):
        y = floor_y + i * 50
        draw.line([0, y, WIDTH, y], fill=(35, 24, 16), width=2)
    for x in range(-200, WIDTH + 400, 120):
        draw.line([x, floor_y, x + (x - WIDTH//2) * 2, HEIGHT], fill=(38, 26, 18), width=2)

    # Shelving unit on left
    draw.rectangle([60, 300, 320, 1260], fill=(120, 85, 55)) # main frame
    for shelf_y in [480, 660, 840, 1020, 1200]:
        draw.rectangle([50, shelf_y, 330, shelf_y + 18], fill=(150, 105, 68))
        # Add products on shelves
        for px in range(70, 300, 48):
            color_idx = (px * shelf_y) % 5
            box_colors = [(210, 65, 50), (45, 125, 200), (230, 175, 40), (50, 160, 90), (160, 70, 150)]
            draw.rectangle([px, shelf_y - 60, px + 36, shelf_y], fill=box_colors[color_idx])
            # Little label
            draw.rectangle([px + 6, shelf_y - 45, px + 30, shelf_y - 30], fill=(255, 255, 255, 180))

    # Checkout Counter on right
    draw.rectangle([720, 780, 1040, 1240], fill=(140, 100, 65))
    draw.rectangle([700, 770, 1060, 810], fill=(230, 230, 235)) # Marble top
    # POS Screen
    draw.rectangle([820, 650, 940, 770], fill=(40, 42, 48))
    draw.rectangle([830, 660, 930, 740], fill=(70, 130, 190)) # Screen on
    draw.line([880, 770, 880, 790], fill=(40, 42, 48), width=8) # stand
    # Small plant
    draw.rectangle([960, 740, 1000, 780], fill=(180, 100, 70)) # Pot
    draw.ellipse([950, 710, 1010, 750], fill=(60, 150, 80)) # Foliage

    # Warm pendant light
    draw.line([WIDTH//2, 0, WIDTH//2, 220], fill=(20, 20, 20), width=4)
    draw.polygon([(WIDTH//2 - 50, 260), (WIDTH//2 + 50, 260), (WIDTH//2, 220)], fill=(30, 30, 30))
    # Soft light glow
    glow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    glow_draw.polygon([(WIDTH//2, 260), (WIDTH//2 - 350, 1200), (WIDTH//2 + 350, 1200)], fill=(255, 240, 180, 35))
    return glow

def draw_marcus(draw, x, y, frame_num=0, gesture="idle", mouth="rest", holding_box=False):
    # Colors
    c_skin = (245, 208, 169)
    c_hair = (55, 32, 18)
    c_jacket = (28, 48, 85)
    c_shirt = (240, 242, 245)
    c_pants = (42, 58, 80)
    c_shoes = (75, 45, 25)

    # Idle breathing
    breath = math.sin(frame_num * 0.1) * 3
    torso_y = y - 480 + breath

    # Floor shadow
    draw.ellipse([x - 110, y - 20, x + 110, y + 25], fill=(20, 15, 12, 160))

    # Legs (Standing solid)
    # Left leg
    draw.rectangle([x - 45, y - 250, x - 10, y - 20], fill=c_pants)
    # Right leg
    draw.rectangle([x + 10, y - 250, x + 45, y - 20], fill=c_pants)
    # Shoes
    draw.rounded_rectangle([x - 52, y - 25, x - 5, y], radius=8, fill=c_shoes)
    draw.rounded_rectangle([x + 5, y - 25, x + 52, y], radius=8, fill=c_shoes)

    # Torso (Navy tailored jacket)
    draw.rounded_rectangle([x - 65, torso_y, x + 65, torso_y + 250], radius=16, fill=c_jacket)
    # White undershirt V-neck
    draw.polygon([(x - 22, torso_y), (x + 22, torso_y), (x, torso_y + 80)], fill=c_shirt)

    # Head & Neck
    neck_y = torso_y - 45
    draw.rectangle([x - 18, neck_y, x + 18, torso_y + 10], fill=c_skin)

    head_cy = neck_y - 65
    # Head base
    draw.ellipse([x - 50, head_cy - 65, x + 50, head_cy + 65], fill=c_skin)

    # Hair (Dark brown wavy crop)
    draw.ellipse([x - 54, head_cy - 80, x + 54, head_cy - 10], fill=c_hair)
    draw.arc([x - 52, head_cy - 60, x + 52, head_cy + 20], start=160, end=380, fill=c_hair, width=18)

    # Eyes
    blink = (frame_num % 90) in [86, 87, 88]
    eye_y = head_cy - 10
    if blink:
        draw.line([x - 28, eye_y, x - 12, eye_y], fill=(40, 20, 10), width=4)
        draw.line([x + 12, eye_y, x + 28, eye_y], fill=(40, 20, 10), width=4)
    else:
        # Eye whites
        draw.ellipse([x - 30, eye_y - 12, x - 10, eye_y + 12], fill=(255, 255, 255))
        draw.ellipse([x + 10, eye_y - 12, x + 30, eye_y + 12], fill=(255, 255, 255))
        # Pupils (looking slightly left or center)
        draw.ellipse([x - 23, eye_y - 7, x - 13, eye_y + 7], fill=(40, 25, 18))
        draw.ellipse([x + 17, eye_y - 7, x + 27, eye_y + 7], fill=(40, 25, 18))
        # Highlights
        draw.ellipse([x - 20, eye_y - 5, x - 16, eye_y - 1], fill=(255, 255, 255))
        draw.ellipse([x + 20, eye_y - 5, x + 24, eye_y - 1], fill=(255, 255, 255))

    # Eyebrows
    draw.line([x - 32, eye_y - 20, x - 8, eye_y - 18], fill=c_hair, width=4)
    draw.line([x + 8, eye_y - 18, x + 32, eye_y - 20], fill=c_hair, width=4)

    # Nose
    draw.line([x, eye_y - 2, x + 4, eye_y + 16], fill=(215, 175, 140), width=3)
    draw.line([x + 4, eye_y + 16, x - 2, eye_y + 18], fill=(215, 175, 140), width=3)

    # Mouth Visemes
    mouth_y = head_cy + 36
    if mouth == "rest":
        draw.arc([x - 16, mouth_y - 6, x + 16, mouth_y + 8], start=20, end=160, fill=(160, 70, 60), width=4)
    elif mouth == "open_a":
        draw.ellipse([x - 14, mouth_y - 8, x + 14, mouth_y + 14], fill=(80, 25, 25))
        draw.rectangle([x - 10, mouth_y - 7, x + 10, mouth_y], fill=(255, 255, 255)) # top teeth
    elif mouth == "open_e":
        draw.rounded_rectangle([x - 18, mouth_y - 6, x + 18, mouth_y + 10], radius=4, fill=(80, 25, 25))
        draw.rectangle([x - 14, mouth_y - 5, x + 14, mouth_y + 1], fill=(255, 255, 255))
    elif mouth == "open_o":
        draw.ellipse([x - 9, mouth_y - 8, x + 9, mouth_y + 12], fill=(80, 25, 25))

    # Arms / Gestures
    shoulder_y = torso_y + 35
    if gesture == "gesturing_right":
        # Left arm down relaxed
        draw.line([x - 60, shoulder_y, x - 75, shoulder_y + 130], fill=c_jacket, width=28)
        draw.ellipse([x - 85, shoulder_y + 125, x - 65, shoulder_y + 145], fill=c_skin)
        # Right arm gesturing out
        draw.line([x + 60, shoulder_y, x + 120, shoulder_y + 70], fill=c_jacket, width=28)
        draw.line([x + 120, shoulder_y + 70, x + 155, shoulder_y + 40], fill=c_jacket, width=24)
        draw.ellipse([x + 148, shoulder_y + 28, x + 172, shoulder_y + 52], fill=c_skin)
    elif gesture == "holding_box":
        # Holding prop box
        draw.line([x - 60, shoulder_y, x - 30, shoulder_y + 90], fill=c_jacket, width=28)
        draw.line([x + 60, shoulder_y, x + 30, shoulder_y + 90], fill=c_jacket, width=28)
        # Prop Box in front
        draw.rectangle([x - 45, shoulder_y + 50, x + 45, shoulder_y + 140], fill=(210, 70, 50))
        draw.rectangle([x - 30, shoulder_y + 75, x + 30, shoulder_y + 115], fill=(255, 255, 255, 200))
        # Hands gripping box
        draw.ellipse([x - 55, shoulder_y + 80, x - 35, shoulder_y + 105], fill=c_skin)
        draw.ellipse([x + 35, shoulder_y + 80, x + 55, shoulder_y + 105], fill=c_skin)
    else: # idle
        draw.line([x - 60, shoulder_y, x - 72, shoulder_y + 140], fill=c_jacket, width=28)
        draw.line([x + 60, shoulder_y, x + 72, shoulder_y + 140], fill=c_jacket, width=28)
        draw.ellipse([x - 82, shoulder_y + 135, x - 62, shoulder_y + 155], fill=c_skin)
        draw.ellipse([x + 62, shoulder_y + 135, x + 82, shoulder_y + 155], fill=c_skin)

def draw_subtitle(img, draw, text, active_word):
    font_path = r"C:\Windows\Fonts\segoeuib.ttf"
    font = ImageFont.truetype(font_path, 42)
    
    words = text.split()
    # Measure total width
    word_widths = [draw.textlength(w + " ", font=font) for w in words]
    total_w = sum(word_widths)
    
    pill_h = 90
    pill_w = min(WIDTH - 120, total_w + 80)
    pill_x1 = (WIDTH - pill_w) // 2
    pill_y1 = 1440
    pill_x2 = pill_x1 + pill_w
    pill_y2 = pill_y1 + pill_h

    # Translucent pill
    overlay = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    ov_draw = ImageDraw.Draw(overlay)
    ov_draw.rounded_rectangle([pill_x1, pill_y1, pill_x2, pill_y2], radius=24, fill=(15, 22, 34, 225))
    img.alpha_composite(overlay)

    # Re-obtain draw after composite
    draw = ImageDraw.Draw(img)
    cur_x = pill_x1 + 40
    cur_y = pill_y1 + 22
    for w in words:
        is_active = (w.lower().strip(".,!?") == active_word.lower().strip(".,!?"))
        color = (255, 230, 20) if is_active else (255, 255, 255)
        # Drop shadow
        draw.text((cur_x + 2, cur_y + 2), w + " ", font=font, fill=(0, 0, 0, 180))
        draw.text((cur_x, cur_y), w + " ", font=font, fill=color)
        cur_x += draw.textlength(w + " ", font=font)

img = Image.new("RGBA", (WIDTH, HEIGHT), (30, 30, 35, 255))
draw = ImageDraw.Draw(img)
glow = draw_background(draw)
img.alpha_composite(glow)
draw = ImageDraw.Draw(img)

# Draw Marcus standing and gesturing
draw_marcus(draw, x=540, y=1340, frame_num=15, gesture="gesturing_right", mouth="open_a")
draw_subtitle(img, draw, "Revenue tells you how much money came in.", "Revenue")

test_out = r"C:\projects\inventory_management\test_preview_frame.png"
img.convert("RGB").save(test_out)
print(f"Test frame saved: {test_out}")

