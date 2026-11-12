#!/usr/bin/env bash
set -euo pipefail
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

. "$DIR/config.env"

set -x
"$DIR/restic"  cat config >/dev/null 2>&1  || restic init
"$DIR/restic" backup \
    --exclude-caches \
    --one-file-system \
    --exclude-file="$DIR/excludes" \
    "${BACKUP_TARGETS[@]}" \
    "$@"
