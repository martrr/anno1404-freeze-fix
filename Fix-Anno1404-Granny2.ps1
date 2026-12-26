<#
.SYNOPSIS
    Fixes the random freezes / crashes of Anno 1404 (and Venice addon) on Windows 10 / 11
    by patching a heap-overflow bug in the Granny 3D runtime (granny2.dll).
    Can also scan and patch other games that use the same Granny code.

.DESCRIPTION
    Granny's aligned allocator computes the alignment padding with a SIGNED
    division of the pointer (cdq / idiv). With the Large Address Aware flag the
    game receives addresses above 2 GB, the remainder becomes negative and the
    allocation overruns its heap block by up to 32 bytes. The overrun corrupts the
    Windows heap, which later shows up as a freeze (mouse moves, nothing else
    works) or a crash.

    This script replaces 13 bytes of that code with an unsigned calculation.
    A backup of every changed file is saved as <file>.original.

    The patch is located by searching for the exact original byte sequence
    (19 bytes incl. context), so only files that contain that code are touched.

    Without parameters the script asks whether to patch Anno 1404 (found
    automatically) or another game (you enter its folder).

.PARAMETER Path
    Game folder, or a single .dll / .exe file. The folder is scanned
    (including subfolders) for .dll and .exe files containing the bug.
    If omitted, the script asks.

.PARAMETER Restore
    Restore the original files from the *.original backups created by this script.

.PARAMETER Yes
    Do not ask for confirmation.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Anno 1404 Gold Edition"
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Fix-Anno1404-Granny2.ps1 -Path "D:\Games\Some Game" -Restore
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Path,
    [switch]$Restore,
    [switch]$Yes,
    [switch]$PauseAtEnd
)

$ErrorActionPreference = 'Stop'

# 3 bytes context + 13 patched bytes + 3 bytes context
#   lea edi,[ecx+20h] | mov eax,edi; cdq; idiv esi; test edx,edx; je +4; sub esi,edx; add edi,esi | mov eax,edi; call
$Original = [byte[]](0x8D,0x79,0x20, 0x8B,0xC7,0x99,0xF7,0xFE,0x85,0xD2,0x74,0x04,0x2B,0xF2,0x03,0xFE, 0x8B,0xC7,0xE8)
#   lea edi,[ecx+20h] | mov eax,edi; neg eax; xor edx,edx; div esi; add edi,edx; nop; nop; nop | mov eax,edi; call
$Patched  = [byte[]](0x8D,0x79,0x20, 0x8B,0xC7,0xF7,0xD8,0x33,0xD2,0xF7,0xF6,0x03,0xFA,0x90,0x90,0x90, 0x8B,0xC7,0xE8)

$MaxScanSize = 512MB

function Write-Ok($msg)    { Write-Host "[OK]    $msg" -ForegroundColor Green }
function Write-Info($msg)  { Write-Host "        $msg" }
function Write-Warn2($msg) { Write-Host "[!]     $msg" -ForegroundColor Yellow }
function Write-Err($msg)   { Write-Host "[ERROR] $msg" -ForegroundColor Red }

# Returns all offsets where $pattern occurs. Uses Array.IndexOf on the byte at
# $anchor (index into the pattern) to jump quickly through large files.
function Find-Pattern([byte[]]$data, [byte[]]$pattern, [int]$anchor) {
    $hits = New-Object System.Collections.Generic.List[int]
    $a = $pattern[$anchor]
    $i = [Array]::IndexOf($data, $a, $anchor)
    while ($i -ge 0) {
        $start = $i - $anchor
        if ($start + $pattern.Length -le $data.Length) {
            $match = $true
            for ($j = 0; $j -lt $pattern.Length; $j++) {
                if ($data[$start + $j] -ne $pattern[$j]) { $match = $false; break }
            }
            if ($match) { $hits.Add($start) }
        }
        if ($i + 1 -ge $data.Length) { break }
        $i = [Array]::IndexOf($data, $a, $i + 1)
    }
    return ,$hits
}
# anchor bytes: 0x99 (cdq) in the original, 0xD8 (neg eax) in the patched pattern - both rare
function Find-Original([byte[]]$d) { Find-Pattern $d $Original 5 }
function Find-Patched([byte[]]$d)  { Find-Pattern $d $Patched 6 }

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Confirm-Step([string]$question) {
    if ($Yes) { return $true }
    $a = Read-Host "$question [Y/N]"
    return ($a -match '^(y|yes|a|ano)$')
}

# PE info: 32/64-bit and Large Address Aware flag
function Get-PeInfo([string]$file) {
    try {
        $fs = [IO.File]::OpenRead($file)
        try {
            $buf = New-Object byte[] 1024
            $n = $fs.Read($buf, 0, 1024)
            if ($n -lt 64 -or $buf[0] -ne 0x4D -or $buf[1] -ne 0x5A) { return $null }
            $pe = [BitConverter]::ToInt32($buf, 0x3C)
            if ($pe -lt 0 -or $pe + 0x18 -gt $n) { return $null }
            if ([BitConverter]::ToUInt32($buf, $pe) -ne 0x00004550) { return $null }
            $machine = [BitConverter]::ToUInt16($buf, $pe + 4)
            $chars = [BitConverter]::ToUInt16($buf, $pe + 0x16)
            return [pscustomobject]@{ Is32 = ($machine -eq 0x14C); LAA = (($chars -band 0x20) -ne 0) }
        } finally { $fs.Dispose() }
    } catch { return $null }
}

function Find-Anno1404 {
    foreach ($root in 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games') {
        if (-not (Test-Path $root)) { continue }
        foreach ($k in Get-ChildItem $root -ErrorAction SilentlyContinue) {
            $prop = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ($prop.gameName -match '1404' -and $prop.path -and (Test-Path -LiteralPath (Join-Path $prop.path 'bin\granny2.dll'))) {
                return $prop.path
            }
        }
    }
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'bin\granny2.dll')) { return $PSScriptRoot }
    $globs = @(
        "${env:ProgramFiles(x86)}\GOG Galaxy\Games\Anno 1404*",
        "${env:ProgramFiles(x86)}\GOG Games\Anno 1404*",
        "C:\GOG Games\Anno 1404*",
        "${env:ProgramFiles(x86)}\Steam\steamapps\common\Anno 1404*",
        "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games\Anno 1404*"
    )
    foreach ($g in $globs) {
        foreach ($dir in Get-Item $g -ErrorAction SilentlyContinue) {
            if (Test-Path -LiteralPath (Join-Path $dir.FullName 'bin\granny2.dll')) { return $dir.FullName }
        }
    }
    return $null
}

function Get-Candidates([string]$target) {
    if (Test-Path -LiteralPath $target -PathType Leaf) { return @(Get-Item -LiteralPath $target) }
    # Filter on Extension explicitly: -Include *.dll would also match "x.dll.original" in Windows PowerShell 5.1
    return @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
             Where-Object { ($_.Extension -eq '.dll' -or $_.Extension -eq '.exe') -and $_.Length -le $MaxScanSize })
}

function Invoke-Elevated([string]$target) {
    Write-Warn2 'No write access to the game folder, asking for administrator rights...'
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Path `"$target`" -Yes -PauseAtEnd"
    if ($Restore) { $argLine += ' -Restore' }
    Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine -Wait
}

function Test-Writable([string]$file) {
    try { $fs = [IO.File]::Open($file, 'Open', 'ReadWrite', 'None'); $fs.Dispose(); return $true }
    catch [System.UnauthorizedAccessException] { return $false }
    catch [System.IO.IOException] { throw "File is in use (is the game running?): $file" }
}

function Invoke-Restore([string]$target) {
    $backups = if (Test-Path -LiteralPath $target -PathType Leaf) {
        @(Get-Item -LiteralPath "$target.original" -ErrorAction SilentlyContinue)
    } else {
        @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
          Where-Object { $_.Extension -eq '.original' -and $_.Name -match '\.(dll|exe)\.original$' })
    }
    $backups = @($backups | Where-Object { $_ -and (Test-Path -LiteralPath ($_.FullName -replace '\.original$', '')) })
    if ($backups.Count -eq 0) { Write-Err 'No *.original backups found.'; return 1 }

    foreach ($b in $backups) { Write-Info "Backup: $($b.FullName)" }
    if (-not (Confirm-Step "Restore $($backups.Count) file(s) from backup?")) { Write-Info 'Cancelled.'; return 0 }

    foreach ($b in $backups) {
        $dst = $b.FullName -replace '\.original$', ''
        if (-not (Test-Writable $dst)) {
            if (-not (Test-Admin)) { Invoke-Elevated $target; return 0 }
            throw "Cannot write: $dst"
        }
        $item = Get-Item -LiteralPath $dst
        if ($item.IsReadOnly) { $item.IsReadOnly = $false }
        Copy-Item -LiteralPath $b.FullName -Destination $dst -Force
        Write-Ok "Restored: $dst"
    }
    return 0
}

function Invoke-Patch([string]$target, [bool]$isAnno) {
    Write-Info "Scanning: $target"
    $files = Get-Candidates $target
    if ($files.Count -eq 0) { Write-Err 'No .dll / .exe files found.'; return 1 }

    $toPatch = @(); $already = @()
    foreach ($f in $files) {
        $data = [IO.File]::ReadAllBytes($f.FullName)
        $o = Find-Original $data
        if ($o.Count -gt 0) { $toPatch += [pscustomobject]@{ File = $f.FullName; Hits = $o; Data = $data }; continue }
        $p = Find-Patched $data
        if ($p.Count -gt 0) { $already += $f.FullName }
    }

    foreach ($a in $already) { Write-Ok "Already patched: $a" }

    if ($toPatch.Count -eq 0) {
        if ($already.Count -gt 0) { Write-Ok 'Nothing to do.'; return 0 }
        if ($isAnno) { Write-Err 'Unknown granny2.dll version (bug pattern not found). Nothing was changed.' }
        else { Write-Warn2 'The Granny bug was not found in this game. Nothing was changed.' }
        return 1
    }

    foreach ($t in $toPatch) {
        Write-Info ('Bug found: {0}  (offset {1})' -f $t.File, (($t.Hits | ForEach-Object { '0x{0:X}' -f ($_ + 3) }) -join ', '))
    }

    if (-not $isAnno) {
        # Is the bug reachable at all? Only in 32-bit processes with Large Address Aware.
        $exes = if (Test-Path -LiteralPath $target -PathType Container) {
            @(Get-ChildItem -LiteralPath $target -Recurse -File -ErrorAction SilentlyContinue |
              Where-Object { $_.Extension -eq '.exe' -and $_.Name -notmatch '^(unins|setup|install|vcredist|dxsetup|dotnet)' })
        } else { @() }
        $laa = @(); $is32 = $false
        foreach ($e in $exes) {
            $info = Get-PeInfo $e.FullName
            if ($info -and $info.Is32) { $is32 = $true; if ($info.LAA) { $laa += $e.Name } }
        }
        Write-Host ''
        if ($laa.Count -gt 0) {
            Write-Warn2 "Large Address Aware is enabled for: $($laa -join ', ')"
            Write-Info 'The bug CAN occur in this game - patching is recommended.'
        } elseif ($is32) {
            Write-Info 'No 32-bit game .exe with Large Address Aware found. The game never gets memory'
            Write-Info 'above 2 GB, so the bug most likely cannot occur. Patching is optional (harmless),'
            Write-Info 'but recommended if you use a "4GB patch" / LAA patch for this game.'
        }
        if ($toPatch | Where-Object { $_.File -like '*.exe' }) {
            Write-Warn2 'The bug is inside an .exe. Patching an .exe can trip DRM, anti-cheat or launcher'
            Write-Info 'file checks. A backup is kept; use -Restore if the game refuses to start.'
        }
        Write-Host ''
        if (-not (Confirm-Step "Patch $($toPatch.Count) file(s)?")) { Write-Info 'Cancelled.'; return 0 }
    }

    $rc = 0
    foreach ($t in $toPatch) {
        if (-not (Test-Writable $t.File)) {
            if (-not (Test-Admin)) { Invoke-Elevated $target; return 0 }
            throw "Cannot write: $($t.File)"
        }
        $data = $t.Data
        foreach ($h in $t.Hits) { for ($i = 0; $i -lt $Patched.Length; $i++) { $data[$h + $i] = $Patched[$i] } }

        $backup = "$($t.File).original"
        if (-not (Test-Path -LiteralPath $backup)) {
            Copy-Item -LiteralPath $t.File -Destination $backup
            Write-Ok "Backup created: $backup"
        } else {
            Write-Info "Backup already exists, keeping it: $backup"
        }
        $item = Get-Item -LiteralPath $t.File
        if ($item.IsReadOnly) { $item.IsReadOnly = $false }
        [IO.File]::WriteAllBytes($t.File, $data)

        $check = [IO.File]::ReadAllBytes($t.File)
        if ((Find-Original $check).Count -eq 0 -and (Find-Patched $check).Count -eq $t.Hits.Count) {
            Write-Ok "Patched: $($t.File)"
        } else {
            Write-Err "Verification failed - restoring the backup: $($t.File)"
            Copy-Item -LiteralPath $backup -Destination $t.File -Force
            $rc = 1
        }
    }
    if ($rc -eq 0) {
        Write-Info 'Note: "Verify / Repair files" in GOG Galaxy, Steam or Ubisoft Connect restores'
        Write-Info 'the original files - run this script again afterwards.'
    }
    return $rc
}

function Main {
    Write-Host ''
    Write-Host 'Anno 1404 - Granny heap overflow fix' -ForegroundColor Cyan
    Write-Host '====================================' -ForegroundColor Cyan

    $isAnno = $false
    $target = $null

    if ($Path) {
        $target = $Path.Trim('"').Trim()
        if (-not (Test-Path -LiteralPath $target)) { Write-Err "Not found: $target"; return 1 }
        $target = (Resolve-Path -LiteralPath $target).Path
        $isAnno = Test-Path -LiteralPath (Join-Path $target 'bin\granny2.dll')
    } else {
        Write-Host ''
        Write-Host '  1  Anno 1404 / Anno 1404: Venice (found automatically)'
        Write-Host '  2  Another game (you enter its folder)'
        Write-Host ''
        $choice = Read-Host 'Choose 1 or 2'
        if ($choice -eq '1') {
            $isAnno = $true
            $target = Find-Anno1404
            if (-not $target) {
                Write-Warn2 'Anno 1404 installation not found automatically.'
                $target = (Read-Host 'Enter the game folder (e.g. D:\Games\Anno 1404 Gold Edition)').Trim('"').Trim()
            }
        } elseif ($choice -eq '2') {
            $target = (Read-Host 'Enter the game folder').Trim('"').Trim()
        } else {
            Write-Err 'Invalid choice.'; return 1
        }
        if (-not $target -or -not (Test-Path -LiteralPath $target)) { Write-Err "Not found: $target"; return 1 }
        $target = (Resolve-Path -LiteralPath $target).Path
    }

    if (Get-Process -Name 'Addon', 'Anno4' -ErrorAction SilentlyContinue) {
        Write-Err 'Anno 1404 is running. Close it first.'; return 1
    }

    if ($Restore) { return (Invoke-Restore $target) }
    return (Invoke-Patch $target $isAnno)
}

$code = 1
try { $code = Main }
catch { Write-Err $_.Exception.Message }
if ($PauseAtEnd) { Write-Host ''; Read-Host 'Press Enter to close' | Out-Null }
exit $code
