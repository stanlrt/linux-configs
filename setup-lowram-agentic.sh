#!/usr/bin/env bash
# Kept for old instructions. Same as: ./setup.sh --only lowram
exec "$(dirname "${BASH_SOURCE[0]}")/setup.sh" --only lowram "$@"
