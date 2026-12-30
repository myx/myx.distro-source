📘 syntax: DistroSourceRunner.fn.sh --line-set <line> <parallel|one-at-time|queue|queue-latest> [<limit>]
📘 syntax: DistroSourceRunner.fn.sh --line-list
📘 syntax: DistroSourceRunner.fn.sh --lines-settle
📘 syntax: DistroSourceRunner.fn.sh --task-put <line> [--fact <name>=<value>]... -- <script> [<word>...]
📘 syntax: DistroSourceRunner.fn.sh --task-list
📘 syntax: DistroSourceRunner.fn.sh --task-page <count> [<older-than> [<task>...]]
📘 syntax: DistroSourceRunner.fn.sh --task-read <task>
📘 syntax: DistroSourceRunner.fn.sh --task-output <task> <position>
📘 syntax: DistroSourceRunner.fn.sh --task-stop <task> [<reason>]
📘 syntax: DistroSourceRunner.fn.sh --tasks-remove <hours>
📘 syntax: DistroSourceRunner.fn.sh [--help]

##  Summary:

		Runs scripts as tasks. A task waits in a named line, and the way of the line says
		how its tasks run together. Tasks go on when the caller ends, and those that wait
		start by themselves.

##  Options:

		--line-set <line> <way> [<limit>]
			Makes a line, or changes its way. The new way holds for the tasks that wait
			already, from the next change of the line. The ways:
				parallel      all at once
				one-at-time   one, and the rest are refused
				queue         one after another
				queue-latest  one, and of those that wait only the newest is kept
			The limit is how many tasks the line holds, at work and waiting together. It is
			for parallel and queue. 0 is no limit. A queue has 100 where none is given.

		--line-list
			Prints the lines as JSON: name, way, limit, and the tasks at work and waiting.

		--lines-settle
			Starts what may start in every line, and closes tasks whose processes are gone.
			Needed after a restart of the host. A line settles itself at each new task and at
			each end of one.

		--task-put <line> [--fact <name>=<value>]... -- <script> [<word>...]
			Puts a task into a line and prints its name. The standard input is read to its
			end, and the script gets it as its own. The script runs in the workspace root,
			with a short fixed environment and MDCI_TASK, the name of the task.
			The facts are kept in the record: name, action, project (may be repeated),
			revision, trigger, change, matched, by, group, account.

		--task-list
			Prints the records of all tasks as JSON.

		--task-page <count> [<older-than> [<task>...]]
			Prints as JSON the records of the newest tasks, that many, and of every task
			that waits or runs. With a task as <older-than>, those before it instead, and
			"" is none. The tasks named after it are added where they still exist. The
			answer has "next": the <older-than> of the page that follows, or null.

		--task-read <task>
			Prints one record. The state is waiting, running, done, failed, stopped or
			unknown. A task is unknown when its processes are gone and none wrote how it
			ended.

		--task-output <task> <position>
			Prints the output from that byte as JSON: the text, the next position, and
			whether more may come. Output and errors are one stream.
			A position below 0 counts from the end, and the answer then has "position", where
			its text begins.

		--task-stop <task> [<reason>]
			Stops a task and prints its record. One that waits never starts. Of one at work,
			the script and everything it started are asked to end, and killed after 10 seconds.
			The next task of the line starts when none of them is left. The stop goes on when
			its caller is killed. Where the keeper of the task is killed too, the next call that
			settles the line finishes the stop. A task that has ended is refused.
			Not found is a process that left the session of the task and whose parent is gone.
			A process of another account is waited for, never killed.

		--tasks-remove <hours>
			Removes the tasks that ended longer ago than that, with their output. A task that
			has not ended is never removed. What killed calls left half made goes too, after a
			day at least. Nothing calls this by itself.

		--help
			Prints command help and exits.

		--help-syntax
			Prints command syntax summary and exits.

##  Exit status:

		0 for done, 10 for a refusal with its reason, another for a fault.

##  Notes:

		The host needs python3. The store is .local/source-runner of the workspace, on a
		disk of the host itself, and open to its account alone.

		A service of systemd that puts tasks needs KillMode=process. Otherwise its restart
		ends the tasks too.

##  Examples:

		# A line that builds one after another, and keeps only the newest that waits
		`DistroSourceRunner.fn.sh --line-set build queue-latest`

		# Put a task into it
		`DistroSourceRunner.fn.sh --task-put build --fact name="Build all" -- /path/to/build.sh --all < /dev/null`

		# Read its output from the start
		`DistroSourceRunner.fn.sh --task-output action-20260101T000000Z-0a1b2c3d 0`

		# Remove what ended more than a week ago
		`DistroSourceRunner.fn.sh --tasks-remove 168`
