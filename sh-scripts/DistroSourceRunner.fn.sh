#!/usr/bin/env bash

if [ -z "$MMDAPP" ] ; then
	set -e
	export MMDAPP="$( cd "$( dirname "$0" )/../../../.." && pwd )"
	echo "$0: Working in: $MMDAPP" >&2
	[ -d "$MMDAPP/.local" ] || ( echo "⛔ ERROR: expecting '.local' directory." >&2 && exit 1 )
fi

DistroSourceRunner(){
	case "$1" in
		''|--help|--help-syntax)
			. "$MDLT_ORIGIN/myx/myx.distro-source/sh-lib/help/Help.DistroSourceRunner.include"
			[ -n "$1" ] || return 1
			return 0
		;;
		--keep)
			echo "DistroSourceRunner: ⛔ ERROR: --keep is called by the runner alone" >&2
			return 1
		;;
	esac
	type python3 > /dev/null 2>&1 || { echo "DistroSourceRunner: ⛔ ERROR: the runner needs python3 on this host" >&2 ; return 1 ; }
	python3 -B "$MDLT_ORIGIN/myx/myx.distro-source/sh-lib/runner/SourceRunner.py" "$@"
}

case "$0" in
	*/sh-scripts/DistroSourceRunner.fn.sh)
		## The runner reads no index, so the distro context is not loaded.
		export MDLT_ORIGIN="${MDLT_ORIGIN:=$MMDAPP/.local}"

		DistroSourceRunner "$@"
	;;
esac
