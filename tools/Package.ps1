param(
    [ValidatePattern('^\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)\.\d+)?$')]
    [string]$Version
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$target = Join-Path $root 'dist\ForeverPvPAnnouncer'
$media = Join-Path $root 'Media'
& (Join-Path $PSScriptRoot 'Build-MediaCatalog.ps1')
& (Join-Path $PSScriptRoot 'Build-Changelog.ps1')
if (-not (Test-Path -LiteralPath (Join-Path $media 'double.mp3'))) {
    throw 'Required Media\double.mp3 is missing. Restore the bundled media before packaging.'
}
New-Item -ItemType Directory -Path $target -Force | Out-Null
$files = @('ForeverPvPAnnouncer.toc', 'Rules.lua', 'MediaCatalog.lua', 'Audio.lua', 'Soundboard.lua',
    'Changelog.lua', 'Diagnostics.lua', 'Settings.lua', 'Main.lua', 'icon.png', 'LICENSE', 'MEDIA-NOTICE.md', 'CHANGELOG.md')
$audio = @(Get-ChildItem -LiteralPath $media -File | Where-Object { $_.Extension -in @('.mp3', '.ogg') })
$expected = @($files) + @($audio | ForEach-Object { 'Media\' + $_.Name })
foreach ($staged in Get-ChildItem -LiteralPath $target -File -Recurse) {
    $relative = [IO.Path]::GetRelativePath($target, $staged.FullName)
    if ($relative -notin $expected) { Remove-Item -LiteralPath $staged.FullName }
}
foreach ($file in $files) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $target -Force
}
New-Item -ItemType Directory -Path (Join-Path $target 'Media') -Force | Out-Null
$audio | Copy-Item -Destination (Join-Path $target 'Media') -Force
if ($Version) {
    $toc = Join-Path $target 'ForeverPvPAnnouncer.toc'
    $text = [IO.File]::ReadAllText($toc) -replace '(?m)^## Version:.*', "## Version: $Version"
    [IO.File]::WriteAllText($toc, $text, [Text.UTF8Encoding]::new($false))
}
$suffix = if ($Version) { $Version } else { 'experimental' }
$zip = Join-Path $root "dist\ForeverPvPAnnouncer-$suffix.zip"
Compress-Archive -LiteralPath $target -DestinationPath $zip -Force
Write-Output $zip
