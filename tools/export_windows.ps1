[CmdletBinding()]
param(
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version = 'v1.0.0',
    [string]$GodotPath = 'godot'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$game = Join-Path $root 'client'
$build = Join-Path $root 'build'
$release = Join-Path $build "windows\$Version"
$output = Join-Path $release '双人Boss挑战.exe'
if (Test-Path -LiteralPath $output) {
    throw "该版本已有 EXE，请改用新的版本号：$output"
}
$godot = (Get-Command $GodotPath -ErrorAction Stop).Source
& (Join-Path $PSScriptRoot 'build_server.ps1') -Version $Version
New-Item -ItemType Directory -Force -Path $release | Out-Null
& $godot --headless --editor --path $game --import
if ($LASTEXITCODE -ne 0) { throw 'Godot 资源导入失败。' }
$tempExe = Join-Path $release "export-$PID.exe"
& $godot --headless --path $game --export-release 'Windows Desktop' $tempExe
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempExe)) { throw 'Windows 导出失败，请检查匹配的导出模板。' }
Move-Item -LiteralPath $tempExe -Destination $output -ErrorAction Stop
Get-Item -LiteralPath $output | Select-Object FullName,Length
