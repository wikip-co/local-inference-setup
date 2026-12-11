#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYSTEMD_USER_DIR="$HOME/.config/systemd/user"
PROFILE="qwen4-35b-a3b"
DO_START=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [--profile NAME] [--start]

Install research-llm.service (with WorkingDirectory=%h) and the chosen model
profile drop-in into $SYSTEMD_USER_DIR, then reload systemd.

Options:
  --profile NAME   Profile from systemd/profiles/<NAME>.conf (default: $PROFILE)
  --start          Start/restart research-llm.service and wait for /health
  -h, --help       Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) PROFILE="$2"; shift 2 ;;
    --start) DO_START=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

PROFILE_FILE="$REPO_ROOT/systemd/profiles/${PROFILE}.conf"
if [[ ! -f "$PROFILE_FILE" ]]; then
  echo "Profile not found: $PROFILE_FILE" >&2
  echo "Available profiles:" >&2
  ls -1 "$REPO_ROOT/systemd/profiles/" >&2
  exit 1
fi

mkdir -p "$SYSTEMD_USER_DIR/research-llm.service.d"
cp "$REPO_ROOT/systemd/research-llm.service" "$SYSTEMD_USER_DIR/research-llm.service"
cp "$PROFILE_FILE" "$SYSTEMD_USER_DIR/research-llm.service.d/99-active-profile.conf"

systemctl --user daemon-reload
echo "Installed $SYSTEMD_USER_DIR/research-llm.service"
echo "Installed $SYSTEMD_USER_DIR/research-llm.service.d/99-active-profile.conf ($PROFILE)"

if [[ "$DO_START" -eq 1 ]]; then
  systemctl --user restart research-llm.service
  "$REPO_ROOT/scripts/check-health.sh" --wait 180
fi
