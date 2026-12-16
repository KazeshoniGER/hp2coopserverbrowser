# Maintainer only: builds a signed release for the launcher's one-click update.
# Needs release.key in this folder (password-protected; never commit or share it).
# Usage: .\release.ps1              (version from the VERSION file)
#        .\release.ps1 -ProtectKey  (encrypt a plain release.key with a password, once)
# Result: dist\release-<version>\HP2Coop-<version>.exe and latest.json, pushed to
# the public repository kaze/hp2coop-releases, where launchers look for updates.
param([string]$Version = "", [switch]$ProtectKey)
$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$key = Join-Path $root "release.key"
$exe = Join-Path $root "dist\HP2Coop.exe"
$pwEnv = "HP2COOP_KEY_PASSWORD"
$relUrl = "https://bitbucket.org/kaze/hp2coop-releases.git"
$relRaw = "https://bitbucket.org/kaze/hp2coop-releases/raw/main/latest.json"
$relRepo = Join-Path $root "dist\releases-repo"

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

# Only sign exactly what is on Bitbucket, and only code you know.
Write-Host "Comparing with Bitbucket ..."
$branch = (git -C $root rev-parse --abbrev-ref HEAD).Trim()
if ($branch -ne "main") { Stop-Release "You are on branch '$branch'. Releases are made from main." }
git -C $root fetch -q origin
if ($LASTEXITCODE) { Stop-Release "Could not reach Bitbucket (git fetch failed). No release without comparing first." }
if (git -C $root status --porcelain) { Stop-Release "There are uncommitted changes. Commit and push them first, then release." }
$foreign = @(git -C $root --no-pager log --format="%h %an: %s" HEAD..origin/main)
if ($foreign.Count) {
    Write-Host ($foreign -join "`n")
    Stop-Release "Bitbucket has commits that are not on this PC (above). If you did not make them, someone else did: check them before anything else. Do not release."
}
if (@(git -C $root --no-pager log --oneline origin/main..HEAD).Count) { Stop-Release "This PC has commits that are not on Bitbucket yet. Push first, then release." }

# The release repository: a local copy in dist\releases-repo, always equal to Bitbucket.
if (-not (Test-Path (Join-Path $relRepo ".git"))) {
    git clone -q $relUrl $relRepo
    if ($LASTEXITCODE) { Stop-Release "Could not get $relUrl. Create it on Bitbucket first (public, empty)." }
}
git -C $relRepo config user.name Kaze
git -C $relRepo config user.email kaze@users.noreply.bitbucket.org
git -C $relRepo fetch -q origin
if ($LASTEXITCODE) { Stop-Release "Could not reach the release repository (git fetch failed)." }
if (git -C $relRepo status --porcelain) { Stop-Release "dist\releases-repo has changes nobody committed. Delete that folder and run again." }
if (git -C $relRepo rev-parse -q --verify origin/main) {
    $relForeign = @(git -C $relRepo --no-pager log --format="%h %an: %s" HEAD..origin/main)
    $relMine = @(git -C $relRepo --no-pager log --oneline origin/main..HEAD)
    if ($relMine.Count) { Stop-Release "dist\releases-repo has commits that are not on Bitbucket. Delete that folder and run again." }
    if ($relForeign.Count) {
        Write-Host "New on Bitbucket in hp2coop-releases:"; Write-Host ($relForeign -join "`n")
        $relOk = Read-Host "Did you make all of these releases yourself? Type yes"
        if ($relOk -ne "yes") { Stop-Release "Stopped. Check hp2coop-releases on Bitbucket before anything else." }
        git -C $relRepo merge -q --ff-only origin/main
    }
}

# Each release must be newer than the one online; launchers refuse older ones anyway.
$lastTag = ""
try {
    $ProgressPreference = "SilentlyContinue"
    $online = (Invoke-WebRequest $relRaw -UseBasicParsing).Content | ConvertFrom-Json
    $onlineVer = (($online.info) | ConvertFrom-Json).version
    if ($onlineVer -and ([version]$onlineVer -ge [version]$Version)) {
        Stop-Release "Version $Version is not newer than the release online ($onlineVer). Raise the number in VERSION first."
    }
    $lastTag = "v$onlineVer"
} catch {
    Write-Host "No release online yet (or not reachable) - going on."
}

Write-Host ""
Write-Host "These commits go into release $($Version):" -ForegroundColor Cyan
$range = "HEAD"
if ($lastTag -and (git -C $root tag -l $lastTag)) { $range = "$lastTag..HEAD" }
git -C $root --no-pager log --format="  %h %ad %an: %s" --date=short -n 30 $range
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

# Publish: only the newest exe stays in the release repository's files.
Get-ChildItem $relRepo -Filter "HP2Coop-*.exe" | Remove-Item -Force
# Stored byte for byte: no line-ending conversion on any PC.
Set-Content -Encoding ascii (Join-Path $relRepo ".gitattributes") "* -text"
Copy-Item $relExe, (Join-Path $out "latest.json") $relRepo -Force
git -C $relRepo add -A
git -C $relRepo commit -q -m "Release $Version"
git -C $relRepo push -q origin HEAD:main
if ($LASTEXITCODE) { Stop-Release "Could not push to hp2coop-releases. The release is signed but not online; run release.bat again later." }

# Marks what this release contains, for the next release's commit list.
git -C $root tag -f "v$Version" | Out-Null
git -C $root push -q origin "v$Version"

Write-Host ""
Write-Host "Release $Version is online." -ForegroundColor Green
Write-Host "Launchers offer it at their next start or with Check now."
Write-Host "New players download HP2Coop-$Version.exe from https://bitbucket.org/kaze/hp2coop-releases/src/main/"
