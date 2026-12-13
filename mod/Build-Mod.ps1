# Builds HGame.u = hp2-coop-multiplayer + the HP2 Coop Launcher additions.
#
#   .\mod\Build-Mod.ps1 -CoopMod <hp2-coop-multiplayer folder> -GamePath <game folder>
#
# Needs: Python 3, and the co-op mod's dev toolchain (run its SetupDev.bat once).
# Our files in mod\src are laid over the co-op mod's sources; files with the
# same name replace theirs. The result goes to <GamePath>\System\HGame.u (and
# the instances\P* sandboxes) and to dist\mod\HGame.u.

param(
    [Parameter(Mandatory = $true)][string]$CoopMod,
    [Parameter(Mandatory = $true)][string]$GamePath
)
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$CoopMod = (Resolve-Path -LiteralPath $CoopMod).Path
$GamePath = (Resolve-Path -LiteralPath $GamePath).Path

$injector = Join-Path $CoopMod 'tools\unrealscript-injector\compiler.py'
$decompile = Join-Path $CoopMod 'tools\HP2UScriptDecompile'
if (-not (Test-Path -LiteralPath $injector) -or -not (Test-Path -LiteralPath $decompile)) {
    throw "Co-op mod toolchain not found. Run SetupDev.bat in $CoopMod once."
}
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    throw 'Python 3 was not found on PATH.'
}
if (-not (Test-Path -LiteralPath (Join-Path $GamePath 'System\Game.exe'))) {
    throw "Not a game folder: $GamePath"
}

# Never kill anything: ask the user to close running games instead.
$running = Get-CimInstance Win32_Process -Filter "Name='game.exe'" |
    Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($GamePath, [StringComparison]::OrdinalIgnoreCase) }
if ($running) { throw 'Close the game first (game.exe from this folder is running).' }

# 1. Sources: co-op mod + our overlay.
$build = Join-Path $PSScriptRoot 'build'
if (Test-Path -LiteralPath $build) { Remove-Item -LiteralPath $build -Recurse -Force }
New-Item -ItemType Directory -Path $build | Out-Null
Copy-Item -LiteralPath (Join-Path $CoopMod 'mod\src\HP2Coop') -Destination $build -Recurse
$ours = Join-Path $PSScriptRoot 'src\HP2Coop\HGame\Classes'
Get-ChildItem -LiteralPath $ours -Filter *.uc | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $build 'HP2Coop\HGame\Classes') -Force
    Write-Host "  overlay $($_.Name)"
}

# Character list, generated from the launcher's characters.json.
python -I (Join-Path $PSScriptRoot 'gen_characters.py') (Join-Path $repo 'launcher\characters.json') (Join-Path $build 'HP2Coop\HGame\Classes\CoopCharacterList.uc')
if ($LASTEXITCODE -ne 0) { throw 'characters.json is invalid.' }

# Extra models built locally from the player's game files (Draconia).
& (Join-Path $PSScriptRoot 'draconia\Build-Draconia.ps1') -GamePath $GamePath

# 2. Compiler settings.
function To-JsonPath([string]$p) { ($p -replace '\\', '/').TrimEnd('/') + '/' }
$settings = Get-Content -LiteralPath (Join-Path $CoopMod 'mod\src\compiler_settings.example.json') -Raw | ConvertFrom-Json
$settings.default.source_path = To-JsonPath $decompile
$settings.default.out_dir = To-JsonPath $GamePath
[IO.File]::WriteAllText((Join-Path $build 'compiler_settings.json'), ($settings | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath (Join-Path $CoopMod 'tools\unrealscript-injector\compiler_settings.default.json') -Destination $build

# 3. Compile (ucc make through M212). inject.py wraps the injector so its
# cleanup cannot delete .uc files outside <game>\HGame\Classes.
# The injector does not always set an
# exit code, so success = HGame.u was rewritten and no error was printed.
$built = Join-Path $GamePath 'System\HGame.u'
$before = if (Test-Path -LiteralPath $built) { (Get-Item -LiteralPath $built).LastWriteTimeUtc } else { [datetime]::MinValue }
# UCC.exe asks for admin rights; it does not need them for a game folder the
# user can write to, so run it with the user's normal rights (no UAC prompt).
$oldCompat = $env:__COMPAT_LAYER
$env:__COMPAT_LAYER = 'RunAsInvoker'
Push-Location $build
try {
    $log = python -I (Join-Path $PSScriptRoot 'inject.py') (Split-Path -Parent $injector) 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
}
finally { Pop-Location; $env:__COMPAT_LAYER = $oldCompat }
$log | Set-Content -LiteralPath (Join-Path $build 'compile.log')
$failed = $code -ne 0 -or ($log -match 'compile error|Error,|Failure') -or -not (Test-Path -LiteralPath $built) -or
    (Get-Item -LiteralPath $built).LastWriteTimeUtc -le $before
if ($failed) {
    $log | Select-Object -Last 30 | ForEach-Object { Write-Host $_ }
    throw "Compile failed. Full output: $(Join-Path $build 'compile.log'); also see UCC.log in Documents\<M212 user folder>."
}

# 4. Point the sandboxes at the new file (hardlink, copy as fallback).
Get-ChildItem -LiteralPath (Join-Path $GamePath 'instances') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $sys = Join-Path $_.FullName 'System'
    if (-not (Test-Path -LiteralPath $sys)) { return }
    $dest = Join-Path $sys 'HGame.u'
    if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Force }
    New-Item -ItemType HardLink -Path $dest -Target $built -ErrorAction SilentlyContinue | Out-Null
    if (-not (Test-Path -LiteralPath $dest)) { Copy-Item -LiteralPath $built -Destination $dest }
    Write-Host "  linked $($_.Name)"
}

$dist = Join-Path $repo 'dist\mod'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
Copy-Item -LiteralPath $built -Destination (Join-Path $dist 'HGame.u') -Force
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $dist 'HGame.u')).Hash
"$hash  HGame.u" | Set-Content -LiteralPath (Join-Path $dist 'HGame.u.sha256') -Encoding ascii
Write-Host "Built $built"
Write-Host "SHA-256: $hash"
