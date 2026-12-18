## t_adapter_run_batch_plans_ct_test_request — the adapter's ``runBatch``
## (reprobuild-pm spec/Clispec-Library.md "Round 12", "The ``TestRunner``
## adapter for ``ct test``"; spec/Reprobuild-Standard-Library.md
## §"``TestRunner``").
##
## ``runBatch`` runs nothing: it returns the plan of one action,
## ``ct test run --request=<out>/test-runs/<id>/request.json``, with the
## request and an empty depfile as files the recipe writes, the programs and
## what they launch as inputs, the results document and evidence directory as
## outputs, and the monitor seed withheld. The adapter registers itself as
## ``ct-test``.

import std/[json, unittest]

import ct_test_runner_adapter

let programs = @[
  TestProgram(name: "vm-unit", binary: "build/debug/test-programs/bin/vm_unit",
    kind: tpkTest2, backend: "c", launches: @["build/debug/bin/ct"]),
  TestProgram(name: "test_utf8_split", binary: "build/test-bin/test_utf8_split",
    kind: tpkWhole)]

suite "ct test adapter runBatch":
  test "the plan runs ct test run with the request":
    let plan = ctTestRunner().runBatch(programs, allTests(), "build/debug",
      "pkg.tests", plainRun())
    validate(plan)
    check plan.actionId == "pkg.tests"
    check plan.argv == @["ct", "test", "run",
      "--request=build/debug/test-runs/pkg.tests/request.json"]
    check plan.toolRefs == @["ct"]

  test "request and empty depfile are files the recipe writes":
    let plan = ctTestRunner().runBatch(programs, allTests(), "build/debug",
      "pkg.tests", plainRun())
    check plan.files.len == 2
    check plan.files[0].path == "build/debug/test-runs/pkg.tests/request.json"
    check plan.files[1].path == "build/debug/test-runs/pkg.tests/run.d"
    check plan.files[1].content == ""
    check plan.depfile == "build/debug/test-runs/pkg.tests/run.d"
    check plan.suppressMonitorShimSeed

  test "the request is ct-test-request/1":
    let plan = ctTestRunner().runBatch(programs, selectOne("vm-unit::mul"),
      "build/debug", "pkg.tests.mul", plainRun())
    let req = parseJson(plan.files[0].content)
    check req["schema"].getStr == "ct-test-request/1"
    check req["outRoot"].getStr == "build/debug"
    check req["results"].getStr == "build/debug/test-runs/pkg.tests.mul/results.json"
    check req["evidence"].getStr == "build/debug/test-runs/pkg.tests.mul/evidence"
    check req["programs"].len == 2
    check req["programs"][0]["kind"].getStr == "test/2"
    check req["programs"][1]["kind"].getStr == "whole"
    check req["programs"][1]["backend"].getStr == "c"
    check req["selection"]["names"].getElems.len == 1
    check req["selection"]["names"][0].getStr == "vm-unit::mul"

  test "the action is keyed on the request, the programs and what they launch":
    let plan = ctTestRunner().runBatch(programs, allTests(), "build/debug",
      "pkg.tests", plainRun())
    check plan.inputs == @["build/debug/test-runs/pkg.tests/request.json",
      "build/debug/test-programs/bin/vm_unit", "build/debug/bin/ct",
      "build/test-bin/test_utf8_split"]
    check plan.outputs == @["build/debug/test-runs/pkg.tests/results.json",
      "build/debug/test-runs/pkg.tests/evidence"]

  test "a run with no program is refused":
    expect AssertionDefect:
      discard ctTestRunner().runBatch(@[], allTests(), "build", "x", plainRun())

  test "the adapter is registered as ct-test":
    let r = registeredTestRunner("ct-test")
    check r != nil
    check r.name == "ct-test-runner-adapter"
    check r.runBatch != nil
    check pmFile in r.supportsPartition()

  test "a recorded run names the recorder tools and keys on them":
    let plan = ctTestRunner().runBatch(programs, allTests(), "build/debug",
      "pkg.tests.record-mcr-rr-lang",
      TestRunOptions(recorders: @["mcr", "rr", "lang"], recordGate: "pass"))
    let req = parseJson(plan.files[0].content)
    let recs = req["record"]["recorders"]
    check recs.len == 3
    check recs[0]["program"].getStr == "ct-mcr"
    check recs[1]["program"].getStr == "rr"
    check not recs[2].hasKey("program")
    check req["record"]["keep"].getStr == "failed"
    check req["record"]["gate"].getStr == "pass"
    check plan.toolRefs == @["ct", "ct-mcr", "rr"]

  test "a plain run has no record member and runs only ct":
    let plan = ctTestRunner().runBatch(programs, allTests(), "build/debug",
      "pkg.tests", plainRun())
    check not parseJson(plan.files[0].content).hasKey("record")
    check plan.toolRefs == @["ct"]
