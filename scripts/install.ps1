# ============================================================
# xforge installer for Windows — the unified installer
# (rustup model): xforge + XPhage compiler + XPM.
#
#   irm https://raw.githubusercontent.com/xphage-lang/xforge/main/scripts/install.ps1 | iex
#   .\install.ps1 [-Version 0.1.0] [-NoCompiler] [-NoXpm]
#   .\install.ps1 -XpmFromLocal xpm-0.1.0-...zip
#   .\install.ps1 -FromLocal xforge-0.1.0-x86_64-pc-windows-gnu.zip
#
# Detects arch (x86_64/ARM64), downloads the matching .zip +
# SHA256SUMS from GitHub Releases (xphage-lang/xforge),
# verifies SHA-256, installs xforge.exe + bundled DLLs into
# $env:XFORGE_HOME\bin (default $env:USERPROFILE\.xphage\bin),
# then installs the XPhage compiler with its official
# installer unless -NoCompiler or one is already present.
#
# NOTE: written carefully but NOT executed in the Linux dev
# environment (no Windows available there).
# ============================================================
param(
    [string]$Version = "",
    [string]$FromLocal = "",
    [string]$CompilerVersion = "",
    [string]$XpmFromLocal = "",
    [string]$XpmVersion = "",
    [switch]$NoCompiler,
    [switch]$NoXpm
)
$ErrorActionPreference = "Stop"

$Repo = "xphage-lang/xforge"
$Bin = "xforge"
$XforgeHome = if ($env:XFORGE_HOME) { $env:XFORGE_HOME }
              else { Join-Path $env:USERPROFILE ".xphage" }
$InstallDir = if ($env:INSTALL_DIR) { $env:INSTALL_DIR }
              else { Join-Path $XforgeHome "bin" }
$Version = $Version -replace '^v', ''

function Info($m) { Write-Host "info: $m" }
function Die($m)  { Write-Host "error: $m" -ForegroundColor Red; exit 1 }

$IsArm = ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") -or
         ($env:PROCESSOR_ARCHITEW6432 -eq "ARM64")
$Triple = if ($IsArm) { "aarch64-pc-windows-gnullvm" }
          else        { "x86_64-pc-windows-gnu" }

$Tmp = Join-Path $env:TEMP "$Bin-install-$PID"
New-Item -ItemType Directory -Force -Path $Tmp | Out-Null

try {
    if ($FromLocal) {
        if (-not (Test-Path $FromLocal)) { Die "no such file: $FromLocal" }
        $Archive = Join-Path $Tmp (Split-Path -Leaf $FromLocal)
        Copy-Item $FromLocal $Archive
        $sums = Join-Path (Split-Path -Parent (Resolve-Path $FromLocal)) "SHA256SUMS"
        if (Test-Path $sums) {
            $name = Split-Path -Leaf $FromLocal
            $line = Get-Content $sums | Where-Object { $_ -match "\s\*?$([regex]::Escape($name))$" } | Select-Object -First 1
            if (-not $line) { Die "$name not listed in $sums" }
            $expected = ($line -split '\s+')[0].ToLower()
            $actual = (Get-FileHash -Algorithm SHA256 $Archive).Hash.ToLower()
            if ($actual -ne $expected) { Die "SHA-256 mismatch for $FromLocal" }
            Info "checksum verified"
        } else {
            Info "no SHA256SUMS next to the archive; skipping verification (local file)"
        }
        if (-not $Version -and (Split-Path -Leaf $FromLocal) -match "^$Bin-([0-9][^-]*)-") {
            $Version = $Matches[1]
        }
    } else {
        if (-not $Version) {
            Info "resolving latest release of $Repo"
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" `
                -Headers @{ Accept = "application/vnd.github+json" }
            $Version = $rel.tag_name -replace '^v', ''
            if (-not $Version) { Die "could not resolve latest version (none published yet?)" }
        }
        $Asset = "$Bin-$Version-$Triple.zip"
        $Base = "https://github.com/$Repo/releases/download/v$Version"
        Info "downloading $Asset"
        Invoke-WebRequest -Uri "$Base/$Asset" -OutFile (Join-Path $Tmp $Asset)
        Invoke-WebRequest -Uri "$Base/SHA256SUMS" -OutFile (Join-Path $Tmp "SHA256SUMS")
        $line = Get-Content (Join-Path $Tmp "SHA256SUMS") |
            Where-Object { $_ -match "\s\*?$([regex]::Escape($Asset))$" } | Select-Object -First 1
        if (-not $line) { Die "$Asset not listed in SHA256SUMS" }
        $expected = ($line -split '\s+')[0].ToLower()
        $Archive = Join-Path $Tmp $Asset
        $actual = (Get-FileHash -Algorithm SHA256 $Archive).Hash.ToLower()
        if ($actual -ne $expected) { Die "SHA-256 mismatch for $Asset" }
        Info "checksum verified"
    }

    if (-not $Version) { Die "could not determine version (pass -Version)" }
    Info "installing $Bin $Version ($Triple) into $InstallDir"
    $Extract = Join-Path $Tmp "extract"
    Expand-Archive -Path $Archive -DestinationPath $Extract
    $Exe = Get-ChildItem $Extract -Recurse -Filter "$Bin.exe" | Select-Object -First 1
    if (-not $Exe) { Die "archive does not contain $Bin.exe" }
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    Copy-Item $Exe.FullName (Join-Path $InstallDir "$Bin.exe")
    # Bundled MinGW runtime DLLs must stay next to the exe.
    Get-ChildItem (Join-Path $Exe.DirectoryName "*.dll") -ErrorAction SilentlyContinue |
        ForEach-Object { Copy-Item $_.FullName (Join-Path $InstallDir $_.Name) }
    Info "$Bin $Version installed"

    if (-not $NoCompiler) {
        $current = Join-Path $XforgeHome "current"
        if (-not $CompilerVersion -and (Test-Path $current) -and
            (Test-Path (Join-Path $XforgeHome "bin\xphage.cmd"))) {
            Info "XPhage compiler already installed (default: $(Get-Content $current))"
        } else {
            Info "installing the XPhage compiler (official installer)"
            $installer = Join-Path $Tmp "xphage-install.ps1"
            Invoke-WebRequest -Uri "https://raw.githubusercontent.com/xphage-lang/XPhage/main/scripts/install.ps1" -OutFile $installer
            if ($CompilerVersion) { & $installer -Version $CompilerVersion }
            else { & $installer }
        }
    }


    # ---- XPM component (package manager, rustup's cargo) ----
    if (-not $NoXpm) {
        if (-not $XpmFromLocal -and -not $XpmVersion -and
            (Test-Path (Join-Path $InstallDir "xpm.exe"))) {
            Info "XPM already installed (refresh with: xforge update)"
        } else {
            $xversion = $XpmVersion -replace '^v', ''
            $xarchive = $null
            if ($XpmFromLocal) {
                if (-not (Test-Path $XpmFromLocal)) { Die "no such file: $XpmFromLocal" }
                $xarchive = Join-Path $Tmp (Split-Path -Leaf $XpmFromLocal)
                Copy-Item $XpmFromLocal $xarchive
                $xsums = Join-Path (Split-Path -Parent (Resolve-Path $XpmFromLocal)) "SHA256SUMS"
                if (Test-Path $xsums) {
                    $xname = Split-Path -Leaf $XpmFromLocal
                    $xline = Get-Content $xsums | Where-Object { $_ -match "\s\*?$([regex]::Escape($xname))$" } | Select-Object -First 1
                    if (-not $xline) { Die "$xname not listed in $xsums" }
                    $xexpected = ($xline -split '\s+')[0].ToLower()
                    $xactual = (Get-FileHash -Algorithm SHA256 $xarchive).Hash.ToLower()
                    if ($xactual -ne $xexpected) { Die "SHA-256 mismatch for $XpmFromLocal" }
                    Info "checksum verified"
                } else {
                    Info "no SHA256SUMS next to the XPM archive; skipping verification (local file)"
                }
                if (-not $xversion -and (Split-Path -Leaf $XpmFromLocal) -match "^xpm-([0-9][^-]*)-") {
                    $xversion = $Matches[1]
                }
                if (-not $xversion) { $xversion = "local" }
            } else {
                if (-not $xversion) {
                    Info "resolving latest release of xphage-lang/XPM"
                    try {
                        $xrel = Invoke-RestMethod -Uri "https://api.github.com/repos/xphage-lang/XPM/releases/latest" `
                            -Headers @{ Accept = "application/vnd.github+json" }
                        $xversion = $xrel.tag_name -replace '^v', ''
                    } catch { $xversion = "" }
                }
                if (-not $xversion) {
                    Write-Host "warning: no XPM release is published yet; XPM was NOT installed" -ForegroundColor Yellow
                    Write-Host "warning: once it is out, run: xforge component add xpm" -ForegroundColor Yellow
                } else {
                    $xasset = "xpm-$xversion-$Triple.zip"
                    $xbase = "https://github.com/xphage-lang/XPM/releases/download/v$xversion"
                    Info "downloading $xasset"
                    $xarchive = Join-Path $Tmp $xasset
                    Invoke-WebRequest -Uri "$xbase/$xasset" -OutFile $xarchive
                    Invoke-WebRequest -Uri "$xbase/SHA256SUMS" -OutFile (Join-Path $Tmp "xpm-SHA256SUMS")
                    $xline = Get-Content (Join-Path $Tmp "xpm-SHA256SUMS") |
                        Where-Object { $_ -match "\s\*?$([regex]::Escape($xasset))$" } | Select-Object -First 1
                    if (-not $xline) { Die "$xasset not listed in SHA256SUMS" }
                    $xexpected = ($xline -split '\s+')[0].ToLower()
                    $xactual = (Get-FileHash -Algorithm SHA256 $xarchive).Hash.ToLower()
                    if ($xactual -ne $xexpected) { Die "SHA-256 mismatch for $xasset" }
                    Info "checksum verified"
                }
            }
            if ($xarchive) {
                $xextract = Join-Path $Tmp "xpm-extract"
                Expand-Archive -Path $xarchive -DestinationPath $xextract
                $xexe = Get-ChildItem $xextract -Recurse -Filter "xpm.exe" | Select-Object -First 1
                if (-not $xexe) { Die "XPM archive does not contain xpm.exe" }
                Copy-Item $xexe.FullName (Join-Path $InstallDir "xpm.exe")
                Get-ChildItem (Join-Path $xexe.DirectoryName "*.dll") -ErrorAction SilentlyContinue |
                    ForEach-Object { Copy-Item $_.FullName (Join-Path $InstallDir $_.Name) }
                $compDir = Join-Path $XforgeHome "components"
                New-Item -ItemType Directory -Force -Path $compDir | Out-Null
                "name = `"xpm`"`nversion = `"$xversion`"" | Set-Content (Join-Path $compDir "xpm.toml")
                Info "xpm $xversion installed"
            }
        }
    }

    Info "$Bin $Version ready"
    Write-Host ""
    Write-Host "Add the install directory to your PATH:"
    Write-Host "  $InstallDir"
    Write-Host ""
    Write-Host "Then:  $Bin version"
}
finally {
    Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}
