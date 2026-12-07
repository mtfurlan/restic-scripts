#!/bin/bash
# based off of https://github.com/restic/restic/issues/3073#issuecomment-2351088847
set -euo pipefail
DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

h ()
{
    if [ $# != 0 ]; then
        exec >&2 # redirect everything to stderr
        echo "$*"
    fi

    cat <<EOF
Usage: $(basename "${BASH_SOURCE[0]}") [OPTION]... <target> [snapshot]
  show versions of <target> or <target> at version [snapshot]
Available options:
  -v, --verbose[=N]   Increase verbosity, or set it to N
  -q, --quiet         Set verbosity to 0
  -h, --help          Display this help and exit
EOF

    exit $(( $# != 0 ))
}

msg() { >&2 printf '%s\n' "$*"; }
die() {
    msg "[${FUNCNAME[1]}:${BASH_LINENO[0]}] ${1-}"
    exit "${2:-1}"
}

verbosity=0
logLevelGE()
{
    (( ${verbosity:-0} >= ${1:?must pass log level} ))
}

log()
{
    if logLevelGE "${1:?must pass log level}"; then
        shift
        msg "$@"
    fi
}




if ! PARSED_ARGS=$(getopt -o vqh --long verbose::,quiet,help -n "$0" -- "$@") ; then
    h "getopt issue ^"
fi
eval set -- "$PARSED_ARGS"

while true ; do
    case "$1" in
	-v) verbosity=$((verbosity+1)); shift ;;
	--verbose)
	    if [[ -z "$2" ]]; then verbosity=$((verbosity+1))
	    elif [[ "$2" =~ ^[0-9]+$ ]]; then verbosity=$((10#$2))
	    else h "verbosity must be numeric, got '$2'"
	    fi; shift 2 ;;
	-q|--quiet) verbosity=0; shift ;;
	-h|--help) h ;;
	--) shift ; break ;;
	*) die "issue parsing args, unexpected argument '$1'!" ;;
    esac
done

target=${1:-}
if [[ -z "$target" ]]; then
    h "need to pass in target"
fi
snapshot=${2:-}

mountpoint=$(mktemp -dt restic_find_version.XXXXXX)

#shellcheck disable=SC2034 # incorrect unused
coproc restic_mount {
    "$DIR/restic" --no-lock mount "$mountpoint" &>/dev/null
}
cleanup()
{
    #shellcheck disable=SC2154 # coproc defines restic_mount_PID
    kill -SIGINT "$restic_mount_PID"
    sleep 5
    umount "$mountpoint"
    rmdir "$mountpoint"
    disown
}
trap cleanup EXIT

while kill -0 "$restic_mount_PID" && [ "$(find "$mountpoint" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)" -eq 0 ]; do
    sleep 1
done


if [ -n "$snapshot" ]; then
    [ -d "$mountpoint/snapshots/$snapshot" ] && {
	[ -f "$mountpoint/snapshots/$snapshot/$target" ] && cat "$mountpoint/snapshots/$snapshot/$target" 2>/dev/null
    }
else
    tab=$'\t'
    versions=()
    # snapshots are in YYYY-MM-DD...
    # sort new to old
    while IFS= read -r -d '' snapshotDir <&3; do
	snapshot=$(basename "$snapshotDir")
	if [ ! -f "$snapshotDir/$target" ]; then
	    echo "not a file in $snapshot"
	else
	    cksum="$(cksum "$snapshotDir/$target" 2>/dev/null)"
	    cksum="${cksum%%[[:space:]]*}"
	    mtime=$(stat -c %Y "$snapshotDir/$target")
	    echo "${snapshot}${tab}${cksum}${tab}${mtime}"
	    versions+=("${snapshot}${tab}${cksum}${tab}${mtime}")
	fi
    done 3< <(find "$mountpoint/snapshots" -mindepth 1 -maxdepth 1 -type d -print0 | sort -rnz)
    echo "count: ${#versions[@]}"
    printf "%s\n" "${versions[@]}"
    lastChecksum=
    lastMtime=
    for line in "${versions[@]}"; do
	IFS=$'\t' read -r version checksum mtime <<< "$line"
	if [[ -z "$checksum" ]]; then
	    echo "failed to parse '$line'"
	elif [[ "$checksum" != "$lastChecksum" ]] || [[ "$mtime" != "$lastMtime" ]]; then
	    lastChecksum=$checksum
	    lastMtime=$mtime
	    echo "$version $(date -d "@$mtime" +"%Y-%m-%d %H:%M:%S %Z")"
	fi
    done
fi
