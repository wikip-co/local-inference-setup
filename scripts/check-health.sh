#!/usr/bin/env bash
set -euo pipefail

PORT="${LOCAL_LLM_PORT:-8080}"
HOST="${LOCAL_LLM_HOST:-127.0.0.1}"
WAIT_SECONDS=0
DO_PROBE=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [--port PORT] [--wait SECONDS] [--probe]

Check systemd status, /health, and /v1/models for the local llama.cpp server.

Options:
  --port PORT      Loopback port to inspect (default: $PORT)
  --wait SECONDS   Poll /health up to SECONDS for readiness (default: 0)
  --probe          Send a tiny 16-token completion to verify generation & timings
  -h, --help       Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="$2"; shift 2 ;;
    --wait) WAIT_SECONDS="$2"; shift 2 ;;
    --probe) DO_PROBE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

BASE_URL="http://${HOST}:${PORT}"

echo "=== Systemd units ==="
systemctl --user status research-llm inkling-llm medgemma-llm --no-pager 2>&1 | grep -E "●|Active:|Loaded:|Main PID:" || true

if [[ "$WAIT_SECONDS" -gt 0 ]]; then
  echo "=== Waiting up to ${WAIT_SECONDS}s for $BASE_URL/health ==="
  ready=0
  for i in $(seq 1 "$WAIT_SECONDS"); do
    if curl -sf -m 2 "$BASE_URL/health" >/dev/null 2>&1; then
      echo "Ready after ${i}s"
      ready=1
      break
    fi
    sleep 1
  done
  if [[ "$ready" -ne 1 ]]; then
    echo "Server did not become healthy within ${WAIT_SECONDS}s" >&2
    journalctl --user -u research-llm -n 30 --no-pager || true
    exit 1
  fi
fi

echo "=== Health ==="
curl -sf -m 5 "$BASE_URL/health"
echo ""

echo "=== Loaded Models ==="
curl -sf -m 5 "$BASE_URL/v1/models"
echo ""

if [[ "$DO_PROBE" -eq 1 ]]; then
  echo "=== Probe Completion ==="
  curl -sf -m 30 "$BASE_URL/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -d '{"model":"local","max_tokens":16,"temperature":0,"chat_template_kwargs":{"enable_thinking":false},"messages":[{"role":"user","content":"Reply with OK."}]}' \
    | python3 -c "import sys, json; d=json.load(sys.stdin); print('content:', repr(d['choices'][0]['message'].get('content'))); print('timings:', d.get('timings', d.get('usage')))"
fi
