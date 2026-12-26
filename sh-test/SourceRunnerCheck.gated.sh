#!/bin/sh
## A task of SourceRunnerCheck.py: <name> <log>. Runs in the scratch workspace, its files stand one folder up.
## Writes its process to <name>.pid and its begin to the log, waits for <name>.gate, and writes its end.
## It goes with the scratch folder, so a check that failed leaves nothing at work.
echo "$$" > "../$1.pid"
echo "begin $1" >> "../$2"
until [ -f "../$1.gate" ] ; do
	[ -d "$PWD" ] || exit 9
	sleep 0.05
done
echo "end $1" >> "../$2"
