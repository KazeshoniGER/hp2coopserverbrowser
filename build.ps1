# Builds dist\HP2Coop.exe and prints its SHA-256 checksum.
# Usage: .\build.ps1 [-Version 0.1.0]
param([string]$Version = "dev")
$ErrorActionPreference = "Stop"

$go = (Get-Command go -ErrorAction SilentlyContinue).Source
if (-not $go) { $go = "C:\Program Files\Go\bin\go.exe" }
if (-not (Test-Path $go)) { throw "Go not found. Install it with: winget install GoLang.Go" }

$root = $PSScriptRoot
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null
$exe = Join-Path $dist "HP2Coop.exe"

Push-Location (Join-Path $root "launcher")
try {
    & $go vet ./...
    if ($LASTEXITCODE -ne 0) { throw "go vet failed" }
    $env:CGO_ENABLED = "0"
    & $go build -trimpath -buildvcs=false -ldflags "-s -w -X main.version=$Version" -o $exe .
    if ($LASTEXITCODE -ne 0) { throw "go build failed" }
} finally {
    Pop-Location
}

$hash = (Get-FileHash $exe -Algorithm SHA256).Hash
"$hash  HP2Coop.exe" | Set-Content -Encoding ascii (Join-Path $dist "HP2Coop.exe.sha256")
Write-Host "Built $exe"
Write-Host "SHA-256: $hash"
