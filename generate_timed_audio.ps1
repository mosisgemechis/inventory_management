Add-Type -AssemblyName System.Speech
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
$synth.SelectVoiceByHints([System.Speech.Synthesis.VoiceGender]::Male)
$synth.Rate = 0
$synth.SetOutputToWaveFile("C:\projects\inventory_management\narration_timed.wav")

$words = New-Object System.Collections.ArrayList

Register-ObjectEvent -InputObject $synth -EventName SpeakProgress -Action {
    $wordData = [PSCustomObject]@{
        Word = $Event.SourceEventArgs.Text
        Time = [math]::Round($Event.SourceEventArgs.AudioPosition.TotalSeconds, 3)
        Duration = [math]::Round($Event.SourceEventArgs.Duration.TotalSeconds, 3)
    }
    [void]$words.Add($wordData)
} | Out-Null

$script = "Most businesses do not fail because they lack customers. A busy store does not necessarily mean a profitable store. Revenue tells you how much money came in. Profit tells you how much you actually kept. And those are two very different stories."

$synth.Speak($script)
$synth.Dispose()

$words | ConvertTo-Json | Set-Content "C:\projects\inventory_management\word_timings.json"
Write-Output "Word count captured: $($words.Count)"

