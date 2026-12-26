"""SourceRunnerCheck.py <program> <command> <scratch folder>: the cases of SourceRunnerCheck.test.sh. Exit 1 where one fails."""

import fcntl
import json
import os
import signal
import subprocess
import sys
import time

runnerProgram, runnerCommand, workFolder = sys.argv[1:4]
appFolder, scriptsFolder = workFolder + "/ws", workFolder + "/scripts"
storeFolder = appFolder + "/.local/source-runner"
callEnvironment = dict(os.environ, MMDAPP=appFolder, RIG_SECRET="not for scripts")
checkCases, failedCases = [], []


def check_case(caseFunction):
    checkCases.append(caseFunction)
    return caseFunction


def call_runner(*callWords, inputBytes=b"", isRefused=False):
    callResult = subprocess.run([sys.executable, "-B", runnerProgram, *callWords], input=inputBytes, capture_output=True, env=callEnvironment, timeout=60)
    assert callResult.returncode == (10 if isRefused else 0), (callWords, callResult.returncode, callResult.stderr.decode())
    return (callResult.stderr if isRefused else callResult.stdout).decode().strip()


def write_script(scriptName, scriptText, fileMode=0o755):
    scriptPath = os.path.join(scriptsFolder, scriptName)
    with open(scriptPath, "w", encoding="utf-8") as scriptFile:
        scriptFile.write("#!/bin/sh\n" + scriptText)
    os.chmod(scriptPath, fileMode)
    return scriptPath


def put_task(lineName, scriptPath, *scriptWords, factWords=(), **callOptions):
    return call_runner("--task-put", lineName, *factWords, "--", scriptPath, *scriptWords, **callOptions)


def read_task(taskName):
    return json.loads(call_runner("--task-read", taskName))


def wait_until(testFunction, waitedFor):
    endMoment = time.time() + 20
    while time.time() < endMoment:
        if testFunction():
            return
        time.sleep(0.05)
    raise AssertionError("never came: " + waitedFor)


def wait_state(taskName, *stateNames):
    wait_until(lambda: read_task(taskName)["state"] in stateNames, "%s %s, it is %s" % (taskName, stateNames, read_task(taskName)))
    return read_task(taskName)


def read_line(lineName):
    return next(lineRow for lineRow in json.loads(call_runner("--line-list")) if lineRow["name"] == lineName)


def read_file(fileName):
    with open(os.path.join(workFolder, fileName), encoding="utf-8") as openFile:
        return openFile.read()


def open_gate(gateName):
    open(os.path.join(workFolder, gateName), "w").close()


gatedScript = os.path.splitext(os.path.abspath(__file__))[0] + ".gated.sh"


@check_case
def parallel_runs_all_at_once():
    call_runner("--line-set", "wide", "parallel", "2")
    taskNames = [put_task("wide", gatedScript, gateName, "wide.log") for gateName in ("w1", "w2")]
    for taskName in taskNames:
        wait_state(taskName, "running")
    lineRow = read_line("wide")
    assert (lineRow["way"], lineRow["limit"], sorted(lineRow["running"]), lineRow["waiting"]) == ("parallel", 2, sorted(taskNames), []), lineRow
    assert "full" in put_task("wide", gatedScript, "w3", "wide.log", isRefused=True)
    assert (len(os.listdir(storeFolder + "/tasks")), os.listdir(storeFolder + "/new")) == (2, []), "a refused task left something behind"
    open_gate("w1.gate"), open_gate("w2.gate")
    for taskName in taskNames:
        assert wait_state(taskName, "done")["status"] == 0


@check_case
def one_at_time_refuses_the_rest():
    call_runner("--line-set", "single", "one-at-time")
    firstTask = put_task("single", gatedScript, "s1", "single.log")
    refusalText = put_task("single", gatedScript, "s2", "single.log", isRefused=True)
    assert firstTask in refusalText, refusalText
    open_gate("s1.gate")
    wait_state(firstTask, "done")
    open_gate("s3.gate")
    wait_state(put_task("single", gatedScript, "s3", "single.log"), "done")
    assert "s2" not in read_file("single.log")


@check_case
def queue_keeps_the_order():
    call_runner("--line-set", "queue", "queue", "3")
    taskNames = [put_task("queue", gatedScript, gateName, "queue.log") for gateName in ("q1", "q2", "q3")]
    wait_state(taskNames[0], "running")
    lineRow = read_line("queue")
    assert (lineRow["running"], lineRow["waiting"]) == (taskNames[:1], taskNames[1:]), lineRow
    assert "started" not in read_task(taskNames[1]) and read_task(taskNames[1])["state"] == "waiting"
    assert "full" in put_task("queue", gatedScript, "q4", "queue.log", isRefused=True)
    for gateName in ("q3", "q2", "q1"):
        open_gate(gateName + ".gate")
    for taskName in taskNames:
        wait_state(taskName, "done")
    assert read_file("queue.log").split("\n")[:-1] == ["begin q1", "end q1", "begin q2", "end q2", "begin q3", "end q3"], read_file("queue.log")
    wait_until(lambda: read_line("queue")["running"] == [], "an empty line")


@check_case
def a_long_queue_is_settled_by_its_first_task():
    call_runner("--line-set", "long", "queue")
    taskNames = [put_task("long", gatedScript, gateName, "long.log") for gateName in ("g1", "g2")]
    ## A task nobody can read shows whether the settling looked at it.
    os.chmod(storeFolder + "/tasks/%s/hold" % taskNames[1], 0)
    call_runner("--lines-settle")
    os.chmod(storeFolder + "/tasks/%s/hold" % taskNames[1], 0o600)
    open_gate("g1.gate"), open_gate("g2.gate")
    wait_state(taskNames[1], "done")


@check_case
def queue_latest_keeps_the_newest():
    call_runner("--line-set", "latest", "queue-latest")
    taskNames = [put_task("latest", gatedScript, gateName, "latest.log") for gateName in ("l1", "l2", "l3")]
    replacedRow = read_task(taskNames[1])
    assert replacedRow["state"] == "stopped" and taskNames[2] in replacedRow["reason"] and "status" not in replacedRow, replacedRow
    assert read_line("latest")["waiting"] == [taskNames[2]]
    open_gate("l1.gate"), open_gate("l3.gate")
    wait_state(taskNames[2], "done")
    assert read_file("latest.log").split("\n")[:-1] == ["begin l1", "end l1", "begin l3", "end l3"]


@check_case
def a_failed_task_shows_its_status():
    call_runner("--line-set", "bad", "queue")
    failedRow = wait_state(put_task("bad", write_script("fails", "echo before ; exit 3")), "failed", "done")
    assert (failedRow["state"], failedRow["status"]) == ("failed", 3), failedRow
    assert failedRow["asked"] <= failedRow["started"] <= failedRow["ended"], failedRow
    signalRow = wait_state(put_task("bad", write_script("signalled", "kill -TERM $$")), "failed", "done")
    assert (signalRow["state"], signalRow["status"]) == ("failed", 143), signalRow


@check_case
def a_task_that_cannot_start_frees_its_line():
    call_runner("--line-set", "broken", "queue")
    open_gate("b1.gate")
    taskNames = [put_task("broken", scriptsFolder + "/absent"), put_task("broken", write_script("plain", "exit 0", 0o644)), put_task("broken", gatedScript, "b1", "broken.log")]
    wait_state(taskNames[2], "done")
    for taskName in taskNames[:2]:
        taskRow = read_task(taskName)
        assert taskRow["state"] == "failed" and "could not start" in taskRow["reason"] and "status" not in taskRow, taskRow


@check_case
def a_kill_of_who_put_it_changes_nothing():
    call_runner("--line-set", "left", "queue")
    putProcess = subprocess.Popen(["/bin/sh", "-c", '"$0" -B "$1" --task-put left -- "$2" k1 left.log ; exec sleep 60', sys.executable, runnerProgram, gatedScript], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, env=callEnvironment, start_new_session=True)
    taskName = putProcess.stdout.readline().decode().strip()
    wait_until(lambda: os.path.exists(workFolder + "/k1.pid"), "the script")
    os.killpg(putProcess.pid, signal.SIGKILL)
    putProcess.wait()
    putProcess.stdout.close()
    assert read_task(taskName)["state"] == "running"
    open_gate("k1.gate")
    assert wait_state(taskName, "done")["status"] == 0


def keeper_of(gateName):
    wait_until(lambda: os.path.exists(workFolder + "/%s.pid" % gateName) and read_file(gateName + ".pid").strip(), "the script " + gateName)
    scriptProcess = int(read_file(gateName + ".pid"))
    keeperProcess = int(subprocess.run(["ps", "-o", "ppid=", "-p", str(scriptProcess)], capture_output=True, text=True, check=True).stdout)
    assert keeperProcess > 1, "the script has no keeper"
    return keeperProcess, scriptProcess


@check_case
def a_killed_keeper_leaves_the_script_at_work():
    call_runner("--line-set", "orphan", "queue")
    open_gate("o2.gate")
    taskNames = [put_task("orphan", gatedScript, gateName, "orphan.log") for gateName in ("o1", "o2")]
    os.kill(keeper_of("o1")[0], signal.SIGKILL)
    call_runner("--lines-settle")
    assert [read_task(taskName)["state"] for taskName in taskNames] == ["running", "waiting"]
    open_gate("o1.gate")
    lostRow = wait_state(taskNames[0], "unknown")
    assert "status" not in lostRow and lostRow["reason"], lostRow
    call_runner("--lines-settle")
    wait_state(taskNames[1], "done")
    assert read_task(taskNames[0])["state"] == "unknown" and "ended" in read_task(taskNames[0])


@check_case
def a_daemon_and_a_killed_keeper_free_the_line():
    call_runner("--line-set", "both", "queue")
    open_gate("e2.gate")
    leavingTask = put_task("both", write_script("daemonized", 'sleep 30 > /dev/null 2>&1 & echo "$!" > ../both.pid ; exec "$@"'), gatedScript, "e1", "both.log")
    nextTask = put_task("both", gatedScript, "e2", "both.log")
    os.kill(keeper_of("e1")[0], signal.SIGKILL)
    open_gate("e1.gate")
    try:
        wait_state(leavingTask, "unknown")
        call_runner("--lines-settle")
        wait_state(nextTask, "done")
    finally:
        os.kill(int(read_file("both.pid")), signal.SIGKILL)


@check_case
def a_new_way_holds_for_those_that_wait():
    call_runner("--line-set", "turned", "queue")
    taskNames = [put_task("turned", gatedScript, gateName, "turned.log") for gateName in ("t1", "t2", "t3")]
    call_runner("--line-set", "turned", "queue-latest")
    call_runner("--lines-settle")
    assert [read_task(taskName)["state"] for taskName in taskNames] == ["running", "stopped", "waiting"]
    open_gate("t1.gate"), open_gate("t3.gate")
    wait_state(taskNames[2], "done")


@check_case
def a_queue_has_a_limit_of_its_own():
    call_runner("--line-set", "plain", "queue")
    assert read_line("plain")["limit"] == 100
    call_runner("--line-set", "plain", "queue", "0")
    assert read_line("plain")["limit"] == 0


@check_case
def a_broken_file_stops_nothing():
    call_runner("--line-set", "torn", "queue")
    open_gate("n2.gate"), open_gate("n3.gate")
    firstTask, tornTask, lastTask = [put_task("torn", gatedScript, gateName, "torn.log") for gateName in ("n1", "n2", "n3")]
    with open(storeFolder + "/tasks/%s/task.json" % tornTask, "w") as taskFile:
        taskFile.write("{")
    open_gate("n1.gate")
    wait_state(lastTask, "done")
    tornRow = read_task(tornTask)
    assert (tornRow["id"], tornRow["state"]) == (tornTask, "failed") and tornRow["reason"], tornRow
    with open(storeFolder + "/tasks/%s/end.json" % firstTask, "w") as endFile:
        endFile.write("")
    assert read_task(firstTask)["state"] == "unknown"
    call_runner("--task-list")


@check_case
def a_kill_of_all_frees_the_line():
    call_runner("--line-set", "dead", "queue")
    open_gate("d2.gate"), open_gate("d3.gate")
    taskNames = [put_task("dead", gatedScript, gateName, "dead.log") for gateName in ("d1", "d2", "d3")]
    for processNumber in keeper_of("d1"):
        os.kill(processNumber, signal.SIGKILL)
    wait_state(taskNames[0], "unknown")
    assert read_task(taskNames[1])["state"] == "waiting"
    settleCalls = [subprocess.Popen([sys.executable, "-B", runnerProgram, "--lines-settle"], env=callEnvironment) for callNumber in range(6)]
    assert [settleCall.wait(timeout=60) for settleCall in settleCalls] == [0] * 6
    wait_state(taskNames[2], "done")
    assert read_file("dead.log").split("\n")[:-1] == ["begin d1", "begin d2", "end d2", "begin d3", "end d3"], read_file("dead.log")


@check_case
def many_at_once_run_once_each():
    call_runner("--line-set", "busy", "queue")
    countScript = write_script("count", 'echo "begin $1" >> ../busy.log ; echo "end $1" >> ../busy.log')
    putCalls = [subprocess.Popen([sys.executable, "-B", runnerProgram, "--task-put", "busy", "--", countScript, str(callNumber)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, env=callEnvironment) for callNumber in range(12)]
    for taskName in [putCall.communicate(timeout=60)[0].decode().strip() for putCall in putCalls]:
        wait_state(taskName, "done")
    logLines = read_file("busy.log").split("\n")[:-1]
    assert len(logLines) == 24 and len(set(logLines)) == 24, logLines
    assert all(beginLine.split()[1] == endLine.split()[1] for beginLine, endLine in zip(logLines[::2], logLines[1::2])), "two stood at work at once"


@check_case
def a_line_is_changed_by_one_at_a_time():
    call_runner("--line-set", "locked", "queue")
    with open(storeFolder + "/lines/locked/lock", "w") as lockFile:
        fcntl.flock(lockFile, fcntl.LOCK_EX)
        lateCall = subprocess.Popen([sys.executable, "-B", runnerProgram, "--task-put", "locked", "--", write_script("quiet", "")], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, env=callEnvironment)
        time.sleep(1)
        isEarly = lateCall.poll() is not None or os.listdir(storeFolder + "/lines/locked/entries")
    lateOutput = lateCall.communicate(timeout=60)[0]
    assert not isEarly, "a line was changed under the lock of another"
    wait_state(lateOutput.decode().strip(), "done")


@check_case
def a_daemon_left_behind_does_not_hold_the_line():
    call_runner("--line-set", "daemon", "queue")
    leavingTask = put_task("daemon", write_script("leaves", 'sleep 30 > /dev/null 2>&1 & echo "$!" > ../leaves.pid'))
    open_gate("a1.gate")
    try:
        wait_state(put_task("daemon", gatedScript, "a1", "daemon.log"), "done")
        assert read_task(leavingTask)["state"] == "done"
    finally:
        os.kill(int(read_file("leaves.pid")), signal.SIGKILL)


@check_case
def input_reaches_the_script_as_data_alone():
    call_runner("--line-set", "data", "queue")
    inputBytes = "$(touch %s/touched)\n`id` '\"\\ конец" % workFolder
    taskName = put_task("data", write_script("echoes", 'printf "%s|" "$@" ; cat'), "a b", "$HOME", "", inputBytes=inputBytes.encode())
    wait_state(taskName, "done")
    assert json.loads(call_runner("--task-output", taskName, "0"))["text"] == "a b|$HOME||" + inputBytes
    assert not os.path.exists(workFolder + "/touched")


@check_case
def output_is_read_from_a_position():
    call_runner("--line-set", "output", "queue")
    taskName = put_task("output", write_script("speaks", r'echo one ; echo two >&2 ; printf "\320" ; "$@" ; printf "\230 end"'), gatedScript, "p1", "speaks.log")
    outputPath = storeFolder + "/tasks/%s/output" % taskName
    wait_until(lambda: os.path.exists(outputPath) and os.path.getsize(outputPath) == 9, "the first nine bytes")
    firstPiece = json.loads(call_runner("--task-output", taskName, "4"))
    assert firstPiece == {"text": "two\n", "next": 8, "isMore": True}, firstPiece
    open_gate("p1.gate")
    wait_state(taskName, "done")
    assert json.loads(call_runner("--task-output", taskName, "8")) == {"text": "И end", "next": 14, "isMore": False}
    assert json.loads(call_runner("--task-output", taskName, "14")) == {"text": "", "next": 14, "isMore": False}


@check_case
def the_environment_is_the_same_for_all():
    call_runner("--line-set", "clean", "queue")
    taskName = put_task("clean", write_script("shows", "env"))
    wait_state(taskName, "done")
    outputText = json.loads(call_runner("--task-output", taskName, "0"))["text"]
    assert "RIG_SECRET" not in outputText and "MMDAPP=%s\n" % appFolder in outputText and "MDCI_TASK=%s\n" % taskName in outputText, outputText


@check_case
def the_record_tells_what_was_asked():
    call_runner("--line-set", "facts", "queue")
    taskName = put_task("facts", write_script("quiet", ""), factWords=[factWord for factText in ("name=Build it", "action=/build", "project=farm/one", "project=farm/two", "revision=abc", "trigger=webhook: forge", "change=main", "matched=mdci-change-hook:*:src", "by=the-owner", "group=g1") for factWord in ("--fact", factText)])
    taskRow = wait_state(taskName, "done")
    wantedRow = {"id": taskName, "kind": "action", "line": "facts", "name": "Build it", "action": "/build", "projects": ["farm/one", "farm/two"], "revision": "abc", "trigger": "webhook: forge", "change": "main", "matched": "mdci-change-hook:*:src", "by": "the-owner", "group": "g1", "state": "done", "status": 0}
    assert {rowKey: rowValue for rowKey, rowValue in taskRow.items() if rowKey not in ("asked", "started", "ended")} == wantedRow, taskRow
    assert taskRow in json.loads(call_runner("--task-list"))


@check_case
def slow_input_does_not_hold_the_line():
    call_runner("--line-set", "slow", "parallel")
    slowCall = subprocess.Popen([sys.executable, "-B", runnerProgram, "--task-put", "slow", "--", write_script("quiet", "")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=callEnvironment)
    try:
        time.sleep(0.5)
        wait_state(call_runner("--task-put", "slow", "--", write_script("quiet", "")), "done")
        assert slowCall.poll() is None
    finally:
        slowOutput = slowCall.communicate(b"late", timeout=60)[0]
    wait_state(slowOutput.decode().strip(), "done")


@check_case
def two_readers_do_not_take_each_other_for_a_keeper():
    call_runner("--line-set", "read", "queue")
    taskNames = [put_task("read", gatedScript, gateName, "read.log") for gateName in ("r1", "r2")]
    with open(storeFolder + "/tasks/%s/hold" % taskNames[1]) as holdFile:
        fcntl.flock(holdFile, fcntl.LOCK_SH)
        assert read_task(taskNames[1])["state"] == "waiting"
    open_gate("r1.gate"), open_gate("r2.gate")
    wait_state(taskNames[1], "done")


@check_case
def a_half_made_line_does_not_stop_the_others():
    os.makedirs(storeFolder + "/lines/half/entries")
    assert "half" not in [lineRow["name"] for lineRow in json.loads(call_runner("--line-list"))]
    call_runner("--lines-settle")


@check_case
def wrong_words_are_refused():
    call_runner("--line-set", "strict", "queue")
    quietScript = write_script("quiet", "")
    for refusedWords in (("--line-set", "../up", "queue"), ("--line-set", ".hidden", "queue"), ("--line-set", "strict", "sideways"), ("--line-set", "strict", "queue", "-1"), ("--line-set", "strict", "one-at-time", "2"),
        ("--task-put", "absent", "--", quietScript), ("--task-put", "strict", "--fact", "state=done", "--", quietScript), ("--task-put", "strict", "--"), ("--task-put", "strict", "quiet"),
        ("--task-read", "../../lines"), ("--task-read", "action-absent"), ("--task-output", "action-absent", "0")):
        assert call_runner(*refusedWords, isRefused=True), refusedWords
    assert read_line("strict")["way"] == "queue"


@check_case
def the_store_is_closed_to_others():
    assert os.stat(storeFolder).st_mode & 0o077 == 0


@check_case
def the_command_calls_the_program():
    callResult = subprocess.run(["bash", runnerCommand, "--line-list"], capture_output=True, env=dict(callEnvironment, MDSC_OPTION="", MDSC_INMODE=""), timeout=60)
    assert callResult.returncode == 0 and isinstance(json.loads(callResult.stdout), list), callResult
    assert subprocess.run(["bash", runnerCommand, "--line-set", "x", "sideways"], capture_output=True, env=callEnvironment, timeout=60).returncode == 10
    keepResult = subprocess.run(["bash", runnerCommand, "--keep", "x", "y"], capture_output=True, env=callEnvironment, timeout=60)
    assert keepResult.returncode == 1 and b"runner alone" in keepResult.stderr, keepResult


@check_case
def a_host_without_python_is_told_so():
    os.makedirs(workFolder + "/bin")
    os.symlink("/bin/bash", workFolder + "/bin/bash")
    callResult = subprocess.run(["/bin/bash", runnerCommand, "--line-list"], capture_output=True, env=dict(callEnvironment, PATH=workFolder + "/bin"), timeout=60)
    assert callResult.returncode == 1 and b"needs python3" in callResult.stderr, callResult


@check_case
def every_keeper_goes_in_the_end():
    ## Also what lets the scratch folder go: a keeper at work would make its store again.
    for taskName in os.listdir(storeFolder + "/tasks"):
        with open(storeFolder + "/tasks/%s/hold" % taskName) as holdFile:
            def take_hold():
                try:
                    return fcntl.flock(holdFile, fcntl.LOCK_EX | fcntl.LOCK_NB) is None
                except BlockingIOError:
                    return False
            wait_until(take_hold, "the end of the keeper of " + taskName)


for caseFunction in checkCases:
    try:
        caseFunction()
        print("  PASS  " + caseFunction.__name__.replace("_", " "))
    except Exception as caseError:
        failedCases.append(caseFunction.__name__)
        print("  FAIL  %s: %s: %s" % (caseFunction.__name__.replace("_", " "), type(caseError).__name__, str(caseError)[:600]))
print("%d PASS, %d FAIL" % (len(checkCases) - len(failedCases), len(failedCases)))
sys.exit(1 if failedCases else 0)
