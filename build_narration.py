import os
import subprocess
import numpy as np
import soundfile as sf
import json

sentences = [
    "Most businesses do not fail because they lack customers.",
    "A busy store does not necessarily mean a profitable store.",
    "Revenue tells you how much money came in.",
    "Profit tells you how much you actually kept.",
    "And those are two very different stories."
]

temp_dir = r"C:\projects\inventory_management\temp_tts"
os.makedirs(temp_dir, exist_ok=True)

ps_script_path = os.path.join(temp_dir, "synth_batch.ps1")

ps_lines = [
    "Add-Type -AssemblyName System.Speech",
    "$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer",
    "$synth.SelectVoiceByHints([System.Speech.Synthesis.VoiceGender]::Male)",
    "$synth.Rate = 0"
]

wav_files = []
for i, sent in enumerate(sentences):
    wav_path = os.path.join(temp_dir, f"sent_{i}.wav").replace("\\", "/")
    wav_files.append(wav_path)
    ps_lines.append(f'$synth.SetOutputToWaveFile("{wav_path}")')
    # Escape single quotes in text
    clean_text = sent.replace("'", "''")
    ps_lines.append(f'$synth.Speak("{clean_text}")')

ps_lines.append("$synth.Dispose()")
ps_lines.append('Write-Output "SYNTH_DONE"')

with open(ps_script_path, "w", encoding="utf-8") as f:
    f.write("\n".join(ps_lines))

print("Synthesizing sentences...")
subprocess.run(["powershell", "-ExecutionPolicy", "Bypass", "-File", ps_script_path], check=True)

# Combine and compute timing
combined_audio = []
sample_rate = 22050
pause_dur = 0.35 # 350ms pause per director guidelines
pause_samples = int(sample_rate * pause_dur)
pause_array = None

current_time = 0.5 # Start with 500ms lead-in
combined_audio.append(np.zeros(int(sample_rate * current_time), dtype=np.float32))

sentence_timings = []

for i, sent in enumerate(sentences):
    wav_path = os.path.join(temp_dir, f"sent_{i}.wav")
    data, sr = sf.read(wav_path, dtype='float32')
    sample_rate = sr
    if pause_array is None:
        pause_samples = int(sr * pause_dur)
        pause_array = np.zeros(pause_samples, dtype=np.float32)

    dur = len(data) / sr
    start_t = current_time
    end_t = start_t + dur
    
    # Word approximation within sentence
    words = sent.split()
    total_chars = sum(len(w) for w in words)
    word_start = start_t
    word_list = []
    for w in words:
        w_dur = (len(w) / total_chars) * dur
        word_list.append({
            "word": w,
            "start": round(word_start, 3),
            "end": round(word_start + w_dur, 3)
        })
        word_start += w_dur

    sentence_timings.append({
        "index": i,
        "text": sent,
        "start": round(start_t, 3),
        "end": round(end_t, 3),
        "duration": round(dur, 3),
        "words": word_list
    })

    combined_audio.append(data)
    current_time = end_t

    # Add pause between sentences
    if i < len(sentences) - 1:
        combined_audio.append(pause_array)
        current_time += pause_dur

# Add trailing silence
tail_silence = 0.6
combined_audio.append(np.zeros(int(sample_rate * tail_silence), dtype=np.float32))
current_time += tail_silence

final_audio = np.concatenate(combined_audio)
out_wav = r"C:\projects\inventory_management\narration_master.wav"
sf.write(out_wav, final_audio, sample_rate)

timing_json = r"C:\projects\inventory_management\narration_timing.json"
with open(timing_json, "w", encoding="utf-8") as f:
    json.dump({
        "total_duration": round(current_time, 3),
        "sentences": sentence_timings
    }, f, indent=2)

print(f"Master narration saved: {out_wav} (Duration: {current_time:.2f}s)")
print(f"Timing JSON saved: {timing_json}")

