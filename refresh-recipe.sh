#!/usr/bin/env bash
# Re-fetch the Linux Docker recipe from a ServiceNow instance.
#
# Usage:
#   ./refresh-recipe.sh https://devNNNNNN.service-now.com admin PASSWORD
#
# The recipe URL is pulled via the instance's `mid_server_download_ui.do`
# page (same source as the "Linux Docker Recipe" copy-link in the UI).
# Extracts Dockerfile + asset/ in place, overwriting the committed ones.
set -euo pipefail

INSTANCE="${1:?instance URL required (e.g. https://devNNNNNN.service-now.com)}"
USER="${2:?admin username required}"
PASS="${3:?admin password required}"

INSTANCE="${INSTANCE%/}"
HTML=$(curl -sfL -u "$USER:$PASS" "$INSTANCE/mid_server_download_ui.do")
PKG=$(printf '%s' "$HTML" | grep -oE "id=\"mid_packages\"[^>]*value=\"[^\"]*\"" | head -1 | sed -E 's/.*value="([^"]*)".*/\1/' | sed 's/&quot;/"/g')
if [[ -z "$PKG" ]]; then
  echo "error: could not parse mid_packages value from $INSTANCE" >&2
  exit 1
fi
URL=$(printf '%s' "$PKG" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["linux64DockerRecipe"]["uri"])')

echo "recipe URL: $URL"
ZIP="$(basename "$URL")"
curl -sLO "$URL"
rm -rf asset Dockerfile
unzip -o "$ZIP" Dockerfile 'asset/*' >/dev/null
rm -f "$ZIP"
echo "extracted. review with: git diff Dockerfile asset/"
