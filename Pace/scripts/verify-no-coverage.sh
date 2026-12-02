#!/bin/bash
# Runs the shared tools/verify-no-coverage.sh; fix behavior there, not here.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)/tools/verify-no-coverage.sh" "$@"
