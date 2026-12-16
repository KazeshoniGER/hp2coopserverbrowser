# Maintainer only: builds a signed release for the launcher's one-click update.
# Needs release.key in this folder (made once with
#   HP2Coop.exe -gen-release-key release.key ; never commit or share it).
# Usage: .\release.ps1   (version from the VERSION file)
# Result: dist\release-<version>\HP2Coop-<version>.exe and latest.json.
# Upload both to the repository's Downloads; launchers then offer the update.
param([string]$Version = "")
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
if (-not $Version) { $Version = (Get-Content (Join-Path $root "VERSION") -TotalCount 1).Trim() }
if ($Version -notmatch '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$') { throw "VERSION must look like 1.2.3, not '$Version'" }
$key = Join-Path $root "release.key"
if (-not (Test-Path $key)) { throw "release.key is missing. Only the maintainer can make releases." }

# Each release must be newer than the one online; launchers refuse older ones anyway.
try {
    $ProgressPreference = "SilentlyContinue"
    $online = (Invoke-WebRequest "https://bitbucket.org/kaze/hp2coopserverbrowser/downloads/latest.json" -UseBasicParsing).Content | ConvertFrom-Json
    $onlineVer = ($online.info).version
    if ($onlineVer -and ([version]$onlineVer -ge [version]$Version)) {
        throw "Version $Version is not newer than the release online ($onlineVer). Raise the number in VERSION first."
    }
} catch [System.Net.WebException] {
    Write-Host "No release online yet (or offline) - going on."
}
if ((git -C $root status --porcelain) -ne $null) {
    Write-Host "Warning: there are uncommitted changes. The release should match what is pushed." -ForegroundColor Yellow
}

& (Join-Path $root "build.ps1") -Version $Version
if ($LASTEXITCODE) { throw "build failed" }
$exe = Join-Path $root "dist\HP2Coop.exe"
$out = Join-Path $root "dist\release-$Version"
New-Item -ItemType Directory -Force $out | Out-Null
$relExe = Join-Path $out "HP2Coop-$Version.exe"
Copy-Item $exe $relExe -Force
& $exe -sign-release $relExe -key $key -release-version $Version -out (Join-Path $out "latest.json")
if ($LASTEXITCODE) { throw "signing failed" }

Write-Host ""
Write-Host "Release $Version is ready in $out" -ForegroundColor Green
Write-Host "Upload these two files under Downloads -> Add files:"
Write-Host "  HP2Coop-$Version.exe"
Write-Host "  latest.json   (replaces the old one)"
Start-Process "https://bitbucket.org/kaze/hp2coopserverbrowser/downloads/"
Start-Process $out
