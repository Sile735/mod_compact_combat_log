#!/usr/bin/env bash
# Builds mod_compact_combat_log-<version>.zip with the same layout the game expects. Never overwrites a zip.
set -euo pipefail

cd "$(dirname "$0")"

MOD_NAME="mod_compact_combat_log"
VERSION="$(sed -n 's/.*Version = "\([^"]*\)".*/\1/p' scripts/\!mods_preload/*.nut | head -n 1)"
ZIP_FILE="${MOD_NAME}-${VERSION}.zip"
CONTENTS=(scripts compact_log ui gfx)

if ! command -v zip >/dev/null 2>&1; then
	echo "error: 'zip' is required but was not found in PATH" >&2
	exit 1
fi

for dir in "${CONTENTS[@]}"; do
	if [ ! -d "${dir}" ]; then
		echo "error: missing directory '${dir}'" >&2
		exit 1
	fi
done

if [ -e "${ZIP_FILE}" ]; then
	echo "error: ${ZIP_FILE} already exists, move it away first" >&2
	exit 1
fi

zip -r "${ZIP_FILE}" "${CONTENTS[@]}" \
	-x '*.DS_Store' '*.swp' '*~'

echo "Created $(pwd)/${ZIP_FILE}"
