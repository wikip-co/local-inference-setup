#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$HOME/Tools/nemotron-decision"
test -x "$base/venv/bin/python"
test -f "$HOME/Models/Nemotron-3.5-Decision-8B-BF16/config.json"
install -m 600 scripts/nemotron-server.py "$base/"
install -m 700 scripts/wait-nemotron.sh "$base/wait-ready.sh"
install -Dm 644 systemd/nemotron-decision.service "$HOME/.config/systemd/user/nemotron-decision.service"
systemctl --user daemon-reload
systemd-analyze --user verify "$HOME/.config/systemd/user/nemotron-decision.service"
