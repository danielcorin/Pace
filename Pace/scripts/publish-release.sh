#!/bin/bash
# Runs the shared tools/publish-release.sh for this app; fix behavior there, not here.
app="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MACAPP_ROOT="$app" exec "$app/../tools/publish-release.sh" "$@"
