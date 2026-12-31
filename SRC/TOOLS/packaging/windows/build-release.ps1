<#
.SYNOPSIS
  Offline, reproducible Windows x86_64 release of LeanPDF from pinned inputs only
  (SRC/DOC/release.md; ledger Decisions 2026-12-15 (20.1) (c), (d)).

.DESCRIPTION
  build-release.ps1 -Deps DIR -Out DIR [-Work DIR]

  -Deps  the files of the recipe's [[source]] entries for Windows (veriapps-build.toml): the Lean
         toolchain, jpeg2000-lean, lean-jbig2, lean-gtk, Tcl/Tk, MSYS2 with its CLANG64 packages, Python. Every SHA-256
         is read from the recipe and checked before anything is unpacked.
  -Out   receives LeanPDF-windows-x86_64.zip
  -Work  the build folder, wiped first. Tcl records its install prefix in tcl90.dll, so the folder
         is part of the result: the same -Work gives the same bytes.

  Needs only what Windows ships (PowerShell 5.1, tar.exe, robocopy) and SOURCE_DATE_EPOCH. This
  file unpacks the tools and copies the source tree; build-release.sh, next to it, builds, checks
  and packs under MSYS2's bash.
#>
param(
    [Parameter(Mandatory = $true)] [string] $Deps,
    [Parameter(Mandatory = $true)] [string] $Out,
    [string] $Work = 'C:\spb'
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $env:SOURCE_DATE_EPOCH) { throw 'SOURCE_DATE_EPOCH must be set' }

function Invoke-Checked([string] $What, [scriptblock] $Block) {
    # Native programs may write progress to stderr; only their exit status counts.
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Block } finally { $ErrorActionPreference = $saved }
    if ($LASTEXITCODE -ne 0) { throw "$What failed with exit status $LASTEXITCODE" }
}

$Root = (Resolve-Path (Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) '..\..\..\..')).Path
$Deps = (Resolve-Path $Deps).Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path $Out).Path

Write-Host '==> Checking the pinned inputs'
# The recipe's (file, sha256, platforms) triples: every [[source]] and
# [[platform.windows-x86_64.source]] entry, without those meant for other platforms only.
$Pinned = [ordered]@{}
$entry = $null
function Add-Entry($e) {
    if ($e -and $e.file -and (-not $e.platforms -or $e.platforms -match 'windows-x86_64')) { $Pinned[$e.file] = $e.sha256 }
}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $Root 'veriapps-build.toml'))) {
    if ($line -match '^\[') {
        Add-Entry $entry
        $entry = if ($line -match '^\[\[(platform\.windows-x86_64\.)?source\]\]') { @{} } else { $null }
    } elseif ($entry -ne $null -and $line -match '^(file|sha256)\s*=\s*"([^"]+)"') { $entry[$Matches[1]] = $Matches[2] }
    elseif ($entry -ne $null -and $line -match '^platforms\s*=\s*(\[.*\])') { $entry['platforms'] = $Matches[1] }
}
Add-Entry $entry
$Files = @{}
foreach ($name in $Pinned.Keys) {
    $hit = Get-ChildItem -LiteralPath $Deps -Recurse -Depth 1 -File | Where-Object { $_.Name -eq $name } | Select-Object -First 1
    if (-not $hit) { throw "missing input $name in $Deps" }
    $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $hit.FullName).Hash.ToLower()
    if ($hash -ne $Pinned[$name]) { throw "SHA-256 mismatch for ${name}: $hash, expected $($Pinned[$name])" }
    $Files[$name] = $hit.FullName
    Write-Host "  ok $hash  $name"
}
function Input-File([string] $Pattern) {
    $names = @($Pinned.Keys | Where-Object { $_ -like $Pattern })
    if ($names.Count -ne 1) { throw "expected one pinned input $Pattern, found $($names.Count)" }
    return $Files[$names[0]]
}

Write-Host "==> Preparing $Work"
if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$msysBase = Input-File 'msys2-base-*'
Invoke-Checked 'MSYS2 unpack' { & $msysBase -y "-o$Work" | Out-Null }
$Tar = Join-Path $env:SystemRoot 'System32\tar.exe'
$leanZip = Input-File 'lean-*-windows.zip'
$pyZip = Input-File 'python-*'
New-Item -ItemType Directory -Force "$Work\lean", "$Work\python", "$Work\in", "$Work\src", "$Work\tmp" | Out-Null
Invoke-Checked 'Lean unpack' { & $Tar -xf $leanZip -C "$Work\lean" --strip-components=1 }
Invoke-Checked 'Python unpack' { & $Tar -xf $pyZip -C "$Work\python" }
foreach ($name in $Pinned.Keys) { if ($name -match '\.pkg\.tar\.zst$|\.tar\.gz$') { Copy-Item -LiteralPath $Files[$name] "$Work\in" } }
robocopy $Root "$Work\src" /MIR /NFL /NDL /NJH /NJS /NP /XD (Join-Path $Root '.git') (Join-Path $Root '.lake') (Join-Path $Root 'dist') | Out-Null
if ($LASTEXITCODE -ge 8) { throw "copying the source tree failed ($LASTEXITCODE)" }

# A fixed environment: only the unpacked tools and Windows itself are on PATH.
foreach ($v in 'LEANPDF_TEST_SKIP', 'LEANPDF_VIEWER_WORKER', 'LEAN_PATH', 'LEAN_SYSROOT', 'LEAN_TOOLCHAIN', 'CC', 'CFLAGS', 'LDFLAGS', 'TCL_LIBRARY', 'TK_LIBRARY') { Remove-Item "Env:$v" -ErrorAction SilentlyContinue }
$env:MSYSTEM = 'CLANG64'
$env:CHERE_INVOKING = '1'
$env:MSYS2_PATH_TYPE = 'strict'
$env:LC_ALL = 'C.UTF-8'
$env:TZ = 'UTC'
$env:PYTHONDONTWRITEBYTECODE = '1'
$env:PYTHONUTF8 = '1'
$env:TEMP = "$Work\tmp"; $env:TMP = "$Work\tmp"
$env:PATH = "$Work\msys64\usr\bin;$env:SystemRoot\System32;$env:SystemRoot"
$Bash = "$Work\msys64\usr\bin\bash.exe"
$sh = "$Work\src\SRC\TOOLS\packaging\windows\build-release.sh" -replace '\\', '/'
$w = $Work -replace '\\', '/'; $o = $Out -replace '\\', '/'
Invoke-Checked 'build-release.sh' { & $Bash --noprofile --norc $sh $w $o 2>&1 | ForEach-Object { "$_" } }
$zip = Join-Path $Out 'LeanPDF-windows-x86_64.zip'
Write-Host "SHA-256 $((Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLower())  LeanPDF-windows-x86_64.zip"
