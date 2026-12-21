#!/usr/bin/env bash
set -euo pipefail

REMOTE="${REMOTE:-cube}"
TARGET="/opt/hexpad"

if [ -z "${REMOTE}" ]; then
  echo "missing REMOTE" >&2
  exit 1
fi

rsync -av --delete ./build/ "${REMOTE}:${TARGET}/"
ssh "${REMOTE}" "systemctl restart hexpad"
