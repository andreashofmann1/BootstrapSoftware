<#
.SYNOPSIS
    Updates the portable Node.js install in Apps\NodeJS to the latest
    stable release (alpha/pre-release builds are skipped). Non-admin:
    downloads the official zip from nodejs.org and extracts it in place.
    Also ensures Apps\NodeJS is on the User PATH.

    Files are only added/overwritten, never deleted, so any packages you
    `npm install -g` (which land inside this folder for a portable Node
    install) are preserved across updates. The one exception is the bundled
    node_modules\npm folder, which is mirrored from the new zip.

    If the installed Node.js is a pre-release, it is replaced with the
    latest stable release on the chosen channel.

.PARAMETER InstallDir
    Folder Node.js lives in. Defaults to <UserProfile>\Apps\NodeJS.

.PARAMETER Channel
    'LTS' (default) tracks the newest Long-Term-Support release.
    'Current' tracks the newest stable release, LTS or not.

.PARAMETER Force
    Re-download and re-extract even if already on the latest version.
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path (Join-Path $env:USERPROFILE 'Apps') 'NodeJS'),
    [ValidateSet('Current', 'LTS')]
    [string]$Channel = 'LTS',
    [switch]$Force
)

. "$PSScriptRoot\Common.ps1"

Write-Step "Node.js ($InstallDir)"

$exePath = Join-Path $InstallDir 'node.exe'
$installedVersion = ''
$installedIsPrerelease = $false
if (Test-Path $exePath) {
    try {
        $verLine = & $exePath --version 2>$null
        if ($verLine -match '(\d+\.\d+\.\d+)(-\S+)?') {
            $installedVersion = $Matches[0]
            $installedIsPrerelease = [bool]$Matches[2]
        }
    } catch { }
}

# Since v27, nodejs.org lists alpha builds (e.g. v27.0.0-alpha.0.2.0) at the
# top of the index, ahead of the newest stable release. Only stable releases
# (no "-" pre-release suffix) are candidates on either channel.
$index = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json'
$stable = $index | Where-Object { $_.version -notmatch '-' }
$candidate = if ($Channel -eq 'LTS') {
    $stable | Where-Object { $_.lts } | Select-Object -First 1
} else {
    $stable | Select-Object -First 1
}
if (-not $candidate) { throw "No stable $Channel release found in the nodejs.org index." }
$latestVersion = $candidate.version.TrimStart('v')
Write-Info "Installed: $(if ($installedVersion) { $installedVersion } else { '(not installed)' })   Latest ($Channel): $latestVersion"

# A pre-release install (e.g. 27.0.0-alpha) compares as newer than the latest
# stable release, so it would never be replaced: treat it as out of date and
# go back to the stable release.
$updateNeeded = $installedIsPrerelease -or (Test-UpdateNeeded -InstalledVersionText $installedVersion -LatestVersionText $latestVersion)
if ($installedIsPrerelease) {
    Write-Info "Installed version is a pre-release; replacing it with stable $latestVersion."
}

if (-not $Force -and -not $updateNeeded) {
    Write-Skip "Already up to date."
} else {
    if (-not (Assert-DirNotInUse -Dir $InstallDir -Force:$Force)) {
        return
    }
    $zipUrl = "https://nodejs.org/dist/$($candidate.version)/node-$($candidate.version)-win-x64.zip"
    $extracted = Expand-ZipToDir -Uri $zipUrl
    $contentRoot = Get-EffectiveContentRoot -ExtractedDir $extracted   # zip wraps in node-vX.Y.Z-win-x64\
    Copy-AppFiles -SourceDir $contentRoot -DestDir $InstallDir
    # The bundled npm is part of the Node.js zip, not a user package: mirror
    # it so files from the previous npm version don't linger (this matters
    # most when going back from a pre-release with a newer npm). Global
    # packages sit beside it in node_modules\ and are left alone.
    $bundledNpm = Join-Path (Join-Path $contentRoot 'node_modules') 'npm'
    if (Test-Path $bundledNpm) {
        Copy-AppFilesMirror -SourceDir $bundledNpm -DestDir (Join-Path (Join-Path $InstallDir 'node_modules') 'npm')
    }
    Remove-TempStagingDir -Dir $extracted
    Write-Ok "Node.js updated to $latestVersion"
    $global:AppUpdateResult = 'updated'
}

Add-UserPathEntry -PathToAdd $InstallDir
