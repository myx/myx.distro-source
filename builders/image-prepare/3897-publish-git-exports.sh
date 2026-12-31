#!/usr/bin/env bash
# ^^^ for syntax checking in the editor only

# Push one folder of the export tree into its git repository, after the export builders have
# filled it. The declaration is `deploy-export-git:` on the publishing project:
#
#	deploy-export-git:<export path>:<repository>:<branch>
#	deploy-export-git:raw.githubusercontent.com/myx/web-static-cdn.myx/master/www-root/mlt261:git@github.com:myx/web-static-cdn.myx.git:master
#
# The folder written in the repository is what follows `/<branch>/` in the export path. It is made
# equal to the exported folder, files removed from the export included. Nothing else in the
# repository is touched, and a run that changes no byte pushes nothing.

# The body is a subshell, so the clone is removed on every way out.
PublishGitExport(){ (
	projectName="${1:-}" exportPath="${2:-}" repoUrl="${3:-}" repoBranch="${4:-}"
	if [ -z "$projectName" ] || [ -z "$exportPath" ] || [ -z "$repoUrl" ] || [ -z "$repoBranch" ] ; then
		echo "⛔ ERROR: PublishGitExport: project, export path, repository and branch are all required" >&2 ; exit 1
	fi

	case "$exportPath" in
		/*|..|../*|*/..|*/../*)
			printf '⛔ ERROR: publish-git-export: %s %s leaves the export root, refused\n' "$projectName" "$exportPath" >&2
			exit 1 ;;
	esac

	repoFolder="${exportPath#*/"$repoBranch"/}"
	repoFolder="${repoFolder%/}"
	if [ "$repoFolder" = "${exportPath%/}" ] || [ -z "$repoFolder" ] ; then
		printf '⛔ ERROR: publish-git-export: %s %s names no folder after /%s/, refused\n' "$projectName" "$exportPath" "$repoBranch" >&2
		exit 1
	fi

	exportDir="$MMDAPP/.local/output-cache/export/${exportPath%/}"
	# An empty or absent export would delete the published folder, so it publishes nothing.
	if [ ! -d "$exportDir" ] || [ -z "$( ls -A "$exportDir" )" ] ; then
		printf '⛔ ERROR: publish-git-export: nothing exported at %s, refused\n' "$exportDir" >&2
		exit 1
	fi

	mkdir -p "$MMDAPP/.local/temp" || exit 1
	cloneDir="$( mktemp -d "$MMDAPP/.local/temp/publish-git-export.XXXXXX" )" || exit 1
	trap 'rm -rf -- "$cloneDir"' EXIT

	git clone -q --depth 1 --branch "$repoBranch" -- "$repoUrl" "$cloneDir" \
	&& mkdir -p "$cloneDir/$repoFolder" \
	&& rsync -a --checksum --delete --exclude=.git "$exportDir"/ "$cloneDir/$repoFolder"/ \
	&& git -C "$cloneDir" add -A -- "$repoFolder" \
	&& repoChanges="$( git -C "$cloneDir" status --porcelain -- "$repoFolder" )" \
	|| { printf '⛔ ERROR: publish-git-export: %s %s not prepared for %s\n' "$projectName" "$exportPath" "$repoUrl" >&2 ; exit 1 ; }

	if [ -z "$repoChanges" ] ; then
		printf 'publish-git-export: %s %s already current, nothing published\n' "$projectName" "$repoFolder" >&2
		exit 0
	fi

	git -C "$cloneDir" commit -q -m "* $repoFolder: published by build" \
	&& git -C "$cloneDir" push -q origin "HEAD:$repoBranch" \
	|| { printf '⛔ ERROR: publish-git-export: %s %s not pushed to %s\n' "$projectName" "$repoFolder" "$repoUrl" >&2 ; exit 1 ; }

	printf 'publish-git-export: %s %s published\n' "$projectName" "$repoFolder" >&2
) }

Require ListDistroProvides
Distro DistroBuildProblems --clear image 3897-publish-git-exports "$( Distro ListDistroProjects --select-changed )"
ListDistroProvides --select-changed --filter-and-cut "deploy-export-git" \
| while read -r projectName exportRow ; do
	# The repository may hold colons of its own, so the path is the first field and the branch the last.
	repoUrl="${exportRow#*:}"
	PublishGitExport "$projectName" "${exportRow%%:*}" "${repoUrl%:*}" "${exportRow##*:}" < /dev/null \
	|| Distro DistroBuildProblems --add image 3897-publish-git-exports "$projectName" "${exportRow%%:*}" "export not published"
done
