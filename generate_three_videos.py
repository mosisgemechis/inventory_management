import os
import sys
import json
import math
import subprocess
import numpy as np
import soundfile as sf
from PIL import Image, ImageDraw, ImageFont
from kokoro_onnx import Kokoro

WIDTH = 1080
HEIGHT = 1920
FPS = 30

OUTPUT_DIR = r"C:\projects\inventory_management\videos"
os.makedirs(OUTPUT_DIR, exist_ok=True)

MODEL_PATH = r"C:\projects\inventory_management\kokoro_models\kokoro-v1.0.int8.onnx"
VOICES_PATH = r"C:\projects\inventory_management\kokoro_models\voices-v1.0.bin"

FONT_PATH = r"C:\Windows\Fonts\segoeuib.ttf"
SUBTITLE_FONT = ImageFont.truetype(FONT_PATH, 38)
TITLE_FONT = ImageFont.truetype(FONT_PATH, 54)

# ─── KOKORO AUDIO PIPELINE ───────────────────────────────────────────────────

def generate_video_audio(kokoro, dialogue_script, output_wav_path):
    """
    Synthesizes dialogue lines with Kokoro neural TTS, adds calibrated pauses,
    and returns exact sentence & word timings.
    dialogue_script: list of dicts { 'speaker': ..., 'voice': ..., 'text': ..., 'speed': 1.0 }
    """
    combined_audio = []
    sr = 24000
    pause_dur = 0.32
    pause_samples = int(sr * pause_dur)
    pause_array = np.zeros(pause_samples, dtype=np.float32)

    current_time = 0.4 # Lead-in
    combined_audio.append(np.zeros(int(sr * current_time), dtype=np.float32))

    sentence_timings = []

    for idx, item in enumerate(dialogue_script):
        text = item["text"]
        voice = item["voice"]
        speed = item.get("speed", 1.0)
        speaker = item.get("speaker", "Narrator")

        samples, sample_rate = kokoro.create(text, voice=voice, speed=speed)
        sr = sample_rate
        dur = len(samples) / sr
        start_t = current_time
        end_t = start_t + dur

        words = text.split()
        total_chars = sum(len(w) for w in words)
        word_start = start_t
        word_list = []
        for w in words:
            w_dur = (len(w) / max(1, total_chars)) * dur
            word_list.append({
                "word": w,
                "start": round(word_start, 3),
                "end": round(word_start + w_dur, 3)
            })
            word_start += w_dur

        sentence_timings.append({
            "index": idx,
            "speaker": speaker,
            "voice": voice,
            "text": text,
            "start": round(start_t, 3),
            "end": round(end_t, 3),
            "duration": round(dur, 3),
            "words": word_list
        })

        combined_audio.append(samples)
        current_time = end_t

        if idx < len(dialogue_script) - 1:
            combined_audio.append(pause_array)
            current_time += pause_dur

    # Tail silence
    combined_audio.append(np.zeros(int(sr * 0.5), dtype=np.float32))
    current_time += 0.5

    final_audio = np.concatenate(combined_audio)
    sf.write(output_wav_path, final_audio, sr)

    return {
        "total_duration": round(current_time, 3),
        "sentences": sentence_timings
    }


# ─── INVERSE KINEMATICS & DRAWING HELPERS ────────────────────────────────────

def solve_ik_2segment(hip_x, hip_y, foot_x, foot_y, l1, l2, bend_dir=1):
    dx = foot_x - hip_x
    dy = foot_y - hip_y
    dist = math.hypot(dx, dy)
    dist = max(10, min(dist, l1 + l2 - 2))
    base_angle = math.atan2(dy, dx)
    cos_val = (l1**2 + dist**2 - l2**2) / (2 * l1 * dist)
    cos_val = max(-1.0, min(1.0, cos_val))
    alpha = math.acos(cos_val)
    knee_angle = base_angle + (alpha * bend_dir)
    return hip_x + l1 * math.cos(knee_angle), hip_y + l1 * math.sin(knee_angle)


def draw_safe_subtitles(img, text, active_word):
    """
    Guarantees subtitles NEVER overflow the 1080px frame.
    Wraps text into lines <= 860px, centers the pill at y ~ 1440,
    and highlights the active word in electric yellow.
    """
    draw = ImageDraw.Draw(img)
    words = text.split()
    max_line_w = 860
    lines = []
    cur_line = []
    
    for w in words:
        test_line = " ".join(cur_line + [w])
        if draw.textlength(test_line, font=SUBTITLE_FONT) <= max_line_w:
            cur_line.append(w)
        else:
            if cur_line:
                lines.append(cur_line)
            cur_line = [w]
    if cur_line:
        lines.append(cur_line)

    line_h = 52
    pill_padding_x = 36
    pill_padding_y = 18

    line_widths = [draw.textlength(" ".join(l), font=SUBTITLE_FONT) for l in lines]
    max_w = max(line_widths) if line_widths else 200
    pill_w = min(920, int(max_w + pill_padding_x * 2))
    pill_h = int(len(lines) * line_h + pill_padding_y * 2)

    pill_x1 = (WIDTH - pill_w) // 2
    pill_y1 = 1440 - (pill_h - 90) // 2
    pill_x2 = pill_x1 + pill_w
    pill_y2 = pill_y1 + pill_h

    # Translucent pill overlay
    overlay = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    ov_draw = ImageDraw.Draw(overlay)
    ov_draw.rounded_rectangle([pill_x1, pill_y1, pill_x2, pill_y2], radius=22, fill=(12, 18, 28, 230))
    img.alpha_composite(overlay)

    draw = ImageDraw.Draw(img)
    cur_y = pill_y1 + pill_padding_y
    for l in lines:
        l_w = draw.textlength(" ".join(l), font=SUBTITLE_FONT)
        cur_x = (WIDTH - l_w) // 2 # Perfectly centered
        for w in l:
            clean_w = w.strip(".,!?:;\"'()")
            is_active = (clean_w.lower() == active_word.lower()) if active_word else False
            color = (255, 225, 20) if is_active else (255, 255, 255)
            w_str = w + " "
            draw.text((cur_x + 2, cur_y + 2), w_str, font=SUBTITLE_FONT, fill=(0, 0, 0, 190))
            draw.text((cur_x, cur_y), w_str, font=SUBTITLE_FONT, fill=color)
            cur_x += draw.textlength(w_str, font=SUBTITLE_FONT)
        cur_y += line_h


def draw_retail_background(draw, frame_num, theme="boutique"):
    # Wall colors based on theme
    if theme == "backroom":
        draw.rectangle([0, 0, WIDTH, 1220], fill=(36, 42, 46))
        # Warehouse shelving
        draw.rectangle([60, 240, 360, 1280], fill=(80, 85, 90)) # steel racks
        for sy in [460, 680, 900, 1120]:
            draw.rectangle([50, sy, 370, sy + 16], fill=(110, 115, 120))
            for bx in range(70, 350, 60):
                draw.rectangle([bx, sy - 85, bx + 50, sy], fill=(185, 140, 85)) # cardboard boxes
                draw.line([bx, sy - 42, bx + 50, sy - 42], fill=(160, 120, 70), width=4)
    else: # modern boutique/store
        draw.rectangle([0, 0, WIDTH, 1220], fill=(26, 36, 46))
        # Wooden slat accent wall
        for x in range(360, 740, 22):
            draw.rectangle([x, 220, x + 14, 1220], fill=(68, 46, 30))
            draw.line([x, 220, x, 1220], fill=(88, 60, 40), width=2)
        # Retail shelving on left
        draw.rectangle([50, 280, 310, 1280], fill=(115, 80, 50))
        for shelf_y in [460, 650, 840, 1030, 1220]:
            draw.rectangle([40, shelf_y, 320, shelf_y + 18], fill=(145, 100, 62))
            for px in range(60, 290, 46):
                box_c = [(215, 65, 45), (45, 130, 205), (235, 180, 35), (45, 165, 95)][(px // 46) % 4]
                draw.rectangle([px, shelf_y - 62, px + 34, shelf_y], fill=box_c)

    # Ambient customer silhouette in distance (subtle physical motion)
    cust_x = 450 + int(math.sin(frame_num * 0.03) * 50)
    draw.ellipse([cust_x - 14, 690, cust_x + 14, 722], fill=(18, 26, 32))
    draw.rounded_rectangle([cust_x - 20, 722, cust_x + 20, 860], radius=8, fill=(22, 30, 38))
    draw.line([cust_x - 10, 860, cust_x - 10, 940], fill=(18, 26, 32), width=7)
    draw.line([cust_x + 10, 860, cust_x + 10, 940], fill=(18, 26, 32), width=7)

    # Floor (hardwood perspective)
    floor_y = 1220
    draw.rectangle([0, floor_y, WIDTH, HEIGHT], fill=(42, 30, 20))
    for i in range(16):
        y = floor_y + i * 48
        draw.line([0, y, WIDTH, y], fill=(32, 22, 14), width=2)
    for x in range(-200, WIDTH + 400, 110):
        draw.line([x, floor_y, x + int((x - WIDTH//2) * 2.2), HEIGHT], fill=(36, 25, 16), width=2)

    # Checkout Counter
    draw.rectangle([720, 790, 1050, 1260], fill=(135, 95, 60))
    draw.rectangle([700, 780, 1070, 820], fill=(235, 235, 240))
    # POS Screen
    draw.rectangle([830, 660, 950, 780], fill=(35, 38, 44))
    draw.rectangle([840, 670, 940, 750], fill=(65, 125, 185))
    draw.line([890, 780, 890, 800], fill=(35, 38, 44), width=8)

    # Soft ambient ceiling glow
    glow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    pulse = math.sin(frame_num * 0.05) * 4
    for light_x in [320, 540, 760]:
        draw.line([light_x, 0, light_x, 210], fill=(20, 20, 20), width=4)
        draw.polygon([(light_x - 45, 250), (light_x + 45, 250), (light_x, 210)], fill=(32, 32, 32))
        glow_draw.polygon([
            (light_x, 250),
            (light_x - 170 + int(pulse), 1220),
            (light_x + 170 - int(pulse), 1220)
        ], fill=(255, 245, 200, 22))
    return glow


# ─── CHARACTER DRAWING ENGINE (MARCUS, HIGGINS, MAYA) ────────────────────────

def draw_marcus(draw, x, y, frame_num, mode="stand", mouth="rest", facing=1, gesture="idle", arm_reach_t=0.0):
    c_skin = (245, 208, 169)
    c_hair = (55, 32, 18)
    c_jacket = (28, 48, 85)
    c_shirt = (242, 244, 248)
    c_pants = (42, 58, 80)
    c_shoes = (75, 45, 25)

    floor_y = y
    hip_base_y = floor_y - 235

    if mode == "walk":
        pelvis_offset_y = math.sin((frame_num * 0.12) * 2) * 3.5
        hip_y = hip_base_y + pelvis_offset_y
        leg_phase_L = (frame_num * 0.06) % 1.0
        leg_phase_R = (leg_phase_L + 0.5) % 1.0
        stride = 65
        lift = 32

        # Left foot
        if leg_phase_L < 0.5:
            foot_L_x = x + (stride - (leg_phase_L / 0.5) * 2 * stride) * facing
            foot_L_y = floor_y
        else:
            p = (leg_phase_L - 0.5) / 0.5
            foot_L_x = x + (-stride + p * 2 * stride) * facing
            foot_L_y = floor_y - math.sin(p * math.pi) * lift

        # Right foot
        if leg_phase_R < 0.5:
            foot_R_x = x + (stride - (leg_phase_R / 0.5) * 2 * stride) * facing
            foot_R_y = floor_y
        else:
            p = (leg_phase_R - 0.5) / 0.5
            foot_R_x = x + (-stride + p * 2 * stride) * facing
            foot_R_y = floor_y - math.sin(p * math.pi) * lift
    else:
        hip_y = hip_base_y
        foot_L_x = x - 28 * facing
        foot_L_y = floor_y
        foot_R_x = x + 28 * facing
        foot_R_y = floor_y

    # Floor shadow
    draw.ellipse([x - 105, floor_y - 18, x + 105, floor_y + 22], fill=(22, 16, 12, 160))

    # Leg IK
    k_L_x, k_L_y = solve_ik_2segment(x - 20 * facing, hip_y, foot_L_x, foot_L_y, 120, 120, bend_dir=facing)
    k_R_x, k_R_y = solve_ik_2segment(x + 20 * facing, hip_y, foot_R_x, foot_R_y, 120, 120, bend_dir=facing)

    # Draw Back Leg
    draw.line([x - 20 * facing, hip_y, k_L_x, k_L_y], fill=c_pants, width=32)
    draw.line([k_L_x, k_L_y, foot_L_x, foot_L_y - 6], fill=c_pants, width=28)
    draw.rounded_rectangle([min(foot_L_x - 18 * facing, foot_L_x + 30 * facing), foot_L_y - 20, max(foot_L_x - 18 * facing, foot_L_x + 30 * facing), foot_L_y], radius=8, fill=c_shoes)

    # Torso
    breath_y = math.sin(frame_num * 0.1) * 3
    torso_top_y = hip_y - 240 + breath_y
    draw.rounded_rectangle([x - 65, torso_top_y, x + 65, hip_y + 15], radius=16, fill=c_jacket)
    draw.polygon([(x - 20, torso_top_y), (x + 20, torso_top_y), (x, torso_top_y + 75)], fill=c_shirt)

    # Draw Front Leg
    draw.line([x + 20 * facing, hip_y, k_R_x, k_R_y], fill=c_pants, width=32)
    draw.line([k_R_x, k_R_y, foot_R_x, foot_R_y - 6], fill=c_pants, width=28)
    draw.rounded_rectangle([min(foot_R_x - 18 * facing, foot_R_x + 30 * facing), foot_R_y - 20, max(foot_R_x - 18 * facing, foot_R_x + 30 * facing), foot_R_y], radius=8, fill=c_shoes)

    # Head & Face
    neck_y = torso_top_y - 45
    draw.rectangle([x - 18, neck_y, x + 18, torso_top_y + 8], fill=c_skin)
    head_cy = neck_y - 65
    draw.ellipse([x - 52, head_cy - 68, x + 52, head_cy + 68], fill=c_skin)
    draw.ellipse([x - 56, head_cy - 84, x + 56, head_cy - 12], fill=c_hair)
    draw.arc([x - 54, head_cy - 64, x + 54, head_cy + 20], start=160, end=380, fill=c_hair, width=20)

    # Eyes
    blink = (frame_num % 85) in [82, 83, 84]
    eye_y = head_cy - 12
    if blink:
        draw.line([x - 28, eye_y, x - 10, eye_y], fill=(42, 22, 12), width=4)
        draw.line([x + 10, eye_y, x + 28, eye_y], fill=(42, 22, 12), width=4)
    else:
        draw.ellipse([x - 30, eye_y - 12, x - 10, eye_y + 12], fill=(255, 255, 255))
        draw.ellipse([x - 22, eye_y - 7, x - 12, eye_y + 7], fill=(42, 25, 18))
        draw.ellipse([x + 10, eye_y - 12, x + 30, eye_y + 12], fill=(255, 255, 255))
        draw.ellipse([x + 18, eye_y - 7, x + 28, eye_y + 7], fill=(42, 25, 18))

    # Eyebrows
    draw.line([x - 32, eye_y - 20, x - 8, eye_y - 18], fill=c_hair, width=4)
    draw.line([x + 8, eye_y - 18, x + 32, eye_y - 20], fill=c_hair, width=4)

    # Mouth Visemes
    mouth_y = head_cy + 36
    if mouth == "rest":
        draw.arc([x - 16, mouth_y - 5, x + 16, mouth_y + 9], start=20, end=160, fill=(160, 68, 58), width=4)
    elif mouth == "open_a":
        draw.ellipse([x - 14, mouth_y - 8, x + 14, mouth_y + 14], fill=(78, 22, 22))
        draw.rectangle([x - 10, mouth_y - 7, x + 10, mouth_y], fill=(255, 255, 255))
    elif mouth == "open_e":
        draw.rounded_rectangle([x - 18, mouth_y - 6, x + 18, mouth_y + 10], radius=4, fill=(78, 22, 22))
        draw.rectangle([x - 14, mouth_y - 5, x + 14, mouth_y + 1], fill=(255, 255, 255))
    elif mouth == "open_o":
        draw.ellipse([x - 9, mouth_y - 8, x + 9, mouth_y + 12], fill=(78, 22, 22))

    # Arms
    shoulder_y = torso_top_y + 35
    sh_L_x = x - 60
    sh_R_x = x + 60
    if gesture == "gesturing_both":
        w_L_x = sh_L_x - 65
        w_L_y = shoulder_y + 35 + math.sin(frame_num * 0.12) * 8
        w_R_x = sh_R_x + 65
        w_R_y = shoulder_y + 35 + math.cos(frame_num * 0.12) * 8
        draw.line([sh_L_x, shoulder_y, w_L_x, w_L_y], fill=c_jacket, width=26)
        draw.line([sh_R_x, shoulder_y, w_R_x, w_R_y], fill=c_jacket, width=26)
        draw.ellipse([w_L_x - 12, w_L_y - 12, w_L_x + 12, w_L_y + 12], fill=c_skin)
        draw.ellipse([w_R_x - 12, w_R_y - 12, w_R_x + 12, w_R_y + 12], fill=c_skin)
    elif gesture == "holding_tablet":
        draw.line([sh_L_x, shoulder_y, x - 25, shoulder_y + 80], fill=c_jacket, width=26)
        draw.line([sh_R_x, shoulder_y, x + 25, shoulder_y + 80], fill=c_jacket, width=26)
        # Tablet
        draw.rounded_rectangle([x - 45, shoulder_y + 40, x + 45, shoulder_y + 120], radius=6, fill=(35, 40, 48))
        draw.rounded_rectangle([x - 40, shoulder_y + 45, x + 40, shoulder_y + 115], radius=4, fill=(80, 140, 210))
    else: # idle
        draw.line([sh_L_x, shoulder_y, sh_L_x - 12, shoulder_y + 140], fill=c_jacket, width=26)
        draw.line([sh_R_x, shoulder_y, sh_R_x + 12, shoulder_y + 140], fill=c_jacket, width=26)
        draw.ellipse([sh_L_x - 20, shoulder_y + 135, sh_L_x, shoulder_y + 155], fill=c_skin)
        draw.ellipse([sh_R_x, shoulder_y + 135, sh_R_x + 20, shoulder_y + 155], fill=c_skin)


def draw_mr_higgins(draw, x, y, frame_num, mouth="rest", facing=-1, gesture="idle"):
    c_skin = (243, 210, 193)
    c_hair = (145, 148, 152) # Silver grey
    c_apron = (120, 35, 45)  # Maroon apron
    c_shirt = (235, 230, 220)
    c_pants = (50, 45, 40)
    c_shoes = (55, 38, 25)

    floor_y = y
    hip_y = floor_y - 230
    draw.ellipse([x - 100, floor_y - 18, x + 100, floor_y + 22], fill=(22, 16, 12, 160))

    # Legs
    draw.line([x - 22, hip_y, x - 26, floor_y - 10], fill=c_pants, width=30)
    draw.line([x + 22, hip_y, x + 26, floor_y - 10], fill=c_pants, width=30)
    draw.rounded_rectangle([x - 48, floor_y - 20, x - 8, floor_y], radius=8, fill=c_shoes)
    draw.rounded_rectangle([x + 8, floor_y - 20, x + 48, floor_y], radius=8, fill=c_shoes)

    # Torso & Apron
    torso_top_y = hip_y - 235
    draw.rounded_rectangle([x - 70, torso_top_y, x + 70, hip_y + 25], radius=16, fill=c_shirt)
    draw.rounded_rectangle([x - 55, torso_top_y + 40, x + 55, hip_y + 45], radius=12, fill=c_apron)
    draw.line([x - 30, torso_top_y, x - 25, torso_top_y + 40], fill=c_apron, width=8)
    draw.line([x + 30, torso_top_y, x + 25, torso_top_y + 40], fill=c_apron, width=8)

    # Head
    neck_y = torso_top_y - 42
    draw.rectangle([x - 18, neck_y, x + 18, torso_top_y + 8], fill=c_skin)
    head_cy = neck_y - 65
    draw.ellipse([x - 52, head_cy - 65, x + 52, head_cy + 65], fill=c_skin)

    # Silver Hair Side-part
    draw.ellipse([x - 56, head_cy - 78, x + 56, head_cy - 12], fill=c_hair)
    draw.arc([x - 54, head_cy - 60, x + 54, head_cy + 15], start=160, end=380, fill=c_hair, width=18)

    # Glasses & Eyes
    eye_y = head_cy - 12
    draw.rectangle([x - 32, eye_y - 12, x - 10, eye_y + 12], outline=(180, 140, 60), width=3, fill=(255, 255, 255, 200))
    draw.rectangle([x + 10, eye_y - 12, x + 32, eye_y + 12], outline=(180, 140, 60), width=3, fill=(255, 255, 255, 200))
    draw.line([x - 10, eye_y, x + 10, eye_y], fill=(180, 140, 60), width=3)
    draw.ellipse([x - 24, eye_y - 5, x - 16, eye_y + 5], fill=(50, 45, 40))
    draw.ellipse([x + 16, eye_y - 5, x + 24, eye_y + 5], fill=(50, 45, 40))

    # Mustache
    draw.ellipse([x - 26, head_cy + 22, x + 26, head_cy + 38], fill=c_hair)

    # Mouth
    mouth_y = head_cy + 42
    if mouth in ["open_a", "open_e", "open_o"]:
        draw.ellipse([x - 12, mouth_y - 4, x + 12, mouth_y + 10], fill=(70, 20, 20))
    else:
        draw.line([x - 14, mouth_y, x + 14, mouth_y], fill=(150, 60, 50), width=3)

    # Arms
    shoulder_y = torso_top_y + 35
    if gesture == "gesturing_shelf":
        draw.line([x - 60, shoulder_y, x - 130, shoulder_y + 20], fill=c_shirt, width=26)
        draw.ellipse([x - 145, shoulder_y + 10, x - 120, shoulder_y + 35], fill=c_skin)
        draw.line([x + 60, shoulder_y, x + 75, shoulder_y + 130], fill=c_shirt, width=26)
        draw.ellipse([x + 65, shoulder_y + 125, x + 85, shoulder_y + 145], fill=c_skin)
    else:
        draw.line([x - 60, shoulder_y, x - 72, shoulder_y + 135], fill=c_shirt, width=26)
        draw.line([x + 60, shoulder_y, x + 72, shoulder_y + 135], fill=c_shirt, width=26)


def draw_maya(draw, x, y, frame_num, mouth="rest", facing=1, gesture="idle"):
    c_skin = (141, 85, 36)     # Deep warm brown
    c_hair = (18, 13, 10)      # Black top bun
    c_jacket = (35, 145, 160)  # Turquoise jacket
    c_pants = (65, 80, 100)
    c_shoes = (235, 195, 45)   # Yellow sneakers

    floor_y = y
    hip_y = floor_y - 230
    draw.ellipse([x - 95, floor_y - 18, x + 95, floor_y + 22], fill=(22, 16, 12, 160))

    # Legs
    draw.line([x - 20, hip_y, x - 22, floor_y - 10], fill=c_pants, width=28)
    draw.line([x + 20, hip_y, x + 22, floor_y - 10], fill=c_pants, width=28)
    draw.rounded_rectangle([x - 42, floor_y - 20, x - 6, floor_y], radius=8, fill=c_shoes)
    draw.rounded_rectangle([x + 6, floor_y - 20, x + 42, floor_y], radius=8, fill=c_shoes)

    # Torso
    torso_top_y = hip_y - 230
    draw.rounded_rectangle([x - 58, torso_top_y, x + 58, hip_y + 10], radius=14, fill=c_jacket)

    # Head & Top Bun
    neck_y = torso_top_y - 42
    draw.rectangle([x - 16, neck_y, x + 16, torso_top_y + 8], fill=c_skin)
    head_cy = neck_y - 62
    draw.ellipse([x - 48, head_cy - 62, x + 48, head_cy + 62], fill=c_skin)
    # Braided top bun
    draw.ellipse([x - 30, head_cy - 105, x + 30, head_cy - 55], fill=c_hair)
    draw.arc([x - 50, head_cy - 60, x + 50, head_cy + 10], start=160, end=380, fill=c_hair, width=20)

    # Eyes
    eye_y = head_cy - 10
    draw.ellipse([x - 26, eye_y - 10, x - 8, eye_y + 10], fill=(255, 255, 255))
    draw.ellipse([x - 20, eye_y - 6, x - 10, eye_y + 6], fill=(25, 20, 18))
    draw.ellipse([x + 8, eye_y - 10, x + 26, eye_y + 10], fill=(255, 255, 255))
    draw.ellipse([x + 14, eye_y - 6, x + 24, eye_y + 6], fill=(25, 20, 18))

    # Mouth
    mouth_y = head_cy + 35
    if mouth in ["open_a", "open_e", "open_o"]:
        draw.ellipse([x - 12, mouth_y - 6, x + 12, mouth_y + 10], fill=(85, 25, 25))
    else:
        draw.arc([x - 14, mouth_y - 4, x + 14, mouth_y + 8], start=20, end=160, fill=(130, 45, 45), width=3)

    # Arms
    shoulder_y = torso_top_y + 35
    if gesture == "explaining":
        draw.line([x - 55, shoulder_y, x - 110, shoulder_y + 30], fill=c_jacket, width=24)
        draw.ellipse([x - 125, shoulder_y + 20, x - 100, shoulder_y + 45], fill=c_skin)
        draw.line([x + 55, shoulder_y, x + 110, shoulder_y + 30], fill=c_jacket, width=24)
        draw.ellipse([x + 100, shoulder_y + 20, x + 125, shoulder_y + 45], fill=c_skin)
    else:
        draw.line([x - 55, shoulder_y, x - 65, shoulder_y + 130], fill=c_jacket, width=24)
        draw.line([x + 55, shoulder_y, x + 65, shoulder_y + 130], fill=c_jacket, width=24)


# ─── MASTER PRODUCTION PIPELINE ──────────────────────────────────────────────

def render_movie_video(video_meta, dialogue_script, output_mp4, theme="boutique"):
    print(f"\n========================================================")
    print(f"PRODUCING: {video_meta['title']}")
    print(f"========================================================")
    
    kokoro = Kokoro(model_path=MODEL_PATH, voices_path=VOICES_PATH)
    wav_path = output_mp4.replace(".mp4", "_audio.wav")
    
    timing_data = generate_video_audio(kokoro, dialogue_script, wav_path)
    total_duration = timing_data["total_duration"]
    total_frames = int(total_duration * FPS)
    print(f"Audio synthesized: {total_duration:.2f}s | Rendering {total_frames} frames...")

    ffmpeg_cmd = [
        "ffmpeg", "-f", "rawvideo", "-vcodec", "rawvideo",
        "-s", f"{WIDTH}x{HEIGHT}", "-pix_fmt", "rgba", "-r", str(FPS),
        "-i", "-", "-i", wav_path,
        "-c:v", "libx264", "-preset", "fast", "-crf", "18",
        "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k",
        "-shortest", "-y", output_mp4
    ]

    pipe = subprocess.Popen(ffmpeg_cmd, stdin=subprocess.PIPE)
    sentences = timing_data["sentences"]

    for frame_idx in range(total_frames):
        current_time = frame_idx / FPS
        active_sent = None
        active_word = ""
        current_speaker = "Narrator"
        mouth_viseme = "rest"

        for s in sentences:
            if s["start"] <= current_time <= s["end"]:
                active_sent = s
                current_speaker = s["speaker"]
                for w in s["words"]:
                    if w["start"] <= current_time <= w["end"]:
                        active_word = w["word"].strip(".,!?:;\"'()")
                        break
                break

        # Dynamic viseme cycle
        if active_sent:
            cycle = frame_idx % 6
            mouth_viseme = "open_a" if cycle in [0, 1] else ("open_e" if cycle in [2, 3] else ("open_o" if cycle == 4 else "rest"))
        else:
            mouth_viseme = "rest"

        # Background
        img = Image.new("RGBA", (WIDTH, HEIGHT), (26, 36, 46, 255))
        draw = ImageDraw.Draw(img)
        glow = draw_retail_background(draw, frame_idx, theme=theme)
        img.alpha_composite(glow)
        draw = ImageDraw.Draw(img)

        # Staging based on video type
        if video_meta["type"] == "margin_mirage":
            # Marcus & Mr. Higgins
            marcus_mouth = mouth_viseme if current_speaker == "Marcus" else "rest"
            higgins_mouth = mouth_viseme if current_speaker == "Mr. Higgins" else "rest"
            marcus_gesture = "holding_tablet" if current_time < 9.0 else "gesturing_both"
            higgins_gesture = "gesturing_shelf" if current_speaker == "Mr. Higgins" else "idle"
            
            draw_marcus(draw, x=420, y=1320, frame_num=frame_idx, mode="stand", mouth=marcus_mouth, facing=1, gesture=marcus_gesture)
            draw_mr_higgins(draw, x=740, y=1320, frame_num=frame_idx, mouth=higgins_mouth, facing=-1, gesture=higgins_gesture)

        elif video_meta["type"] == "pricing_bias":
            # Educational animated demonstration: Marcus + Dynamic interactive price tag graphic
            marcus_mouth = mouth_viseme if current_speaker == "Narrator" else "rest"
            draw_marcus(draw, x=540, y=1320, frame_num=frame_idx, mode="stand", mouth=marcus_mouth, facing=1, gesture="gesturing_both")
            
            # Interactive Floating Demonstration Infographic
            if 3.5 <= current_time <= 14.5:
                # Floating pricing box inside safe area
                tag_y = 620 + int(math.sin(frame_idx * 0.08) * 8)
                draw.rounded_rectangle([220, tag_y - 120, 860, tag_y + 120], radius=24, fill=(16, 24, 36, 240), outline=(235, 180, 35), width=4)
                
                # Big animated $9.99 vs $10.00
                glow_left_digit = (255, 230, 20) if current_time > 6.0 else (255, 255, 255)
                draw.text((270, tag_y - 85), "$", font=TITLE_FONT, fill=(180, 190, 200))
                draw.text((310, tag_y - 95), "9", font=ImageFont.truetype(FONT_PATH, 76), fill=glow_left_digit) # Anchor digit
                draw.text((370, tag_y - 85), ".99", font=TITLE_FONT, fill=(255, 255, 255))
                
                draw.text((540, tag_y - 85), "vs", font=TITLE_FONT, fill=(150, 160, 170))
                draw.text((630, tag_y - 85), "$10.00", font=TITLE_FONT, fill=(160, 170, 180))
                
                # Subtext banner
                draw.rounded_rectangle([250, tag_y + 35, 830, tag_y + 95], radius=12, fill=(35, 130, 75))
                draw.text((275, tag_y + 45), "+24% HIGHER PURCHASE CONVERSION", font=ImageFont.truetype(FONT_PATH, 32), fill=(255, 255, 255))

        elif video_meta["type"] == "discount_trap":
            # Marcus & Maya
            marcus_mouth = mouth_viseme if current_speaker == "Marcus" else "rest"
            maya_mouth = mouth_viseme if current_speaker == "Maya" else "rest"
            marcus_gesture = "gesturing_both" if current_speaker == "Marcus" else "idle"
            maya_gesture = "explaining" if current_speaker == "Maya" else "idle"

            draw_marcus(draw, x=380, y=1320, frame_num=frame_idx, mode="stand", mouth=marcus_mouth, facing=1, gesture=marcus_gesture)
            draw_maya(draw, x=700, y=1320, frame_num=frame_idx, mouth=maya_mouth, facing=-1, gesture=maya_gesture)

            # 30% OFF banner on wall
            draw.rounded_rectangle([420, 360, 660, 480], radius=16, fill=(220, 50, 40), outline=(255, 255, 255), width=4)
            draw.text((440, 380), "30% OFF", font=ImageFont.truetype(FONT_PATH, 48), fill=(255, 255, 255))
            draw.text((455, 435), "SALE", font=ImageFont.truetype(FONT_PATH, 34), fill=(255, 230, 20))

        # Safe wrapped subtitles
        if active_sent:
            draw_safe_subtitles(img, active_sent["text"], active_word)

        pipe.stdin.write(img.tobytes())

    pipe.stdin.close()
    pipe.wait()
    print(f"SUCCESS: Rendered {output_mp4} ({total_duration:.2f}s)")


# ─── MAIN EXECUTION ──────────────────────────────────────────────────────────

def main():
    # VIDEO 1: Animated Movie-Style (Morning 6:00 AM)
    v1_meta = {
        "title": "The 40% Margin Mirage",
        "type": "margin_mirage",
        "due_at": "2026-11-22T06:00:00+03:00"
    }
    v1_script = [
        {"speaker": "Narrator", "voice": "am_adam", "text": "Every Friday at 6 AM, Marcus calculated his weekly store sales."},
        {"speaker": "Marcus", "voice": "am_eric", "text": "Look at these numbers Mr. Higgins! Over fifty thousand in revenue!"},
        {"speaker": "Mr. Higgins", "voice": "bm_george", "text": "Sales are easy, Marcus. Look at what you paid to stock those shelves."},
        {"speaker": "Marcus", "voice": "am_eric", "text": "Wait... where did all the cash go?"},
        {"speaker": "Narrator", "voice": "am_adam", "text": "That is the trap. Revenue makes you feel rich. Working capital tells the truth."}
    ]
    v1_out = os.path.join(OUTPUT_DIR, "video_1_margin_mirage_6am.mp4")
    if os.path.exists(v1_out) and os.path.getsize(v1_out) > 500000:
        print(f"Video 1 already rendered: {v1_out}, skipping...")
    else:
        render_movie_video(v1_meta, v1_script, v1_out, theme="backroom")

    # VIDEO 2: Educational Concept Film (Lunch 12:30 PM)
    v2_meta = {
        "title": "The Left-Digit Pricing Bias",
        "type": "pricing_bias",
        "due_at": "2026-11-22T12:30:00+03:00"
    }
    v2_script = [
        {"speaker": "Narrator", "voice": "am_michael", "text": "Why do major retailers price items at nine ninety-nine instead of ten dollars?"},
        {"speaker": "Narrator", "voice": "am_michael", "text": "It is not to give you one cent of change."},
        {"speaker": "Narrator", "voice": "am_michael", "text": "The human brain processes numbers from left to right in milliseconds."},
        {"speaker": "Narrator", "voice": "am_michael", "text": "When you see nine ninety-nine, your brain anchors on the nine before reading the rest."},
        {"speaker": "Narrator", "voice": "am_michael", "text": "That one cent difference increases purchase conversion by over twenty-four percent."},
        {"speaker": "Narrator", "voice": "am_michael", "text": "In retail, psychology always beats pure math."}
    ]
    v2_out = os.path.join(OUTPUT_DIR, "video_2_pricing_bias_lunch.mp4")
    render_movie_video(v2_meta, v2_script, v2_out, theme="boutique")

    # VIDEO 3: Animated Movie-Style (Evening 6:00 PM)
    v3_meta = {
        "title": "The Discount Death Spiral",
        "type": "discount_trap",
        "due_at": "2026-11-22T18:00:00+03:00"
    }
    v3_script = [
        {"speaker": "Narrator", "voice": "am_michael", "text": "Marcus thought launching a thirty percent storewide discount would save his slow season."},
        {"speaker": "Marcus", "voice": "am_eric", "text": "If we slash prices, customers will flood the store!"},
        {"speaker": "Maya", "voice": "af_bella", "text": "Marcus, think about it! We have to sell twice as much just to break even!"},
        {"speaker": "Marcus", "voice": "am_eric", "text": "Wait... a thirty percent cut eats our entire net profit?"},
        {"speaker": "Narrator", "voice": "am_michael", "text": "A discount does not just cut your price. It cuts directly into your survival margin."}
    ]
    v3_out = os.path.join(OUTPUT_DIR, "video_3_discount_trap_6pm.mp4")
    render_movie_video(v3_meta, v3_script, v3_out, theme="boutique")

    print("\nALL THREE VIDEOS GENERATED SUCCESSFULLY!")

if __name__ == "__main__":
    main()

