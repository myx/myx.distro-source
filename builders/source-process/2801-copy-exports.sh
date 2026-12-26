SyncExportsFromCached(){
	local projectName="$1"
	if [ -z "$projectName" ] ; then
		echo "⛔ ERROR: SyncExportsFromCached: 'projectName' argument is required!" >&2 ; return 1
	fi
	
	local SRC="$2"
	if [ -z "$SRC" ] ; then
		echo "⛔ ERROR: SyncExportsFromCached: 'SRC' argument is required!" >&2 ; return 1
	fi
	
	local DST="$3"
	if [ -z "$DST" ] ; then
		echo "⛔ ERROR: SyncExportsFromCached: 'DST' argument is required!" >&2 ; return 1
	fi
	
	local SOURCE_DIR="$MDSC_SOURCE/$projectName"
	local CACHED_DIR="$MDSC_CACHED/$projectName"

	local EXPORT_DST="$MDSC_OUTPUT/distro/$projectName/$SRC"

	if [ -f "$EXPORT_DST" ] ; then
		if [ -z "$BUILD_STAMP" ] || [ ! "$BUILD_STAMP" -gt "`date -u -r "$EXPORT_DST" "+%Y%m%d%H%M%S"`" ] ; then
			echo "SyncExportsFromCached: "$SRC" skipped, present and fresh"
			return 0
		fi
		if [ -e "$SOURCE_DIR/$SRC" ] && [ "$SOURCE_DIR/$SRC" -ot "$EXPORT_DST" ] ; then
			echo "SyncExportsFromCached: "$SRC" skipped, present and up to date"
			return 0
		fi
	fi

	if test -e "$SOURCE_DIR/$SRC" ; then
		printf 'sync-export: %s %s (source) \n \t \t <= %s\n' "$projectName" "$SRC" "$DST" >&2
		mkdir -p "${EXPORT_DST%/*}"
		rsync -ai --delete "$SOURCE_DIR/$SRC" "$EXPORT_DST" 2>&1 \
		| (grep -v --line-buffered -E '>f\.\.t\.+ ' >&2 || :) \
		|| Distro DistroBuildProblems --add output 2801-copy-exports "$projectName" "$SRC" "export not copied"
		return 0
	fi

	if test -e "$CACHED_DIR/$SRC" ; then
		printf 'sync-export: %s %s (cached) \n \t \t <= %s\n' "$projectName" "$SRC" "$DST" >&2
		mkdir -p "${EXPORT_DST%/*}"
		rsync -ai --delete "$CACHED_DIR/$SRC" "$EXPORT_DST" 2>&1 \
		| (grep -v --line-buffered -E '>f\.\.t\.+ ' >&2 || :) \
		|| Distro DistroBuildProblems --add output 2801-copy-exports "$projectName" "$SRC" "export not copied"
		return 0
	fi

	echo "⛔ ERROR: export file not found: $SRC" 
	Distro DistroBuildProblems --add output 2801-copy-exports "$projectName" "$SRC" "export file not found"
}

type Prefix >/dev/null 2>&1 || . "$( myx.common which lib/prefix )"
type Parallel >/dev/null 2>&1 || . "$( myx.common which lib/parallel )"

Distro DistroBuildProblems --clear output 2801-copy-exports "$( Distro ListDistroProjects --select-changed )"

Distro ListDistroProvides --select-changed --filter-and-cut "deploy-export" \
| sed "s|:| |g" \
| Parallel Prefix -2 SyncExportsFromCached # "$projectName" "$sourceName" "$targetName"
