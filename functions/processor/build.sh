#!/usr/bin/env bash
# Builds the Lambda package with Linux (manylinux) wheels. Used by CI.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build
pip install -r requirements.txt --target build \
  --platform manylinux2014_x86_64 --implementation cp \
  --python-version 3.12 --only-binary=:all: --upgrade
cp handler.py build/
echo "Lambda package ready in functions/processor/build"