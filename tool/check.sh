#!/usr/bin/env bash
# Local/CI verification for Cosmic Trader.
#
# Runs the checks documented in AGENTS.md:
#   - dart format --set-exit-if-changed lib/ test/
#   - flutter analyze
#   - flutter test
#
# `--no-fatal-infos` is deliberate: the SDK currently reports deprecation
# infos for `package:flutter/material.dart` across the codebase, and those
# must not hide real errors or warnings. Errors and warnings still fail.
set -euo pipefail

cd "$(dirname "$0")/.."

echo "==> dart format --set-exit-if-changed lib/ test/"
dart format --output=none --set-exit-if-changed lib/ test/

echo "==> flutter analyze --no-fatal-infos"
flutter analyze --no-fatal-infos

echo "==> flutter test"
flutter test
