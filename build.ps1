# Builds dist\HP2Coop.exe and prints its SHA-256 checksum.
# Usage: .\build.ps1 [-Version 0.1.0] [-Interactive]
# Without -Version the version comes from the VERSION file, so a launcher
# built from the downloaded repository matches the signed release of it.
# Without Go installed it downloads the official Go zip once (checksum
# checked) into .tools\go inside this folder; nothing is installed.
# -Interactive (used by build.bat): offers to copy the exe into the game
# folder and waits for a key at the end.
param([string]$Version = "", [switch]$Interactive)
$ErrorActionPreference = "Stop"
if (-not $Version) {
    $vf = Join-Path $PSScriptRoot "VERSION"
    $Version = if (Test-Path $vf) { (Get-Content $vf -TotalCount 1).Trim() } else { "dev" }
}
if ($Version -notmatch '^(dev|[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4})$') { throw "Version must look like 1.2.3" }

# Official Go release used when Go is not installed (from go.dev/dl).
$goVersion = "go1.27.5"
$goZipSha256 = "d32fac0b088b92c35df5c230fd5e8a71f3b68c5196c5c53dd349cbcb989e1847"

$root = $PSScriptRoot

function Get-Go {
    $cmd = (Get-Command go -ErrorAction SilentlyContinue).Source
    if ($cmd) { return $cmd }
    foreach ($p in @("C:\Program Files\Go\bin\go.exe", (Join-Path $root ".tools\go\bin\go.exe"))) {
        if (Test-Path $p) { return $p }
    }
    $tools = Join-Path $root ".tools"
    New-Item -ItemType Directory -Force $tools | Out-Null
    $zip = Join-Path $tools "$goVersion.windows-amd64.zip"
    Write-Host "Go is not installed. Downloading $goVersion (about 80 MB, only once) ..."
    $ProgressPreference = "SilentlyContinue"
    Invoke-WebRequest "https://go.dev/dl/$goVersion.windows-amd64.zip" -OutFile $zip
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    if ($hash -ne $goZipSha256) {
        Remove-Item $zip -Force
        throw "The downloaded Go file has the wrong checksum. Nothing was used. Please try again later."
    }
    Write-Host "Unpacking Go ..."
    Expand-Archive $zip -DestinationPath $tools -Force
    Remove-Item $zip -Force
    return (Join-Path $tools "go\bin\go.exe")
}

function Copy-ToGame([string]$exe) {
    Write-Host ""
    Write-Host "Copy HP2Coop.exe into your game folder now?"
    Write-Host "Paste the game folder (the one that contains the System folder) and press Enter,"
    Write-Host "or just press Enter to skip:"
    $dir = (Read-Host).Trim().Trim('"')
    if (-not $dir) { return }
    if (-not (Test-Path (Join-Path $dir "System\Game.exe"))) {
        Write-Host "That folder has no System\Game.exe. Copy dist\HP2Coop.exe there yourself." -ForegroundColor Yellow
        return
    }
    try {
        Copy-Item $exe (Join-Path $dir "HP2Coop.exe") -Force
        Write-Host "Copied. Start HP2Coop.exe in $dir" -ForegroundColor Green
    } catch {
        Write-Host "Could not copy (no permission). Right-click build.bat and choose 'Run as administrator', or copy dist\HP2Coop.exe there yourself." -ForegroundColor Yellow
    }
}

try {
    $go = Get-Go
    $dist = Join-Path $root "dist"
    New-Item -ItemType Directory -Force $dist | Out-Null
    $exe = Join-Path $dist "HP2Coop.exe"

    # what the launcher shows under "What's new?" (go:embed cannot reach outside its folder)
    Copy-Item (Join-Path $root "CHANGELOG.md") (Join-Path $root "launcher\web\changelog.md") -Force

    Write-Host "Building HP2Coop.exe ..."
    Push-Location (Join-Path $root "launcher")
    try {
        & $go vet ./...
        if ($LASTEXITCODE -ne 0) { throw "go vet failed" }
        $env:CGO_ENABLED = "0"
        # name, version and description for Windows (Properties > Details)
        & $go run versioninfo.go $Version
        if ($LASTEXITCODE -ne 0) { throw "the version details could not be written" }
        # (-tags=: never the test-only code, whatever GOFLAGS says)
        & $go build -tags= -trimpath -buildvcs=false -ldflags "-H=windowsgui -X main.version=$Version" -o $exe .
        if ($LASTEXITCODE -ne 0) { throw "go build failed" }
    } finally {
        Pop-Location
    }

    $hash = (Get-FileHash $exe -Algorithm SHA256).Hash
    "$hash  HP2Coop.exe" | Set-Content -Encoding ascii (Join-Path $dist "HP2Coop.exe.sha256")
    Write-Host "Built $exe" -ForegroundColor Green
    Write-Host "SHA-256: $hash"
    if ($Interactive) { Copy-ToGame $exe }
} catch {
    Write-Host ""
    Write-Host "Build failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Copy the text of this window and ask for help."
    if (-not $Interactive) { exit 1 }
}
if ($Interactive) {
    Write-Host ""
    Read-Host "Press Enter to close this window"
}
