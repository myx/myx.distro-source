# The subject's stand-ins, run inside the rig's own shell. RIG_BUILDER, RIG_PROJECT and
# RIG_ROWS are set by the test before this file is sourced. The builder's dispatch tail
# then reads the row's project from Distro, and its merged-provides rows from the stand-in
# DistroSystemContext. Nothing outside the rig is touched.

Distro(){
	printf '%s\n' "$RIG_PROJECT"
}

DistroSourceContext(){
	DistroSystemContext "$@"
}

DistroSystemContext(){
	case "$1" in
		--project-index-provides-merged)
			shift 2
			printf '%s\n' "$RIG_ROWS" | "$@"
		;;
		--distro-path-auto) return 0 ;;
		*) : ;;
	esac
}

. "$RIG_BUILDER"
