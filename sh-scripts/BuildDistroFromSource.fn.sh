#!/usr/bin/env bash

if [ -z "$MMDAPP" ] ; then
	set -e
	export MMDAPP="$( cd "$( dirname "$0" )/../../../.." && pwd )"
	echo "$0: Working in: $MMDAPP" >&2
	[ -d "$MMDAPP/.local" ] || ( echo "⛔ ERROR: expecting '.local' directory." >&2 && exit 1 )
fi

BuildDistroFromSource(){
	case "$1" in
		--help|--help-syntax)
			. "$MDLT_ORIGIN/myx/myx.distro-source/sh-lib/help/Help.BuildDistroFromSource.include"
			return 0
		;;
	esac

	set -e
	echo "BuildDistroFromSource: started: builders base directory, $MMDAPP/source $MDSC_SOURCE" >&2

	local MDSC_BUILD_CONTINUE= buildOnlyLastStage=

	while true ; do
		case "$1" in
			--continue)
				MDSC_BUILD_CONTINUE=y; shift; continue
			;;
			--only|--build-distro-from-output)
				buildOnlyLastStage=y; shift; continue
			;;
			*)
				break
			;;
		esac
	done

	#### want to run in separate process anyways

	if [ -z "$buildOnlyLastStage" ]; then 
		(
			DistroSystemContext --distro-from-source
			Require BuildCachedFromSource
			BuildCachedFromSource ${MDSC_BUILD_CONTINUE:+--continue} "$@"
			DistroSystemContext --uncache
			set -e
		)
		(
			DistroSystemContext --distro-from-cached
			Require BuildOutputFromCached
			BuildOutputFromCached ${MDSC_BUILD_CONTINUE:+--continue} "$@"
			DistroSystemContext --uncache
			set -e
		)
		(
			DistroSystemContext --distro-from-output
			BuildDistroFromSource ${MDSC_BUILD_CONTINUE:+--continue} --only "$@"
			DistroSystemContext --uncache
			set -e
		)
		return 0
	fi

	#### want to run in separate process anyways
	(


		RebuildDistroFromOutputBuilderRaw(){
			set -e
			
			local BUILDER="$1"
			local builderProject="${BUILDER%/builders/*}"
			builderProject="${builderProject##*/source/}"
			builderProject="${builderProject##*/sources/}"
			echo "BuildDistroFromSource: ${BUILDER##*/} builder started" >&2
			#### want to run in separate process anyways
			set +e
			( set -e -o pipefail ; . "$BUILDER" ) 1>&2
			local builderStatus=$?
			set -e
			[ 0 != "$builderStatus" ] || {
				echo "BuildDistroFromSource: ${BUILDER##*/} builder done." >&2
				return 0
			}
			echo "⛔ ERROR: BuildDistroFromSource: ${BUILDER##*/} failed!" >&2
			Distro DistroBuildProblems --add image BuildDistroFromSource "$builderProject" "builders/${BUILDER##*/builders/}" "builder failed with status $builderStatus"
			if [ -z "$MDSC_BUILD_CONTINUE" ]; then
				Distro DistroBuildProblems --print image
				set +e ; return 1
			fi
			echo "⛔ ERROR: BuildDistroFromSource: --continue used, continuing after error!" >&2
		}

		set -e
		
		export BUILD_STAMP
		BUILD_STAMP="$( 
			if [ -f "$MDSC_CACHED/build-time-stamp.txt" ]; then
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
		
		DistroSystemContext --distro-from-output

		if [ ! -d "$MDSC_SOURCE" ] ; then
			echo "⛔ ERROR: source path does not exist!" >&2
			set +e ; return 1
		fi
		
		Prefix "ingest-output" \
		Distro DistroImagePrepare --ingest-distro-image-from-output

		export MDSC_CACHED="$MMDAPP/.local/output-cache/distro"
		export MDSC_SOURCE="$MMDAPP/.local/source-cache/sources"
		export MDSC_OUTPUT="$MMDAPP/.local/output-cache"
		export OUTPUT_PATH="$MMDAPP/.local/output-cache/distro"
		export DISTRO_PATH="$MMDAPP/.local/output-cache/distro"
		export EXPORT_PATH="$MMDAPP/.local/output-cache/export"
		
		
		local BUILDERS="$( Distro AllBuilders --executables image-prepare )"
		echo 'BuildDistroFromSource: Builders list:' >&2
		printf '\t%s\n' $BUILDERS >&2
		
		Distro DistroBuildProblems --clear image BuildDistroFromSource

		set -o pipefail
		for BUILDER in $BUILDERS ; do
			RebuildDistroFromOutputBuilderRaw "$BUILDER" 2>&1 | Prefix -o "s ${BUILDER##*/}" cat
			wait
		done

		echo "BuildDistroFromSource: All Builders passed." >&2

		Distro DistroBuildProblems --print cached
		Distro DistroBuildProblems --print output
		Distro DistroBuildProblems --print image


		Prefix "populate-distro" \
		Distro DistroImagePrepare --ingest-distro-index-from-processed

		echo "BuildDistroFromSource: done." >&2

	) 1>&2
	wait || :
}

case "$0" in
	*/sh-scripts/BuildDistroFromSource.fn.sh) 
		if [ -z "$MDLT_ORIGIN" ] || ! type DistroSystemContext >/dev/null 2>&1 ; then
			. "${MDLT_ORIGIN:=$MMDAPP/.local}/myx/myx.distro-system/sh-lib/SystemContext.include"
			DistroSystemContext --distro-path-auto
		fi
		
		BuildDistroFromSource "$@"
	;;
esac
