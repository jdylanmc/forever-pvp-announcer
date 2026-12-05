$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$text = [IO.File]::ReadAllText((Join-Path $root 'CHANGELOG.md')).Replace("`r`n", "`n")
$equals = '=='
while ($text.Contains("]$equals]")) { $equals += '=' }
$lua = "local _, A = ...`nA.CHANGELOG = [$equals[`n$text]$equals]`n"
[IO.File]::WriteAllText((Join-Path $root 'Changelog.lua'), $lua, [Text.UTF8Encoding]::new($false))
