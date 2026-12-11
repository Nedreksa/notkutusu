# Builds the Lambda package with Linux (manylinux) wheels.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
Remove-Item -Recurse -Force build -ErrorAction SilentlyContinue
pip install -r requirements.txt --target build `
  --platform manylinux2014_x86_64 --implementation cp `
  --python-version 3.12 --only-binary=:all: --upgrade
Copy-Item handler.py build\
Write-Host "Lambda package ready in functions/processor/build"