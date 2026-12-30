#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="${TEST_APP_PATH:-$ROOT_DIR/build/PlayCover/Release/PlayCover.app}"
TMP_TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_TEST_DIR"' EXIT

# 1. Compile & run the verification binary against the real production sources
swiftc -parse-as-library -O \
  "$ROOT_DIR/PlayCover/PlayCover/Pro/Sources/ProSourceModels.swift" \
  "$ROOT_DIR/PlayCover/PlayCover/Pro/Services/ProFileOps.swift" \
  "$ROOT_DIR/PlayCover/PlayCover/Pro/Downloads/ProDownloadStore.swift" \
  "$ROOT_DIR/PlayCover/PlayCover/Pro/Services/ProIPAInspector.swift" \
  "$ROOT_DIR/PlayCover/PlayCover/Pro/Sources/ProAppStoreCatalog.swift" \
  "$ROOT_DIR/Tests/PlayCoverProVerification.swift" \
  -o "$TMP_TEST_DIR/PlayCoverProVerification"

TEST_APP_PATH="$APP_PATH" "$TMP_TEST_DIR/PlayCoverProVerification"

# 2. Verify codesign of built PlayCover.app
echo "==> Verifying codesign of PlayCover.app..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
echo "==> All automated verifications passed!"
