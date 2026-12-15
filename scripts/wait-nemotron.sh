#!/usr/bin/env bash
set -eu
while (( SECONDS < 170 )); do
  if curl --noproxy '*' -fs --max-time 2 http://127.0.0.1:8095/health | grep -q 'nemotron-3.5-decision-8b-bf16'; then
    exit 0
  fi
  sleep 1
done
echo 'Nemotron readiness timed out' >&2
exit 1
