#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "Error: $ENV_FILE not found. Copy .env.example to .env first." >&2
  exit 1
fi

REVERSED_ID="$(grep -E '^GOOGLE_REVERSED_CLIENT_ID=' "$ENV_FILE" | head -n 1 | cut -d '=' -f 2- | tr -d "\"' \r")"

if [ -z "$REVERSED_ID" ]; then
  echo "Warning: GOOGLE_REVERSED_CLIENT_ID is empty in .env. Using placeholder." >&2
  REVERSED_ID="com.googleusercontent.apps.YOUR_REVERSED_CLIENT_ID"
fi

for TARGET_DIR in "$ROOT_DIR/ios/Flutter" "$ROOT_DIR/macos/Flutter"; do
  cat > "$TARGET_DIR/Secrets.xcconfig" <<EOF
// Generated from .env by tool/sync_env.sh — do not commit.
GOOGLE_REVERSED_CLIENT_ID=$REVERSED_ID
EOF
done

echo "Synced GOOGLE_REVERSED_CLIENT_ID to ios/Flutter/Secrets.xcconfig and macos/Flutter/Secrets.xcconfig."
