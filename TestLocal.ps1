# Developer test: starts TWO launchers on this PC (profiles "host" and
# "client"), each with its own settings. Host a lobby in one window and join
# it from the other to test the full connection with two game instances.
# Normal players never need this: one launcher always runs one game.
$exe = Join-Path $PSScriptRoot "dist\HP2Coop.exe"
if (-not (Test-Path $exe)) { throw "Build first: .\build.ps1" }
Start-Process $exe -ArgumentList "--profile", "host"
Start-Process $exe -ArgumentList "--profile", "client"
