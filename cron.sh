#!/usr/bin/env bash
set -euo pipefail
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

git -C "$DIR" pull || true

. "$DIR/config.env"

if ! timeout 1 nslookup "$_RESTIC_SERVER" >/dev/null; then
    echo "cannot resolve backup server, not backing up"
    exit 0;
fi

"$DIR/backup.sh"
