<#
.SYNOPSIS
    Fixes the random freezes / crashes of Anno 1404 (and Venice addon) on Windows 10 / 11
    by patching a heap-overflow bug in granny2.dll.

.DESCRIPTION
    granny2.dll computes the alignment padding of its aligned allocations with a
    SIGNED division of the pointer (cdq / idiv). With the Large Address Aware flag
    the game receives addresses above 2 GB, the remainder becomes negative and the
    allocation overruns its heap block by up to 32 bytes. The overrun corrupts the
    Windows heap, which later shows up as a freeze (mouse moves, nothing else
    works) or a crash.

    This script replaces 13 bytes of that code with an unsigned calculation.
    A backup of the original file is saved as granny2.dll.original.

    The patch is located by searching for the exact original byte sequence, so it
    only touches a file that contains that code. Nothing is changed otherwise.

.PARAMETER Path
    Game folder, its "bin" folder, or the granny2.dll file itself.
    If omitted, the script looks for a GOG installation and common install
    folders, and asks if nothing is found.

.PARAMETER Restore
    Restore the original granny2.dll from granny2.dll.original.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Anno 1404 Gold Edition"
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Restore
#>
[CmdletBinding()]
param(
    [string]$Path,
    [switch]$Restore,
    [switch]$PauseAtEnd
)

$ErrorActionPreference = 'Stop'

# 3 bytes context + 13 patched bytes + 3 bytes context
#   lea edi,[ecx+20h] | mov eax,edi; cdq; idiv esi; test edx,edx; je +4; sub esi,edx; add edi,esi | mov eax,edi; call
$Original = [byte[]](0x8D,0x79,0x20, 0x8B,0xC7,0x99,0xF7,0xFE,0x85,0xD2,0x74,0x04,0x2B,0xF2,0x03,0xFE, 0x8B,0xC7,0xE8)
#   lea edi,[ecx+20h] | mov eax,edi; neg eax; xor edx,edx; div esi; add edi,edx; nop; nop; nop | mov eax,edi; call
$Patched  = [byte[]](0x8D,0x79,0x20, 0x8B,0xC7,0xF7,0xD8,0x33,0xD2,0xF7,0xF6,0x03,0xFA,0x90,0x90,0x90, 0x8B,0xC7,0xE8)

function Write-Ok($msg)   { Write-Host "[OK]    $msg" -ForegroundColor Green }
function Write-Info($msg) { Write-Host "        $msg" }
function Write-Warn2($msg){ Write-Host "[!]     $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "[ERROR] $msg" -ForegroundColor Red }

function Find-Pattern([byte[]]$data, [byte[]]$pattern) {
    $hits = @()
    $first = $pattern[0]
    $last = $data.Length - $pattern.Length
    for ($i = 0; $i -le $last; $i++) {
        if ($data[$i] -ne $first) { continue }
        $match = $true
        for ($j = 1; $j -lt $pattern.Length; $j++) {
            if ($data[$i + $j] -ne $pattern[$j]) { $match = $false; break }
        }
        if ($match) { $hits += $i }
    }
    return ,$hits
}

function Resolve-Dll([string]$p) {
    if (-not $p) { return $null }
    $p = $p.Trim('"').Trim()
    if (Test-Path -LiteralPath $p -PathType Leaf) { return (Resolve-Path -LiteralPath $p).Path }
    foreach ($c in @((Join-Path $p 'bin\granny2.dll'), (Join-Path $p 'granny2.dll'))) {
        if (Test-Path -LiteralPath $c -PathType Leaf) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return $null
}

function Find-GameDll {
    # 1) GOG registry
    foreach ($root in 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games') {
        if (-not (Test-Path $root)) { continue }
        foreach ($k in Get-ChildItem $root -ErrorAction SilentlyContinue) {
            $prop = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ($prop.gameName -match '1404' -and $prop.path) {
                $d = Resolve-Dll $prop.path
                if ($d) { return $d }
            }
        }
    }
    # 2) Folder of this script (script copied into the game folder)
    $d = Resolve-Dll $PSScriptRoot
    if ($d -and $d -notlike (Join-Path $PSScriptRoot 'granny2.dll')) { return $d }
    # 3) Common install locations
    $globs = @(
        "${env:ProgramFiles(x86)}\GOG Galaxy\Games\Anno 1404*",
        "${env:ProgramFiles(x86)}\GOG Games\Anno 1404*",
        "C:\GOG Games\Anno 1404*",
        "${env:ProgramFiles(x86)}\Steam\steamapps\common\Anno 1404*",
        "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games\Anno 1404*"
    )
    foreach ($g in $globs) {
        foreach ($dir in Get-Item $g -ErrorAction SilentlyContinue) {
            $d = Resolve-Dll $dir.FullName
            if ($d) { return $d }
        }
    }
    return $null
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Elevated([string]$dll) {
    Write-Warn2 'No write access to the game folder, asking for administrator rights...'
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Path `"$dll`" -PauseAtEnd"
    if ($Restore) { $argLine += ' -Restore' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine -Wait
}

function Main {
    Write-Host ''
    Write-Host 'Anno 1404 - granny2.dll heap overflow fix' -ForegroundColor Cyan
    Write-Host '=========================================' -ForegroundColor Cyan

    $dll = Resolve-Dll $Path
    if ($Path -and -not $dll) { Write-Err "granny2.dll not found in: $Path"; return 1 }
    if (-not $dll) { $dll = Find-GameDll }
    if (-not $dll) {
        Write-Warn2 'Anno 1404 installation not found automatically.'
        $in = Read-Host 'Enter the game folder (e.g. D:\Games\Anno 1404 Gold Edition)'
        $dll = Resolve-Dll $in
        if (-not $dll) { Write-Err "granny2.dll not found in: $in"; return 1 }
    }
    Write-Info "File: $dll"

    $running = Get-Process -Name 'Addon', 'Anno4' -ErrorAction SilentlyContinue
    if ($running) { Write-Err 'The game is running. Close it first.'; return 1 }

    $backup = "$dll.original"

    # ---------- Restore ----------
    if ($Restore) {
        if (-not (Test-Path -LiteralPath $backup)) { Write-Err "Backup not found: $backup"; return 1 }
        try { Copy-Item -LiteralPath $backup -Destination $dll -Force }
        catch [System.UnauthorizedAccessException] { if (-not (Test-Admin)) { Invoke-Elevated $dll; return 0 } else { throw } }
        Write-Ok 'Original granny2.dll restored.'
        return 0
    }

    # ---------- Patch ----------
    $data = [IO.File]::ReadAllBytes($dll)
    $hitsOrig = Find-Pattern $data $Original
    $hitsPatched = Find-Pattern $data $Patched

    if ($hitsOrig.Count -eq 0 -and $hitsPatched.Count -eq 1) {
        Write-Ok 'granny2.dll is already patched. Nothing to do.'
        return 0
    }
    if ($hitsOrig.Count -ne 1) {
        Write-Err "Unknown granny2.dll version (pattern found $($hitsOrig.Count)x, expected 1x). Nothing was changed."
        return 1
    }

    $offset = $hitsOrig[0]
    Write-Info ('Bug found at file offset 0x{0:X}' -f ($offset + 3))

    for ($i = 0; $i -lt $Patched.Length; $i++) { $data[$offset + $i] = $Patched[$i] }

    try {
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $dll -Destination $backup
            Write-Ok "Backup created: $backup"
        } else {
            Write-Info "Backup already exists, keeping it: $backup"
        }
        $item = Get-Item -LiteralPath $dll
        if ($item.IsReadOnly) { $item.IsReadOnly = $false }
        [IO.File]::WriteAllBytes($dll, $data)
    }
    catch [System.UnauthorizedAccessException] {
        if (-not (Test-Admin)) { Invoke-Elevated $dll; return 0 } else { throw }
    }

    # Verify
    $check = [IO.File]::ReadAllBytes($dll)
    if ((Find-Pattern $check $Patched).Count -eq 1 -and (Find-Pattern $check $Original).Count -eq 0) {
        Write-Ok 'granny2.dll patched successfully.'
        Write-Info 'Note: "Verify / Repair" in GOG Galaxy (or Steam / Ubisoft Connect) restores the'
        Write-Info 'original file - run this script again afterwards.'
        return 0
    }
    Write-Err 'Verification failed - restoring the backup.'
    Copy-Item -LiteralPath $backup -Destination $dll -Force
    return 1
}

$code = 1
try { $code = Main }
catch { Write-Err $_.Exception.Message }
if ($PauseAtEnd) { Write-Host ''; Read-Host 'Press Enter to close' | Out-Null }
exit $code
