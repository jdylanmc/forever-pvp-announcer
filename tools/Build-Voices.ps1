param(
    [string] $Voice = 'Microsoft David Desktop - English (United States)'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$python = Join-Path $root '.venv\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $python)) {
    throw 'Create .venv and install requirements-dev.txt before building voices.'
}
$media = Join-Path $root 'Media'
New-Item -ItemType Directory -Path $media -Force | Out-Null
$speaker = New-Object -ComObject SAPI.SpVoice
$chosen = @($speaker.GetVoices() | Where-Object { $_.GetDescription() -eq $Voice })
if ($chosen.Count -ne 1) { throw "Installed SAPI voice not found: $Voice" }
$speaker.Voice = $chosen[0]
$speaker.Rate = -1
$lines = [ordered]@{
    gank = 'No honor. No mercy.'
    double = 'Double kill!'
    triple = 'Triple kill!'
    multi = 'The slaughter continues!'
    giant = 'Giant slayer!'
    revenge = 'Revenge is yours!'
    undead = 'Back to the grave!'
    tauren = 'Timber!'
    battleground = 'The battleground awaits!'
    warsong = 'Warsong Gulch. Let the battle begin!'
    arathi = 'Arathi Basin. Claim the battlefield!'
    alterac = 'Alterac Valley. Prepare for war!'
}
$original = $speaker.AudioOutputStream
try {
    foreach ($entry in $lines.GetEnumerator()) {
        $wav = Join-Path $media ($entry.Key + '.wav')
        $stream = New-Object -ComObject SAPI.SpFileStream
        $stream.Format.Type = 22 # 22.05 kHz, 16-bit, mono PCM.
        try {
            $stream.Open($wav, 3)
            $speaker.AudioOutputStream = $stream
            [void] $speaker.Speak($entry.Value)
        }
        finally {
            $speaker.AudioOutputStream = $original
            $stream.Close()
            [void] [System.Runtime.InteropServices.Marshal]::ReleaseComObject($stream)
        }
        & $python (Join-Path $PSScriptRoot 'encode_voice.py') $wav
        if ($LASTEXITCODE -ne 0) { throw "MP3 encoding failed: $($entry.Key)" }
        Remove-Item -LiteralPath $wav
    }
}
finally {
    [void] [System.Runtime.InteropServices.Marshal]::ReleaseComObject($speaker)
}
Write-Output "Generated $($lines.Count) original placeholder lines with $Voice in $media"
