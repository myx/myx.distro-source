#!/usr/bin/env bash
## SourceProjectSettingCheck.test.sh -- offline: DistroSourceProjectSetting gives a builder one image-prepare setting of a project by its name.
## The merged provides are stand-in rows, and the imported file stands in a scratch workspace. Run with MMDAPP and MDLT_ORIGIN set.
set -u

checkRoot="$( cd "$( dirname "$0" )/.." && pwd -P )" || exit 1
mkdir -p "$MMDAPP/.local/temp" || exit 1
checkWork="$( mktemp -d "$MMDAPP/.local/temp/source-project-setting.XXXXXX" )" || exit 1
trap 'rm -rf -- "$checkWork"' EXIT

DistroSystemContext() {
	case "$1" in
		--project-index-provides-merged)
			[ "$2" = near/site ] || return 0
			shift 2 ; printf '%s\n' "$checkRows" | "$@"
		;;
	esac
}
DistroSourceContext() { DistroSystemContext "$@" ; }

MDSC_DETAIL="" . "$checkRoot/sh-lib/lib.distro-source.include" || exit 1
type DistroSourceProjectSetting > /dev/null 2>&1 || { echo "⛔ SOURCE PROJECT SETTING CHECK FAILED: no function DistroSourceProjectSetting" >&2 ; exit 1 ; }

MMDAPP="$checkWork" MDSC_SOURCE="$checkWork/source" MDSC_DETAIL="" checkPass=0 checkFail=0
mkdir -p "$checkWork/source/near/site/site" || exit 1
checkTitle='House of "Lamps", $HOME `id` it’s 5 * 3 \ end'
printf '%s\n' "$checkTitle" > "$checkWork/source/near/site/site/title.txt"

checkRows='seq1 far/base image-prepare:context-variable:SITE_ADDRESS:re-set:https://far.example.org:8443/api
seq1 far/base image-prepare:context-variable:SITE_MODE:re-set:front
seq1 far/base image-prepare:context-variable:SITE_GONE:re-set:front
seq1 far/base image-install:context-variable:SITE_PORT:re-set:443
seq2 near/site image-prepare:context-variable:SITE_ADDRESS:re-set:https://near.example.org:8443/api
seq2 near/site image-prepare:context-variable:SITE_GONE:remove
seq2 near/site image-prepare:context-variable:SITE_TITLE:import:.:site/title.txt
seq2 near/site image-prepare:context-variable:SITE_ORIGINS:insert:https://a.example.org
seq2 near/site image-prepare:context-variable:SITE_ORIGINS:insert:https://b.example.org'

CheckSetting() {
	local checkGiven checkStatus=0
	checkGiven="$( DistroSourceProjectSetting "$2" "$3" 2> "$checkWork/err" )" || checkStatus=$?
	if [ "$checkGiven" = "$4" ] && [ "$checkStatus" = "$5" ] && { [ "$5" = 0 ] || grep -q -F -- "$3" "$checkWork/err" ; } ; then
		checkPass=$(( checkPass + 1 )) ; echo "  PASS  $1"
	else
		checkFail=$(( checkFail + 1 )) ; printf '  FAIL  %s\n        expected: %s (%s)\n        actual:   %s (%s) %s\n' "$1" "$4" "$5" "$checkGiven" "$checkStatus" "$( < "$checkWork/err" )"
	fi
}

CheckSetting "the nearest project wins, and the colons stay" near/site SITE_ADDRESS "https://near.example.org:8443/api" 0
CheckSetting "a setting of a required project is inherited" near/site SITE_MODE front 0
CheckSetting "a value from a file keeps spaces, quotes and dollars, and runs nothing" near/site SITE_TITLE "$checkTitle" 0
CheckSetting "a list has a value on each line" near/site SITE_ORIGINS $'https://a.example.org\nhttps://b.example.org' 0
CheckSetting "a setting that nobody sets is named, with status 1" near/site SITE_ABSENT "" 1
CheckSetting "a setting that was removed counts as unset" near/site SITE_GONE "" 1
CheckSetting "a setting of the install stage is not taken" near/site SITE_PORT "" 1
CheckSetting "a project with no settings" other/site SITE_MODE "" 1
CheckSetting "a name that is no variable name is refused" near/site 'SITE_MODE;id' "" 1
export SITE_ABSENT=outside
CheckSetting "a variable of the caller is no setting" near/site SITE_ABSENT "" 1

[ "$checkFail" = 0 ] || { echo "⛔ SOURCE PROJECT SETTING CHECK FAILED: $checkFail of $(( checkPass + checkFail ))" >&2 ; exit 1 ; }
echo "SOURCE_PROJECT_SETTING: OK ($checkPass passed)"
