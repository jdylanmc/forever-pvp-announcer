$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$voices = @(Get-ChildItem -LiteralPath (Join-Path $root 'Media') -File |
    Where-Object { $_.Extension -in @('.mp3', '.ogg') } | Sort-Object Name)
if ($voices.Count -eq 0) { throw 'No addon media found.' }
$legacy = @('gank.mp3','double.mp3','triple.mp3','multi.mp3','giant.mp3','revenge.mp3',
    'undead.mp3','tauren.mp3','battleground.mp3','warsong.mp3','arathi.mp3','alterac.mp3')
$recordings = @()
foreach ($voice in $voices) {
    if ($voice.Name -notmatch '^[a-zA-Z0-9_.-]+$') {
        throw "Unsupported media catalog filename: $($voice.Name)"
    }
    $recordings += [PSCustomObject]@{ Name = $voice.Name
        Hash = (Get-FileHash -LiteralPath $voice.FullName -Algorithm SHA256).Hash }
}
$aliases = @{}
$unique = @()
foreach ($group in ($recordings | Group-Object Hash)) {
    $ordered = @($group.Group | Sort-Object @{ Expression = { if ($_.Name -in $legacy) { 1 } else { 0 } } }, Name)
    $canonical = $ordered[0].Name
    $unique += $canonical
    foreach ($recording in $ordered) {
        if ($recording.Name -ne $canonical) { $aliases[$recording.Name.ToLowerInvariant()] = $canonical }
    }
}
$lines = @('local _, A = ...', 'A.VOICES = {')
foreach ($voice in ($unique | Sort-Object)) { $lines += '    "' + $voice + '",' }
$lines += '}', 'A.VOICE_ALIASES = {'
foreach ($alias in ($aliases.Keys | Sort-Object)) {
    $lines += '    ["' + $alias + '"] = "' + $aliases[$alias] + '",'
}
$lines += '}'
Set-Content -LiteralPath (Join-Path $root 'MediaCatalog.lua') -Value $lines -Encoding ascii
Write-Output "Cataloged $($unique.Count) unique sounds from $($voices.Count) files."
