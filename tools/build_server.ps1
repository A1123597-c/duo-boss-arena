[CmdletBinding()]
param([ValidatePattern('^(dev|v[0-9]+\.[0-9]+\.[0-9]+)$')][string]$Version = 'dev')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$build = Join-Path $root 'build'
$objects = Join-Path $build "obj\$Version"
$native = Join-Path $root 'client\native'
if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue) -or $env:VSCMD_ARG_TGT_ARCH -ne 'x64') {
    $locator = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $install = & $locator -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $install) { throw '未找到 Visual Studio C++ 桌面开发工具。' }
    & (Join-Path $install 'Common7\Tools\Launch-VsDevShell.ps1') -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null
}
New-Item -ItemType Directory -Force -Path $objects,$native | Out-Null
$server = Join-Path $objects 'room.exe'
$object = Join-Path $objects 'room.obj'
& cl.exe /nologo /std:c++17 /utf-8 /EHsc /O2 /MT "/Fo$object" "/Fe$server" (Join-Path $root 'server\main.cpp')
if ($LASTEXITCODE -ne 0) { throw '房间服务端编译失败。' }
Copy-Item -LiteralPath $server -Destination (Join-Path $native 'room.bin') -Force
Copy-Item -LiteralPath $server -Destination (Join-Path $build 'room.exe') -Force
