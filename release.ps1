# Maintainer only: builds a signed release for the launcher's one-click update.
# Needs release.key in this folder (password-protected; never commit or share it).
# Usage: .\release.ps1              (version from the VERSION file)
#        .\release.ps1 -ProtectKey  (encrypt a plain release.key with a password, once)
# Result: dist\release-<version>\HP2Coop-<version>.exe and latest.json, published as
# the GitHub release v<version>, where launchers look for updates.
# Needs the GitHub CLI, signed in once: winget install --id GitHub.cli, then gh auth login
param([string]$Version = "", [switch]$ProtectKey)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$key = Join-Path $root "release.key"
$exe = Join-Path $root "dist\HP2Coop.exe"
$pwEnv = "HP2COOP_KEY_PASSWORD"
$ghRepo = "KazeshoniGER/hp2coopserverbrowser"
$changelog = Join-Path $root "CHANGELOG.md"

function Stop-Release([string]$msg) {
    Write-Host ""
    Write-Host $msg -ForegroundColor Red
    exit 1
}

# Runs the launcher with the key password in its environment only; the
# password never appears on a command line and is removed right after.
function Invoke-WithPassword([System.Security.SecureString]$secure, [string[]]$launcherArgs) {
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try {
        [Environment]::SetEnvironmentVariable($pwEnv, [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr), "Process")
        & $exe @launcherArgs | Out-Host
        return $LASTEXITCODE
    } finally {
        [Environment]::SetEnvironmentVariable($pwEnv, $null, "Process")
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Test-SamePassword([System.Security.SecureString]$a, [System.Security.SecureString]$b) {
    $ba = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($a)
    $bb = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($b)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ba) -ceq [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bb)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ba)
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bb)
    }
}

if (-not (Test-Path $key)) { Stop-Release "release.key is missing. Only the maintainer can make releases." }

if ($ProtectKey) {
    if ((Get-Content $key -TotalCount 1) -like "hp2coop-release-key-v1*") { Stop-Release "release.key is already protected by a password." }
    & (Join-Path $root "build.ps1")
    if ($LASTEXITCODE) { Stop-Release "build failed" }
    Write-Host ""
    Write-Host "Choose a long password for release.key (at least 20 characters, a sentence is fine)."
    Write-Host "Store it in your password manager: without it you cannot make releases."
    $a = Read-Host "Password" -AsSecureString
    $b = Read-Host "Same password again" -AsSecureString
    if (-not (Test-SamePassword $a $b)) { Stop-Release "The two passwords differ. Nothing changed." }
    if ($a.Length -lt 20) { Stop-Release "The password is shorter than 20 characters. Nothing changed." }
    if (Invoke-WithPassword $a @("-protect-release-key", $key)) { Stop-Release "Could not protect the key. Nothing changed." }
    Write-Host ""
    Write-Host "Done. Replace your backup copy of release.key with this new file now," -ForegroundColor Green
    Write-Host "and delete the old, unprotected backup." -ForegroundColor Green
    exit 0
}

if ((Get-Content $key -TotalCount 1) -notlike "hp2coop-release-key-v1*") {
    Stop-Release "release.key is not protected by a password yet. Run protect-key.bat first."
}
if (-not $Version) { $Version = (Get-Content (Join-Path $root "VERSION") -TotalCount 1).Trim() }
if ($Version -notmatch '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$') { Stop-Release "VERSION must look like 1.2.3, not '$Version'" }

# The GitHub CLI publishes the release; check it first, not after signing.
$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh -and (Test-Path "$env:ProgramFiles\GitHub CLI\gh.exe")) { $gh = "$env:ProgramFiles\GitHub CLI\gh.exe" }
if (-not $gh) { Stop-Release "The GitHub CLI is missing. Install it: winget install --id GitHub.cli, then gh auth login" }
& $gh auth status *> $null
if ($LASTEXITCODE) { Stop-Release "The GitHub CLI is not signed in. Run: gh auth login" }

# Only sign exactly what is on GitHub, and only code you know.
Write-Host "Comparing with GitHub ..."
$branch = (git -C $root rev-parse --abbrev-ref HEAD).Trim()
if ($branch -ne "main") { Stop-Release "You are on branch '$branch'. Releases are made from main." }
git -C $root fetch -q origin
if ($LASTEXITCODE) { Stop-Release "Could not reach GitHub (git fetch failed). No release without comparing first." }
if (git -C $root status --porcelain) { Stop-Release "There are uncommitted changes. Commit and push them first, then release." }
$foreign = @(git -C $root --no-pager log --reverse --format="%h %an: %s" HEAD..origin/main)
if ($foreign.Count) {
    Write-Host ($foreign -join "`n")
    Stop-Release "GitHub has commits that are not on this PC (above). If you did not make them, someone else did: check them before anything else. Do not release."
}
if (@(git -C $root --no-pager log --oneline origin/main..HEAD).Count) { Stop-Release "This PC has commits that are not on GitHub yet. Push first, then release." }
if (git -C $root ls-remote --tags origin "refs/tags/v$Version") { Stop-Release "GitHub already has the tag v$Version. Raise the number in VERSION first." }

# Each release must be newer than the one online; launchers refuse older ones anyway.
# gh writes "release not found" to stderr; Windows PowerShell would stop on that with "Stop".
$ErrorActionPreference = "Continue"
$lastTag = (& $gh release view -R $ghRepo --json tagName -q .tagName 2>&1 | Out-String).Trim()
$ghExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"
if ($ghExit) {
    if ($lastTag -notmatch "release not found") { Stop-Release "Could not ask GitHub for the newest release: $lastTag" }
    Write-Host "No release on GitHub yet - this is the first one."
    $lastTag = ""
} elseif ([version]$lastTag.TrimStart("v") -ge [version]$Version) {
    Stop-Release "Version $Version is not newer than the release online ($($lastTag.TrimStart('v'))). Raise the number in VERSION first."
}

# What players read on GitHub: the sections of CHANGELOG.md for every version
# after the last release up to this one (versions in between were never out).
$parts = [ordered]@{}; $cur = ""
foreach ($line in (Get-Content -Encoding utf8 $changelog)) {
    if ($line -match '^## ') {
        $cur = ""
        if ($line.Trim() -match '^## ([0-9]+\.[0-9]+\.[0-9]+)$') {
            $v = $Matches[1]
            if ($v -eq $Version -or ($lastTag -and [version]$v -gt [version]$lastTag.TrimStart("v") -and [version]$v -lt [version]$Version)) {
                $cur = $v; $parts[$cur] = @()
            }
        }
        continue
    }
    # which version both need: only this release's line still counts
    if ($cur -and ($cur -eq $Version -or $line -notmatch '^- Host and guest need version ')) { $parts[$cur] += $line }
}
if (-not ($parts[$Version] -join "").Trim()) { Stop-Release "CHANGELOG.md has no section '## $Version'. Write there what is new for players (commit and push it), then release." }
$section = ($parts.Keys | ForEach-Object {
    $text = ($parts[$_] -join "`n").Trim()
    if ($parts.Count -gt 1) { "### $_`n`n$text" } else { $text }
}) -join "`n`n"

Write-Host ""
Write-Host "These commits go into release $($Version):" -ForegroundColor Cyan
$range = "HEAD"
if ($lastTag) {
    git -C $root fetch -q origin "refs/tags/$($lastTag):refs/tags/$lastTag"
    $range = "$lastTag..HEAD"
}
$commits = @(git -C $root --no-pager log --reverse --format="%h %ad %an: %s" --date=short -n 30 $range)
Write-Host (($commits | ForEach-Object { "  $_" }) -join "`n")
$ok = Read-Host "Are all of these yours, and do you know what they change? Type yes"
if ($ok -ne "yes") { Stop-Release "Stopped. Nothing was signed." }

& (Join-Path $root "build.ps1") -Version $Version
if ($LASTEXITCODE) { Stop-Release "build failed" }
$out = Join-Path $root "dist\release-$Version"
New-Item -ItemType Directory -Force $out | Out-Null
$relExe = Join-Path $out "HP2Coop-$Version.exe"
Copy-Item $exe $relExe -Force

$signed = $false
for ($try = 1; $try -le 3 -and -not $signed; $try++) {
    $pw = Read-Host "Password for release.key" -AsSecureString
    $signed = -not (Invoke-WithPassword $pw @("-sign-release", $relExe, "-key", $key, "-release-version", $Version, "-out", (Join-Path $out "latest.json")))
}
if (-not $signed) { Stop-Release "Signing failed. Nothing to upload." }

# Publish: tag this commit, push the tag, and attach both files to its GitHub release.
git -C $root tag -f "v$Version" | Out-Null
git -C $root push -q origin "v$Version"
if ($LASTEXITCODE) { Stop-Release "Could not push the tag v$Version. The release is signed but not online; run release.bat again." }
$notes = Join-Path $out "notes.md"
$notesText = "## What's new`n`n$section`n`n## Install`n`nNew here: download HP2Coop-$Version.exe below, put it into your game folder next to System and start it. Already have the launcher: it offers this version itself; one click installs it."
[IO.File]::WriteAllText($notes, $notesText, (New-Object Text.UTF8Encoding $false))
& $gh release create "v$Version" $relExe (Join-Path $out "latest.json") -R $ghRepo --verify-tag --title "HP2 Coop $Version" --notes-file $notes
if ($LASTEXITCODE) { Stop-Release "Could not create the GitHub release. The release is signed but not online; run release.bat again." }

Write-Host ""
Write-Host "Release $Version is online." -ForegroundColor Green
Write-Host "Launchers offer it at their next start or with Check now."
Write-Host "New players download HP2Coop-$Version.exe from https://github.com/$ghRepo/releases/latest"
