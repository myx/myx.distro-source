###
### this script is included from builder
###

echo "Build: make commands index start" >&2

### stage order is load-bearing: the declares query below reads the cached index,
### so this must run after 1100-make-indices.sh
### not under system-index/ or source-cache/: both are wiped by the ingest
INDEX_COMMANDS="$MMDAPP/.local/distro-commands.txt"

mkdir -p "${INDEX_COMMANDS%/*}"

Distro DistroBuildProblems --clear cached 1901-make-commands-no-delete

Distro ListDistroDeclares --all-filter-and-cut custom-commands-path \
| while read -r projectName commandsPath extra ; do
	## A row that holds a space cannot be read apart: the row has one space between its project and its path,
	## so a third field is refused loudly instead of running the script against half a name.
	if [ -n "${extra:-}" ] ; then
		echo "⛔ ERROR: 1901-make-commands-no-delete: a custom-commands-path row holds a space, so its project and path cannot be read apart: $projectName $commandsPath $extra" >&2
		Distro DistroBuildProblems --add cached 1901-make-commands-no-delete "$projectName" "$commandsPath" "custom-commands-path row holds a space" >&2
		continue
	fi
	scriptsDir="$MMDAPP/source/$projectName/${commandsPath#/}"
	[ -d "$scriptsDir" ] || continue
	for commandFile in "$scriptsDir"/*.fn.sh ; do
		[ -x "$commandFile" ] || continue
		commandName="${commandFile##*/}"
		printf '%s %s %s\n' "$projectName" "${commandName%.fn.sh}" "$scriptsDir"
	done
done > "$INDEX_COMMANDS.$$.tmp" || { rm -f "$INDEX_COMMANDS.$$.tmp" ; return 1 ; }

mv -f "$INDEX_COMMANDS.$$.tmp" "$INDEX_COMMANDS"

### the derived line the consoles read on every call instead of walking the index: the distinct sh-scripts folders, colon-joined,
### written beside the index with it (myx.distro-.local/sh-lib/console-.local-path.include, myx.distro-system SystemConsole.include)
awk '!seenScriptsDir[$3]++ && $3 != "" { printf "%s%s", sep, $3 ; sep = ":" ; } END { print "" ; }' "$INDEX_COMMANDS" > "${INDEX_COMMANDS%/*}/distro-command-path.txt.$$.tmp" \
	&& mv -f "${INDEX_COMMANDS%/*}/distro-command-path.txt.$$.tmp" "${INDEX_COMMANDS%/*}/distro-command-path.txt"
