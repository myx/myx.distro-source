#!/usr/bin/env bash

if [ -z "$MMDAPP" ] ; then
	set -e
	export MMDAPP="$( cd "$( dirname "$0" )/../../../.." && pwd )"
	echo "$0: Working in: $MMDAPP" >&2
	[ -d "$MMDAPP/.local" ] || ( echo "⛔ ERROR: expecting '.local' directory." >&2 && exit 1 )
fi

BuildOutputFromCached(){
	case "$1" in
		--help|--help-syntax)
			. "$MDLT_ORIGIN/myx/myx.distro-source/sh-lib/help/Help.BuildOutputFromCached.include"
			return 0
		;;
	esac

	set -e
	echo "BuildOutputFromCached: started: builders base directory, $MMDAPP/source $MDSC_SOURCE" >&2

	local MDSC_BUILD_CONTINUE=

	while true ; do
		case "$1" in
			--continue)
				MDSC_BUILD_CONTINUE=y; shift; continue
			;;
			*)
				break
			;;
		esac
	done

	#### want to run in separate process anyways
	(

		RebuildOutputFromCachedBuilderRaw(){
			set -e
			
			local BUILDER="$1"
			local builderProject="${BUILDER%/builders/*}"
			builderProject="${builderProject##*/source/}"
			builderProject="${builderProject##*/sources/}"
			echo "BuildOutputFromCached: ${BUILDER##*/} builder started" >&2
			#### want to run in separate process anyways
			set +e
			( set -e -o pipefail ; . "$BUILDER" ) 1>&2
			local builderStatus=$?
			set -e
			[ 0 != "$builderStatus" ] || {
				echo "BuildOutputFromCached: ${BUILDER##*/} builder done." >&2
				return 0
			}
			echo "⛔ ERROR: BuildOutputFromCached: ${BUILDER##*/} failed!" >&2
			Distro DistroBuildProblems --add output BuildOutputFromCached "$builderProject" "builders/${BUILDER##*/builders/}" "builder failed with status $builderStatus"
			if [ -z "$MDSC_BUILD_CONTINUE" ]; then
				Distro DistroBuildProblems --print output
				set +e ; return 1
			fi
			echo "⛔ ERROR: BuildOutputFromCached: --continue used, continuing after error!" >&2
		}

		set -e

		export BUILD_STAMP
		BUILD_STAMP="$( 
			if [ -z "$MDSC_CACHED/build-time-stamp.txt" ]; then
				date -u -r "$MDSC_CACHED/build-time-stamp.txt" "+%Y%m%d%H%M%S"
			else
				date -u "+%Y%m%d%H%M%S"
			fi
		)"
		
		type Prefix >/dev/null 2>&1 || \
			. "$( myx.common which lib/prefix )"
		
		type Parallel >/dev/null 2>&1 || \
			. "$( myx.common which lib/parallel )"
		
		type Async >/dev/null 2>&1 || \
			. "$( myx.common which lib/async )"
		
		DistroSystemContext --distro-from-cached
		
		if [ ! -d "$MDSC_SOURCE" ] ; then
			echo "⛔ ERROR: source path does not exist!" >&2
			set +e ; return 1
		fi

		Prefix "ingest-cached" \
		Distro DistroSourceProcess --ingest-distro-output-from-cached

		export MDSC_SOURCE="$MMDAPP/.local/source-cache/sources"
		export MDSC_CACHED="$MMDAPP/.local/output-cache/prepared"
		export MDSC_OUTPUT="$MMDAPP/.local/output-cache"
		export OUTPUT_PATH="$MMDAPP/.local/output-cache/output"

		local BUILDERS
		BUILDERS="$( Distro AllBuilders --executables source-process )"
		echo 'BuildOutputFromCached: Builders list:' >&2
		printf '\t%s\n' $BUILDERS >&2
		
		Distro DistroBuildProblems --clear output BuildOutputFromCached

		set -o pipefail
		for BUILDER in $BUILDERS ; do
			RebuildOutputFromCachedBuilderRaw "$BUILDER" 2>&1 | Prefix -o "c ${BUILDER##*/}" cat
			wait
		done

		echo "BuildOutputFromCached: All Builders passed." >&2

		Distro DistroBuildProblems --print output

		Prefix "populate-processed" \
		Distro DistroSourceProcess --ingest-distro-index-from-processed

		echo "BuildOutputFromCached: done." >&2

	) 1>&2
	wait || :
}

case "$0" in
	*/sh-scripts/BuildOutputFromCached.fn.sh) 
		if [ -z "$MDLT_ORIGIN" ] || ! type DistroSystemContext >/dev/null 2>&1 ; then
			. "${MDLT_ORIGIN:=$MMDAPP/.local}/myx/myx.distro-system/sh-lib/SystemContext.include"
			DistroSystemContext --distro-path-auto
		fi
		
		BuildOutputFromCached "$@"
	;;
esac
