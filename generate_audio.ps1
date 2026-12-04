Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$synth.SelectVoiceByHints([System.Speech.Synthesis.VoiceGender]::Male)
$synth.Rate = 0
$synth.SetOutputToWaveFile("C:\projects\inventory_management\narration.wav")

$scriptText = "Most businesses do not fail because they lack customers. A busy store does not mean a profitable store. Revenue tells you how much money came in. Profit tells you what you actually kept. And those are two very different stories."
$synth.Speak($scriptText)
$synth.Dispose()
Write-Output "Narration generated successfully."

