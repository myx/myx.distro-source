##
## SourceManagerScreen.Projects.py -- the root `Source Projects` of the source console: the source projects of this
## workspace, as the system's build sequence names them, each with the folder below the workspace's source tree. It
## reads --manager-project-list and draws the rows; the list is the system's own ListDistroProjects reader.
## A part of the manager screen (LocalManagerScreen.py of myx.distro-.local, which executes it in its own namespace).
## It is plain text of the screen and is never run by itself.
##

## What `--manager-project-list` printed: a line a project, `project <id> <folder>`; a line of another name and one
## too short are left out.
def parseSourceProjectRows(readKey, level, text):
    rows = []
    for printed in text.split("\n"):
        fields = printed.split("\t")
        if fields[0] != "project" or len(fields) < 3:
            continue
        row = newRow(fields[1], fields[1], "source-project", False, fields)
        row["sourceProject"] = {"id": fields[1], "path": fields[2]}
        rows.append(row)
    return {level: rows}


ROW_FORMS["source-projects"] = {"parse": parseSourceProjectRows}


## The left pane while the root or its row is selected: the project and the folder below the workspace's source
## tree, and how many projects the list names. None until its read has answered.
def sourceProjectsSummary(state, path, row, form):
    rows = state.rows.get(levelKey(path))
    if rows is None:
        return None
    projects = [held["sourceProject"] for held in rows if held.get("sourceProject")]
    if not projects:
        return [looked("The source index names no project.", BOLD)]
    return tableSummaryLines(state, ("PROJECT", "FOLDER"), [[one["id"], one["path"]] for one in projects], ("key", "text")) + ["", "%d projects." % len(projects)]


## ---- the plugin: `Source Projects` ----

registerPlugin({
    "name": "source-projects",
    "apps": ("source",),
    "root": {"id": "projects", "label": "Source Projects", "group": "places"},
    "summaries": {"projects": {"lines": "sourceProjectsSummary"}},
    "reads": {
        ## The source projects of this workspace, as ListDistroProjects --select-all names them, in its order. Read on entering, and when asked for.
        "list:projects": {"operation": ["--manager-project-list"], "rows": "source-projects", "once": True},
        ## One project's project.inf, as it stands, once the selection rests on its row.
        "view:projects:source-project": {"operation": ["--manager-project-read", "{id}"], "once": True},
    },
    "integrates": {
        "list": {"alphabetical": ("projects",)},
        "markdown": {"on": ("projects:source-project",)},
    },
})
