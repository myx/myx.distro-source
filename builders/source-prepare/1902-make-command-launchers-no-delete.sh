###
### this script is included from builder
###

echo "Build: make command launchers start" >&2

### A bare command name runs its command (S12.26): a name resolves only through a file of that name on PATH, and the family
### installs each command as `<name>.fn.sh`. So this writes one launcher a command into the folder the command path appends
### last. The folder is staged whole and swapped in, so a command the list no longer names keeps no launcher, and no shell
### reads a half-written folder on the way.
[ -n "${MMDAPP:-}" ] || { echo "⛔ ERROR: MMDAPP is not set, so there is no workspace to write launchers into" >&2 ; return 1 ; }
# The family's own guard: a workspace that installs no agents console, or holds no agents package, gets no launchers.
[ -x "$MMDAPP/DistroAgentsConsole.sh" ] || return 0
[ -f "${MDLT_ORIGIN:-$MMDAPP/.local}/myx/myx.distro-agents/sh-scripts/DistroAgentsTools.fn.sh" ] || return 0

# The list comes from the family's own command list, where the names and their folders have one home. Its status is tested
# here, so a list that cannot be had ends the build with the launchers already in place untouched.
launcherFolder="$MMDAPP/.local/distro-command-launchers"
LAUNCHER_ROWS="$( "${MDLT_ORIGIN:-$MMDAPP/.local}/myx/myx.distro-agents/sh-scripts/DistroAgentsTools.fn.sh" --commands-list )" || return 1

rm -rf "$launcherFolder.stage" || return 1
mkdir -p "$launcherFolder.stage" || return 1

while IFS=$'\t' read -r launcherName launcherTarget ; do
	# A command named as its own file needs no launcher: that file is on the family path already, and the folder stands last.
	case "$launcherTarget" in *.fn.sh) ;; *) continue ;; esac
	# The path lands inside double quotes in the launcher, so a character that substitutes there is refused here.
	case "$launcherTarget" in
		*'"'*|*'$'*|*'`'*|*'\'*) echo "⛔ ERROR: $launcherName: its path holds a quote, a dollar, a backtick or a backslash: $launcherTarget" >&2 ; return 1 ;;
	esac
	printf '#!/bin/sh\nexec "%s" "$@"\n' "$launcherTarget" > "$launcherFolder.stage/$launcherName" || return 1
	chmod 755 "$launcherFolder.stage/$launcherName" || return 1
done <<LAUNCHER_ROWS
$LAUNCHER_ROWS
LAUNCHER_ROWS

rm -rf "$launcherFolder" || return 1
mv "$launcherFolder.stage" "$launcherFolder" || return 1

echo "Build: make command launchers done" >&2
