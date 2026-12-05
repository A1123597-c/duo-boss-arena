[CmdletBinding()]
param(
    [ValidatePattern('^v[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version = 'v1.0.0',
    [string]$GodotPath = 'godot'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$game = Join-Path $root 'client'
$build = Join-Path $root 'build'
$objects = Join-Path $build "obj\$Version"
$release = Join-Path $build "windows\$Version"
$output = Join-Path $release '双人Boss挑战.exe'
$native = Join-Path $game 'native'
if (Test-Path -LiteralPath $output) {
    throw "该版本已有 EXE，请改用新的版本号：$output"
}
$godot = (Get-Command $GodotPath -ErrorAction Stop).Source
if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue) -or $env:VSCMD_ARG_TGT_ARCH -ne 'x64') {
    $locator = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $install = & $locator -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $install) { throw '未找到 Visual Studio C++ 桌面开发工具。' }
    & (Join-Path $install 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null
}
New-Item -ItemType Directory -Force -Path $objects,$release,$native | Out-Null
$server = Join-Path $objects 'room.exe'
$object = Join-Path $objects 'room.obj'
& cl.exe /nologo /std:c++17 /utf-8 /EHsc /O2 /MT "/Fo$object" "/Fe$server" (Join-Path $root 'server\main.cpp')
if ($LASTEXITCODE -ne 0) { throw '房间服务端编译失败。' }
Copy-Item -LiteralPath $server -Destination (Join-Path $native 'room.bin') -Force
Copy-Item -LiteralPath $server -Destination (Join-Path $build 'room.exe') -Force
& $godot --headless --editor --path $game --import
if ($LASTEXITCODE -ne 0) { throw 'Godot 资源导入失败。' }
$tempExe = Join-Path $release "export-$PID.exe"
& $godot --headless --path $game --export-release 'Windows Desktop' $tempExe
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $tempExe)) { throw 'Windows 导出失败，请检查匹配的导出模板。' }
Move-Item -LiteralPath $tempExe -Destination $output -ErrorAction Stop
Get-Item -LiteralPath $output | Select-Object FullName,Length
