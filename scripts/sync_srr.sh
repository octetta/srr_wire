#!/usr/bin/env bash
set -euo pipefail

SRR_SRC="${1:-../srr}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEST="${ROOT_DIR}/priv/vectors"

if [ ! -f "${SRR_SRC}/tests/vectors.json" ]; then
    echo "error: srr repo with tests/vectors.json not found at ${SRR_SRC}" >&2
    exit 1
fi

mkdir -p "${DEST}"
cp "${SRR_SRC}/tests/vectors.json" "${DEST}/vectors.json"

SRR_VER="$(cat "${SRR_SRC}/VERSION" 2>/dev/null || echo "unknown")"
SRR_SHA="$(git -C "${SRR_SRC}" rev-parse HEAD 2>/dev/null || echo "unknown")"
printf "%s %s\n" "${SRR_VER}" "${SRR_SHA}" > "${DEST}/SRR_REV"

echo "Synced srr vectors v${SRR_VER} @ ${SRR_SHA} -> ${DEST}"
