import os
import sys
import json
import math
import subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFont

WIDTH = 1080
HEIGHT = 1920
FPS = 30

def solve_ik_2segment(hip_x, hip_y, foot_x, foot_y, l1, l2, bend_dir=1):
    """
    Two-segment Inverse Kinematics (Law of Cosines).
    Returns (knee_x, knee_y)
    """
    dx = foot_x - hip_x
    dy = foot_y - hip_y
    dist = math.hypot(dx, dy)
    dist = max(10, min(dist, l1 + l2 - 2)) # Clamp to reachable range
    
    # Angle of line from hip to foot
    base_angle = math.atan2(dy, dx)
    
    # Cosine rule for angle at hip
    cos_val = (l1**2 + dist**2 - l2**2) / (2 * l1 * dist)
    cos_val = max(-1.0, min(1.0, cos_val))
    alpha = math.acos(cos_val)
    
    knee_angle = base_angle + (alpha * bend_dir)
    knee_x = hip_x + l1 * math.cos(knee_angle)
    knee_y = hip_y + l1 * math.sin(knee_angle)
    return knee_x, knee_y

def draw_background(draw, frame_num):
    # Ceiling & upper wall
    draw.rectangle([0, 0, WIDTH, 1220], fill=(28, 38, 48))
    
    # Accent wooden slat panel in center
    slat_color = (68, 46, 30)
    slat_highlight = (88, 60, 40)
    for x in range(360, 740, 22):
        draw.rectangle([x, 220, x + 14, 1220], fill=slat_color)
        draw.line([x, 220, x, 1220], fill=slat_highlight, width=2)

    # Ambient customer silhouette in distant aisle (subtle physical life)
    cust_x = 420 + int(math.sin(frame_num * 0.03) * 60)
    draw.ellipse([cust_x - 15, 680, cust_x + 15, 715], fill=(20, 28, 35)) # head
    draw.rounded_rectangle([cust_x - 22, 715, cust_x + 22, 860], radius=8, fill=(24, 32, 40)) # torso
    draw.line([cust_x - 12, 860, cust_x - 12, 940], fill=(20, 28, 35), width=8) # legs
    draw.line([cust_x + 12, 860, cust_x + 12, 940], fill=(20, 28, 35), width=8)
    draw.rectangle([cust_x + 20, 840, cust_x + 75, 910], outline=(40, 50, 60), width=3) # shopping cart

    # Floor (warm hardwood perspective)
    floor_y = 1220
    draw.rectangle([0, floor_y, WIDTH, HEIGHT], fill=(42, 30, 20))
    for i in range(16):
        y = floor_y + i * 48
        draw.line([0, y, WIDTH, y], fill=(32, 22, 14), width=2)
    for x in range(-200, WIDTH + 400, 110):
        draw.line([x, floor_y, x + int((x - WIDTH//2) * 2.2), HEIGHT], fill=(36, 25, 16), width=2)

    # Large Retail Shelving on Left
    draw.rectangle([50, 280, 310, 1280], fill=(115, 80, 50)) # back & frame
    for s_idx, shelf_y in enumerate([460, 650, 840, 1030, 1220]):
        draw.rectangle([40, shelf_y, 320, shelf_y + 18], fill=(145, 100, 62))
        # Packaged inventory items
        for px in range(60, 290, 46):
            c_idx = (px * (s_idx + 1)) % 5
            box_palette = [
                (215, 65, 45),   # Red
                (45, 130, 205),  # Cobalt Blue
                (235, 180, 35),  # Gold
                (45, 165, 95),   # Green
                (155, 65, 145)   # Purple
            ]
            draw.rectangle([px, shelf_y - 62, px + 34, shelf_y], fill=box_palette[c_idx])
            draw.rectangle([px + 5, shelf_y - 48, px + 29, shelf_y - 32], fill=(255, 255, 255, 190)) # label

    # Modern Checkout Counter on Right
    draw.rectangle([730, 790, 1050, 1260], fill=(135, 95, 60))
    draw.rectangle([710, 780, 1070, 820], fill=(235, 235, 240)) # White Marble counter
    draw.line([710, 820, 1070, 820], fill=(180, 180, 185), width=3)
    # POS Terminal Screen
    draw.rectangle([830, 660, 950, 780], fill=(35, 38, 44))
    draw.rectangle([840, 670, 940, 750], fill=(65, 125, 185)) # Screen on
    draw.line([890, 780, 890, 800], fill=(35, 38, 44), width=8) # stand
    # Small potted plant on counter
    draw.rectangle([970, 750, 1010, 790], fill=(185, 95, 65))
    draw.ellipse([960, 720, 1020, 760], fill=(55, 150, 75))

    # Hanging Pendant Lights
    for light_x in [300, 540, 780]:
        draw.line([light_x, 0, light_x, 210], fill=(20, 20, 20), width=4)
        draw.polygon([(light_x - 45, 250), (light_x + 45, 250), (light_x, 210)], fill=(32, 32, 32))

    # Soft ambient lighting overlay
    glow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    glow_draw = ImageDraw.Draw(glow)
    pulse = math.sin(frame_num * 0.05) * 4
    for light_x in [300, 540, 780]:
        glow_draw.polygon([
            (light_x, 250),
            (light_x - 180 + int(pulse), 1220),
            (light_x + 180 - int(pulse), 1220)
        ], fill=(255, 245, 200, 24))
    return glow

def draw_marcus_rig(draw, root_x, root_y, frame_num, mode="stand", mouth="rest", facing=1, gesture="idle", arm_reach_t=0.0, holding_box=False, eye_look=(0, 0)):
    """
    Master 2D IK Character Rig for Marcus:
    - 2-phase stance-and-swing foot planting
    - 2-segment arm and leg IK
    - Expressive face with blinks and viseme mouth shapes
    """
    c_skin = (245, 208, 169)
    c_hair = (55, 32, 18)
    c_jacket = (28, 48, 85)
    c_shirt = (242, 244, 248)
    c_pants = (42, 58, 80)
    c_shoes = (75, 45, 25)
    c_box = (215, 65, 45)

    floor_y = root_y
    leg_len1 = 120 # Hip to knee
    leg_len2 = 120 # Knee to ankle
    stride_half = 65
    step_lift = 32

    # Pelvic shock absorption
    hip_base_y = floor_y - 235
    if mode == "walk":
        walk_cycle = (frame_num * 0.12) % (2 * math.pi)
        pelvis_offset_y = math.sin(walk_cycle * 2) * 3.5
        hip_y = hip_base_y + pelvis_offset_y
        
        # Phase 0 to 1
        leg_phase_L = (frame_num * 0.06) % 1.0
        leg_phase_R = (leg_phase_L + 0.5) % 1.0

        # Left Foot Kinematics
        if leg_phase_L < 0.5:
            # Stance: planted firmly at floor_y
            f_norm = leg_phase_L / 0.5
            foot_L_x = root_x + (stride_half - f_norm * 2 * stride_half) * facing
            foot_L_y = floor_y
        else:
            # Swing: arching in air
            f_norm = (leg_phase_L - 0.5) / 0.5
            foot_L_x = root_x + (-stride_half + f_norm * 2 * stride_half) * facing
            foot_L_y = floor_y - math.sin(f_norm * math.pi) * step_lift

        # Right Foot Kinematics
        if leg_phase_R < 0.5:
            # Stance
            f_norm = leg_phase_R / 0.5
            foot_R_x = root_x + (stride_half - f_norm * 2 * stride_half) * facing
            foot_R_y = floor_y
        else:
            # Swing
            f_norm = (leg_phase_R - 0.5) / 0.5
            foot_R_x = root_x + (-stride_half + f_norm * 2 * stride_half) * facing
            foot_R_y = floor_y - math.sin(f_norm * math.pi) * step_lift
    else:
        # Standing firm
        hip_y = hip_base_y
        foot_L_x = root_x - 30 * facing
        foot_L_y = floor_y
        foot_R_x = root_x + 30 * facing
        foot_R_y = floor_y

    # Floor shadow follows root_x
    draw.ellipse([root_x - 110, floor_y - 18, root_x + 110, floor_y + 22], fill=(22, 16, 12, 160))

    hip_L_x = root_x - 22 * facing
    hip_R_x = root_x + 22 * facing

    # Solve Leg IK
    knee_L_x, knee_L_y = solve_ik_2segment(hip_L_x, hip_y, foot_L_x, foot_L_y, leg_len1, leg_len2, bend_dir=facing)
    knee_R_x, knee_R_y = solve_ik_2segment(hip_R_x, hip_y, foot_R_x, foot_R_y, leg_len1, leg_len2, bend_dir=facing)

    # Draw Back Leg (Left)
    draw.line([hip_L_x, hip_y, knee_L_x, knee_L_y], fill=c_pants, width=32)
    draw.line([knee_L_x, knee_L_y, foot_L_x, foot_L_y - 6], fill=c_pants, width=28)
    foot_L_x0 = min(foot_L_x - 18 * facing, foot_L_x + 32 * facing)
    foot_L_x1 = max(foot_L_x - 18 * facing, foot_L_x + 32 * facing)
    draw.rounded_rectangle([foot_L_x0, foot_L_y - 20, foot_L_x1, foot_L_y], radius=8, fill=c_shoes)

    # Torso (Tailored Jacket)
    breath_y = math.sin(frame_num * 0.1) * 3
    torso_top_y = hip_y - 240 + breath_y
    draw.rounded_rectangle([root_x - 65, torso_top_y, root_x + 65, hip_y + 15], radius=16, fill=c_jacket)
    # White V-Neck
    draw.polygon([(root_x - 20, torso_top_y), (root_x + 20, torso_top_y), (root_x, torso_top_y + 75)], fill=c_shirt)

    # Draw Front Leg (Right)
    draw.line([hip_R_x, hip_y, knee_R_x, knee_R_y], fill=c_pants, width=32)
    draw.line([knee_R_x, knee_R_y, foot_R_x, foot_R_y - 6], fill=c_pants, width=28)
    foot_R_x0 = min(foot_R_x - 18 * facing, foot_R_x + 32 * facing)
    foot_R_x1 = max(foot_R_x - 18 * facing, foot_R_x + 32 * facing)
    draw.rounded_rectangle([foot_R_x0, foot_R_y - 20, foot_R_x1, foot_R_y], radius=8, fill=c_shoes)

    # Neck & Head
    neck_y = torso_top_y - 45
    draw.rectangle([root_x - 18, neck_y, root_x + 18, torso_top_y + 8], fill=c_skin)

    head_cy = neck_y - 65
    draw.ellipse([root_x - 52, head_cy - 68, root_x + 52, head_cy + 68], fill=c_skin)

    # Hair (Styled Dark Brown Crop)
    draw.ellipse([root_x - 56, head_cy - 84, root_x + 56, head_cy - 12], fill=c_hair)
    draw.arc([root_x - 54, head_cy - 64, root_x + 54, head_cy + 20], start=160, end=380, fill=c_hair, width=20)

    # Eyes & Expressions
    blink = (frame_num % 85) in [82, 83, 84]
    eye_y = head_cy - 12
    eye_dx, eye_dy = eye_look
    if blink:
        draw.line([root_x - 28, eye_y, root_x - 10, eye_y], fill=(42, 22, 12), width=4)
        draw.line([root_x + 10, eye_y, root_x + 28, eye_y], fill=(42, 22, 12), width=4)
    else:
        # Left eye
        draw.ellipse([root_x - 30, eye_y - 12, root_x - 10, eye_y + 12], fill=(255, 255, 255))
        draw.ellipse([root_x - 23 + eye_dx, eye_y - 7 + eye_dy, root_x - 13 + eye_dx, eye_y + 7 + eye_dy], fill=(42, 25, 18))
        draw.ellipse([root_x - 20 + eye_dx, eye_y - 5 + eye_dy, root_x - 16 + eye_dx, eye_y - 1 + eye_dy], fill=(255, 255, 255))
        # Right eye
        draw.ellipse([root_x + 10, eye_y - 12, root_x + 30, eye_y + 12], fill=(255, 255, 255))
        draw.ellipse([root_x + 17 + eye_dx, eye_y - 7 + eye_dy, root_x + 27 + eye_dx, eye_y + 7 + eye_dy], fill=(42, 25, 18))
        draw.ellipse([root_x + 20 + eye_dx, eye_y - 5 + eye_dy, root_x + 24 + eye_dx, eye_y - 1 + eye_dy], fill=(255, 255, 255))

    # Eyebrows
    draw.line([root_x - 32, eye_y - 20, root_x - 8, eye_y - 18], fill=c_hair, width=4)
    draw.line([root_x + 8, eye_y - 18, root_x + 32, eye_y - 20], fill=c_hair, width=4)

    # Nose
    draw.line([root_x, eye_y - 2, root_x + 4 * facing, eye_y + 16], fill=(215, 175, 140), width=3)
    draw.line([root_x + 4 * facing, eye_y + 16, root_x - 2 * facing, eye_y + 18], fill=(215, 175, 140), width=3)

    # Mouth Visemes
    mouth_y = head_cy + 36
    if mouth == "rest":
        draw.arc([root_x - 16, mouth_y - 5, root_x + 16, mouth_y + 9], start=20, end=160, fill=(160, 68, 58), width=4)
    elif mouth == "open_a":
        draw.ellipse([root_x - 14, mouth_y - 8, root_x + 14, mouth_y + 14], fill=(78, 22, 22))
        draw.rectangle([root_x - 10, mouth_y - 7, root_x + 10, mouth_y], fill=(255, 255, 255)) # teeth
    elif mouth == "open_e":
        draw.rounded_rectangle([root_x - 18, mouth_y - 6, root_x + 18, mouth_y + 10], radius=4, fill=(78, 22, 22))
        draw.rectangle([root_x - 14, mouth_y - 5, root_x + 14, mouth_y + 1], fill=(255, 255, 255))
    elif mouth == "open_o":
        draw.ellipse([root_x - 9, mouth_y - 8, root_x + 9, mouth_y + 12], fill=(78, 22, 22))

    # Arms and Gestures
    shoulder_y = torso_top_y + 35
    sh_L_x = root_x - 60
    sh_R_x = root_x + 60
    arm_len1 = 95
    arm_len2 = 95

    if mode == "walk":
        # Arm swing counter-phase with legs
        swing_angle = math.sin((frame_num * 0.06) * 2 * math.pi) * 0.5
        # Left arm
        w_L_x = sh_L_x - math.sin(swing_angle) * 120
        w_L_y = shoulder_y + math.cos(swing_angle) * 120
        e_L_x, e_L_y = solve_ik_2segment(sh_L_x, shoulder_y, w_L_x, w_L_y, arm_len1, arm_len2, bend_dir=-1)
        draw.line([sh_L_x, shoulder_y, e_L_x, e_L_y], fill=c_jacket, width=28)
        draw.line([e_L_x, e_L_y, w_L_x, w_L_y], fill=c_jacket, width=24)
        draw.ellipse([w_L_x - 12, w_L_y - 12, w_L_x + 12, w_L_y + 12], fill=c_skin)

        # Right arm (if not reaching)
        if arm_reach_t <= 0.0:
            w_R_x = sh_R_x + math.sin(swing_angle) * 120
            w_R_y = shoulder_y + math.cos(swing_angle) * 120
            e_R_x, e_R_y = solve_ik_2segment(sh_R_x, shoulder_y, w_R_x, w_R_y, arm_len1, arm_len2, bend_dir=1)
            draw.line([sh_R_x, shoulder_y, e_R_x, e_R_y], fill=c_jacket, width=28)
            draw.line([e_R_x, e_R_y, w_R_x, w_R_y], fill=c_jacket, width=24)
            draw.ellipse([w_R_x - 12, w_R_y - 12, w_R_x + 12, w_R_y + 12], fill=c_skin)
        else:
            # Reaching toward shelf target (x=330, y=820)
            target_x = 330
            target_y = 820
            hand_x = sh_R_x + (target_x - sh_R_x) * arm_reach_t
            hand_y = (shoulder_y + 80) + (target_y - (shoulder_y + 80)) * arm_reach_t
            e_R_x, e_R_y = solve_ik_2segment(sh_R_x, shoulder_y, hand_x, hand_y, arm_len1, arm_len2, bend_dir=1)
            draw.line([sh_R_x, shoulder_y, e_R_x, e_R_y], fill=c_jacket, width=28)
            draw.line([e_R_x, e_R_y, hand_x, hand_y], fill=c_jacket, width=24)
            draw.ellipse([hand_x - 12, hand_y - 12, hand_x + 12, hand_y + 12], fill=c_skin)
    elif gesture == "holding_box":
        # Holding prop box in front
        box_x = root_x
        box_y = shoulder_y + 70
        draw.line([sh_L_x, shoulder_y, box_x - 45, box_y + 10], fill=c_jacket, width=28)
        draw.line([sh_R_x, shoulder_y, box_x + 45, box_y + 10], fill=c_jacket, width=28)
        # Prop Box parented to hands
        draw.rectangle([box_x - 55, box_y - 45, box_x + 55, box_y + 45], fill=c_box)
        draw.rectangle([box_x - 38, box_y - 20, box_x + 38, box_y + 20], fill=(255, 255, 255, 210)) # label
        # Hands grasping box sides
        draw.ellipse([box_x - 62, box_y - 12, box_x - 40, box_y + 18], fill=c_skin)
        draw.ellipse([box_x + 40, box_y - 12, box_x + 62, box_y + 18], fill=c_skin)
    elif gesture == "gesturing_both":
        # Open conversational hand gesture
        w_L_x = sh_L_x - 70
        w_L_y = shoulder_y + 40 + math.sin(frame_num * 0.12) * 10
        w_R_x = sh_R_x + 70
        w_R_y = shoulder_y + 40 + math.cos(frame_num * 0.12) * 10
        e_L_x, e_L_y = solve_ik_2segment(sh_L_x, shoulder_y, w_L_x, w_L_y, arm_len1, arm_len2, bend_dir=-1)
        e_R_x, e_R_y = solve_ik_2segment(sh_R_x, shoulder_y, w_R_x, w_R_y, arm_len1, arm_len2, bend_dir=1)
        draw.line([sh_L_x, shoulder_y, e_L_x, e_L_y], fill=c_jacket, width=28)
        draw.line([e_L_x, e_L_y, w_L_x, w_L_y], fill=c_jacket, width=24)
        draw.ellipse([w_L_x - 14, w_L_y - 14, w_L_x + 14, w_L_y + 14], fill=c_skin)
        draw.line([sh_R_x, shoulder_y, e_R_x, e_R_y], fill=c_jacket, width=28)
        draw.line([e_R_x, e_R_y, w_R_x, w_R_y], fill=c_jacket, width=24)
        draw.ellipse([w_R_x - 14, w_R_y - 14, w_R_x + 14, w_R_y + 14], fill=c_skin)
    else: # idle standing
        draw.line([sh_L_x, shoulder_y, sh_L_x - 12, shoulder_y + 145], fill=c_jacket, width=28)
        draw.line([sh_R_x, shoulder_y, sh_R_x + 12, shoulder_y + 145], fill=c_jacket, width=28)
        draw.ellipse([sh_L_x - 22, shoulder_y + 140, sh_L_x - 2, shoulder_y + 160], fill=c_skin)
        draw.ellipse([sh_R_x + 2, shoulder_y + 140, sh_R_x + 22, shoulder_y + 160], fill=c_skin)

def draw_subtitles(img, subtitle_data, current_time):
    if not subtitle_data:
        return
    text = subtitle_data["text"]
    active_word = subtitle_data["active_word"]

    font_path = r"C:\Windows\Fonts\segoeuib.ttf"
    font = ImageFont.truetype(font_path, 44)
    draw = ImageDraw.Draw(img)

    words = text.split()
    total_w = sum(draw.textlength(w + " ", font=font) for w in words)
    
    pill_h = 92
    pill_w = min(WIDTH - 120, total_w + 70)
    pill_x1 = (WIDTH - pill_w) // 2
    pill_y1 = 1440
    pill_x2 = pill_x1 + pill_w
    pill_y2 = pill_y1 + pill_h

    # Dark translucent pill inside safe zone
    overlay = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    ov_draw = ImageDraw.Draw(overlay)
    ov_draw.rounded_rectangle([pill_x1, pill_y1, pill_x2, pill_y2], radius=24, fill=(12, 18, 28, 225))
    img.alpha_composite(overlay)

    draw = ImageDraw.Draw(img)
    cur_x = pill_x1 + 35
    cur_y = pill_y1 + 22
    for w in words:
        clean_w = w.strip(".,!?")
        is_active = (clean_w.lower() == active_word.lower())
        color = (255, 225, 20) if is_active else (255, 255, 255)
        # Drop shadow
        draw.text((cur_x + 2, cur_y + 2), w + " ", font=font, fill=(0, 0, 0, 190))
        draw.text((cur_x, cur_y), w + " ", font=font, fill=color)
        cur_x += draw.textlength(w + " ", font=font)

def main():
    timing_file = r"C:\projects\inventory_management\narration_timing.json"
    audio_file = r"C:\projects\inventory_management\narration_master.wav"
    output_video = r"C:\projects\inventory_management\gm_software_test_reel.mp4"

    with open(timing_file, "r", encoding="utf-8") as f:
        timing_data = json.load(f)

    total_duration = timing_data["total_duration"]
    total_frames = int(total_duration * FPS)
    print(f"Rendering {total_frames} frames ({total_duration:.2f}s) at {FPS} FPS...")

    # Launch FFmpeg subprocess with rawvideo stdin pipe
    ffmpeg_cmd = [
        "ffmpeg",
        "-f", "rawvideo",
        "-vcodec", "rawvideo",
        "-s", f"{WIDTH}x{HEIGHT}",
        "-pix_fmt", "rgba",
        "-r", str(FPS),
        "-i", "-",
        "-i", audio_file,
        "-c:v", "libx264",
        "-preset", "fast",
        "-crf", "18",
        "-pix_fmt", "yuv420p",
        "-c:a", "aac",
        "-b:a", "192k",
        "-shortest",
        "-y",
        output_video
    ]

    pipe = subprocess.Popen(ffmpeg_cmd, stdin=subprocess.PIPE)

    sentences = timing_data["sentences"]

    for frame_idx in range(total_frames):
        current_time = frame_idx / FPS
        
        # Determine active sentence and active word
        active_sent = None
        active_word = ""
        is_speaking = False
        mouth_viseme = "rest"

        for s in sentences:
            if s["start"] <= current_time <= s["end"]:
                active_sent = s
                is_speaking = True
                for w in s["words"]:
                    if w["start"] <= current_time <= w["end"]:
                        active_word = w["word"].strip(".,!?")
                        break
                break

        # Dynamic mouth animation when speaking
        if is_speaking:
            viseme_cycle = int(frame_idx % 6)
            if viseme_cycle in [0, 1]:
                mouth_viseme = "open_a"
            elif viseme_cycle in [2, 3]:
                mouth_viseme = "open_e"
            elif viseme_cycle in [4]:
                mouth_viseme = "open_o"
            else:
                mouth_viseme = "rest"
        else:
            mouth_viseme = "rest"

        # Frame setup
        img = Image.new("RGBA", (WIDTH, HEIGHT), (28, 38, 48, 255))
        draw = ImageDraw.Draw(img)
        glow = draw_background(draw, frame_idx)
        img.alpha_composite(glow)
        draw = ImageDraw.Draw(img)

        # 4 Cinematic Narrative Shots
        # Shot 1 (0.0s - 4.8s): Marcus by counter, looking thoughtful, looking up at audience
        if current_time < 4.8:
            eye_look = (0, 0) if current_time > 2.0 else (-4, 2)
            draw_marcus_rig(
                draw, root_x=680, root_y=1320, frame_num=frame_idx,
                mode="stand", mouth=mouth_viseme, facing=-1, gesture="idle",
                eye_look=eye_look
            )
        # Shot 2 (4.8s - 9.2s): Marcus walks across floor to shelf, reaches out, lifts box
        elif current_time < 9.2:
            walk_progress = (current_time - 4.8) / (9.2 - 4.8)
            # Walks from x=680 to x=400 near shelf
            marcus_x = 680 - int(walk_progress * 280)
            arm_reach = max(0.0, min(1.0, (walk_progress - 0.7) / 0.3))
            is_walking = walk_progress < 0.75
            draw_marcus_rig(
                draw, root_x=marcus_x, root_y=1320, frame_num=frame_idx,
                mode="walk" if is_walking else "stand",
                mouth=mouth_viseme, facing=-1,
                arm_reach_t=arm_reach,
                eye_look=(-3, 0)
            )
        # Shot 3 (9.2s - 14.2s): Marcus holds inventory box, inspects margin, points at viewer
        elif current_time < 14.2:
            draw_marcus_rig(
                draw, root_x=480, root_y=1320, frame_num=frame_idx,
                mode="stand", mouth=mouth_viseme, facing=1,
                gesture="holding_box",
                eye_look=(2, 0)
            )
        # Shot 4 (14.2s - end): Natural punchline beat, Marcus addresses audience with open arms
        else:
            draw_marcus_rig(
                draw, root_x=540, root_y=1320, frame_num=frame_idx,
                mode="stand", mouth=mouth_viseme, facing=1,
                gesture="gesturing_both",
                eye_look=(0, 0)
            )

        # Kinetic Subtitles
        if active_sent:
            draw_subtitles(img, {"text": active_sent["text"], "active_word": active_word}, current_time)

        # Pipe raw bytes to FFmpeg
        pipe.stdin.write(img.tobytes())

        if frame_idx % 60 == 0:
            print(f"Rendered {frame_idx}/{total_frames} frames ({frame_idx/total_frames*100:.1f}%)...")

    pipe.stdin.close()
    pipe.wait()
    print(f"\n[DONE] High-retention 2D animated film successfully rendered to: {output_video}")

if __name__ == "__main__":
    main()
