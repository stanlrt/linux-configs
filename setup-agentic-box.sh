#!/usr/bin/env bash
# Kept for old instructions. Same as: ./setup.sh --only cli,shell,browser,disk
exec "$(dirname "${BASH_SOURCE[0]}")/setup.sh" --only cli,shell,browser,disk "$@"
