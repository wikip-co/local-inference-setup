#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DROPIN_DIR="$HOME/.config/systemd/user/research-llm.service.d"
ACTIVE_DROPIN="$DROPIN_DIR/99-active-profile.conf"

if [[ $# -ne 1 || "$1" == "-h" || "$1" == "--help" ]]; then
  echo "Usage: $(basename "$0") <profile-name>"
  echo "Available profiles in $REPO_ROOT/systemd/profiles/:"
  for f in "$REPO_ROOT/systemd/profiles/"*.conf; do
    echo "  - $(basename "$f" .conf)"
  done
  exit 0
fi

PROFILE="$1"
PROFILE_FILE="$REPO_ROOT/systemd/profiles/${PROFILE}.conf"
if [[ ! -f "$PROFILE_FILE" ]]; then
  echo "Profile not found: $PROFILE_FILE" >&2
  exit 1
fi

mkdir -p "$DROPIN_DIR"
cp "$PROFILE_FILE" "$ACTIVE_DROPIN"
echo "Activated profile '$PROFILE' -> $ACTIVE_DROPIN"

systemctl --user daemon-reload
systemctl --user restart research-llm.service
"$REPO_ROOT/scripts/check-health.sh" --wait 180
