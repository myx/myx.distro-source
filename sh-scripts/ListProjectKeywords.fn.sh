#!/usr/bin/env bash

if [ -z "$MMDAPP" ] ; then
	set -e
	export MMDAPP="$( cd "$( dirname "$0" )/../../../.." && pwd )"
	echo "$0: Working in: $MMDAPP" >&2
	[ -d "$MMDAPP/.local" ] || ( echo "⛔ ERROR: expecting '.local' directory." >&2 && exit 1 )
fi

ListProjectKeywords(){

	local MDSC_CMD='ListProjectKeywords'
	[ -z "$MDSC_DETAIL" ] || echo "> $MDSC_CMD $(printf '%q ' "$@")" >&2

	set -e

	local projectName=
	. "$MDLT_ORIGIN/myx/myx.distro-system/sh-lib/SystemContext.UseStandardOptionsRequireProject.include" || return $?

	local filterProjects="" MDSC_LP=

	while true ; do
		case "$1" in
			--print-no-project|--print-keywords-only)
				shift
				ListProjectKeywords "$projectName" --print-project "$@" | awk '!x[$2]++ { print $2; }'
				return 0
			;;
			--print-project)
				shift
				MDSC_LP="$projectName "
				continue
			;;
			--filter-and-cut)
				if [ -z "$2" ] ; then
					echo "$MDSC_CMD: ⛔ ERROR: project keywords filter is expected!" >&2
					set +e ; return 1
				fi
				local filter="$2" output ; shift 2

				if [ -z "$1" ] ; then
					DistroSystemContext --project-index-keywords "$projectName" \
					awk -v filter="${filter%:}" '
						BEGIN { pref = filter ":"; plen = length(pref) ; }
						substr($2, 1, plen) == pref && !seen[$0]++ { print $1 " " substr($2, plen + 1); }
					'
					return 0
				fi

				ListProjectKeywords "$projectName" --print-no-project "$@" \
				| while read -r output ; do
				 	if [ "$output" != "${output#${filter}:}" ] ; then
						echo "$projectName ${output#${filter}:}"
					fi
				done | awk '!x[$0]++'
				return 0
			;;
			--merge-sequence)
				shift

				if [ -z "$1" ] ; then
					DistroSystemContext --project-index-keywords-merged "$projectName" \
					awk '
						{
							out = $2 " " $3
							if (!seen[out]++) { print out; }
						}
					'
					return 0
				fi

				local sequenceProjectName
				Distro ListProjectSequence "$projectName" \
				| while read -r sequenceProjectName ; do
					ListProjectKeywords "$sequenceProjectName" "$@"
				done | awk '!x[$0]++'	
				return 0
			;;
			'')
				break;
			;;
			*)
				echo "$MDSC_CMD: ⛔ ERROR: invalid option: $1" >&2
				set +e ; return 1
			;;
		esac
	done

	if [ ! -f "$MDSC_SOURCE/$projectName/project.inf" ]; then
		echo "$MDSC_CMD: ⛔ ERROR: $projectName: project.inf file is required (at: $MDSC_SOURCE/$projectName/project.inf)" >&2
		set +e ; return 1
	fi

	if [ -n "$MDSC_LP" ] ; then
		DistroSystemContext --project-index-keywords "$projectName" cat
		return 0
	fi

	DistroSystemContext --project-index-keywords "$projectName" awk '!x[$2]++ { print $2; }'
	return 0
}

case "$0" in
	*/sh-scripts/ListProjectKeywords.fn.sh)
		if [ -z "$1" ] || [ "$1" = "--help" ] ; then
			. "$MDLT_ORIGIN/myx/myx.distro-source/sh-lib/help/Help.ListProjectKeywords.include"
			exit 1
		fi
		
		if [ -z "$MDLT_ORIGIN" ] || ! type DistroSystemContext >/dev/null 2>&1 ; then
			. "${MDLT_ORIGIN:=$MMDAPP/.local}/myx/myx.distro-system/sh-lib/SystemContext.include"
			DistroSystemContext --distro-path-auto
		fi

		ListProjectKeywords "$@"
	;;
esac
