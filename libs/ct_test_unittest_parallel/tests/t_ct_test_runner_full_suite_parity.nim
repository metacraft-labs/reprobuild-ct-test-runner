## t_ct_test_runner_full_suite_parity — the standalone runner reports
## the same totals as reprobuild's built-in runner.
##
## Builds a small protocol-aware fixture binary (5 test cases:
## 4 PASS + 1 SKIP), then runs it through BOTH:
##
## * reprobuild's built-in test runner at
##   ``../reprobuild/build/bin/repro_test_runner``, and
## * the standalone ``ct-test-runner`` (a port of that runner) at
##   ``../ct-test/build/bin/ct-test-runner``,
##
## and asserts the pass/fail/skip totals match exactly. This is the
## equivalence check that lets ``ct-test-runner`` replace the built-in
## runner: if the two disagree on any total, the replacement would
## change test results.
##
## Soft-skips if either runner binary is missing — the parity test is
## meaningful only when both have been built.

import std/[json, os, osproc, strutils, tempfiles, unittest]

const FixtureSrc = currentSourcePath().parentDir() /
  "fixtures" / "fixture_runner_parity_suite.nim"

proc shimSrcDir(): string =
  currentSourcePath().parentDir().parentDir() / "src"

proc workspaceRoot(): string =
  ## Walk up from ct-test/libs/ct_test_unittest_parallel/tests/ until
  ## we find a directory containing both ``ct-test`` and ``reprobuild``
  ## children — that's the metacraft workspace root.
  var dir = currentSourcePath().parentDir
  while dir.len > 0:
    if dirExists(dir / "ct-test") and dirExists(dir / "reprobuild"):
      return dir
    let parent = dir.parentDir
    if parent == dir:
      break
    dir = parent
  ""

proc compileFixture(workRoot, outBin: string): bool =
  let cmd = "nim c --threads:on --hints:off --warnings:off " &
    "--path:" & quoteShell(shimSrcDir()) & " " &
    "--nimcache:" & quoteShell(workRoot / "nimcache") & " " &
    "--out:" & quoteShell(outBin) & " " &
    quoteShell(FixtureSrc)
  execCmd(cmd) == 0

proc copyBinaryAs(src, dst: string) =
  copyFile(src, dst)
  when not defined(windows):
    var info = getFileInfo(dst)
    info.permissions.incl(fpUserExec)
    info.permissions.incl(fpGroupExec)
    info.permissions.incl(fpOthersExec)
    setFilePermissions(dst, info.permissions)

proc runWithRunner(runner, binDir, summary, resultsDir: string):
    tuple[exitCode: int; total, executed, passed, failed,
          skipped: int; output: string] =
  let cmd = quoteShell(runner) & " --no-build --threads=2 --quiet" &
    " --bin-dir=" & quoteShell(binDir) &
    " --summary-json=" & quoteShell(summary) &
    " --results-dir=" & quoteShell(resultsDir)
  let (output, exitCode) = execCmdEx(cmd)
  result.exitCode = exitCode
  result.output = output
  if not fileExists(summary):
    return
  try:
    let doc = parseJson(readFile(summary))
    let s = doc{"summary"}
    result.total = s{"total"}.getInt(-1)
    result.executed = s{"executed"}.getInt(s{"total"}.getInt(-1))
    result.passed = s{"passed"}.getInt(-1)
    result.failed = s{"failed"}.getInt(-1)
    result.skipped = s{"skipped"}.getInt(-1)
  except CatchableError:
    discard

proc runParityCase(): bool =
  ## Returns false if prerequisites are missing — caller should skip.
  let ws = workspaceRoot()
  if ws.len == 0:
    checkpoint("skipped — could not locate workspace root")
    return false
  let reproRunner = ws / "reprobuild" / "build" / "bin" /
    addFileExt("repro_test_runner", ExeExt)
  let ctRunner = ws / "ct-test" / "build" / "bin" /
    addFileExt("ct-test-runner", ExeExt)
  if not fileExists(reproRunner):
    checkpoint("skipped — repro_test_runner not built at " & reproRunner)
    return false
  if not fileExists(ctRunner):
    checkpoint("skipped — ct-test-runner not built at " & ctRunner)
    return false

  let tempRoot = createTempDir("ct-test-runner-parity-", "")
  defer: removeDir(tempRoot)

  # Build the fixture once, then mirror it into separate bin
  # directories so each runner has its own scan target (and the
  # built-in runner's exclude-list-against-itself doesn't interfere).
  let fixtureBin = tempRoot / addFileExt("t_runner_parity_fixture", ExeExt)
  let okBuild = compileFixture(tempRoot, fixtureBin)
  check okBuild
  if not okBuild:
    return true   # ran (fixture build attempted); check already failed

  let binDirRepro = tempRoot / "bin-repro"
  let binDirCt = tempRoot / "bin-ct"
  createDir(binDirRepro)
  createDir(binDirCt)
  copyBinaryAs(fixtureBin,
    binDirRepro / addFileExt("t_runner_parity_fixture", ExeExt))
  copyBinaryAs(fixtureBin,
    binDirCt / addFileExt("t_runner_parity_fixture", ExeExt))

  let reproTotals = runWithRunner(reproRunner, binDirRepro,
                         tempRoot / "summary-repro.json",
                         tempRoot / "results-repro")
  let ctTotals = runWithRunner(ctRunner, binDirCt,
                         tempRoot / "summary-ct.json",
                         tempRoot / "results-ct")

  checkpoint("repro_test_runner totals: passed=" & $reproTotals.passed &
    " failed=" & $reproTotals.failed & " skipped=" & $reproTotals.skipped &
    " exit=" & $reproTotals.exitCode)
  checkpoint("ct-test-runner totals: passed=" & $ctTotals.passed &
    " failed=" & $ctTotals.failed & " skipped=" & $ctTotals.skipped &
    " exit=" & $ctTotals.exitCode)
  if reproTotals.exitCode != 0:
    checkpoint("repro_test_runner output: " & reproTotals.output)
  if ctTotals.exitCode != 0:
    checkpoint("ct-test-runner output: " & ctTotals.output)

  # Both runners must agree on the per-status totals.
  check reproTotals.passed == ctTotals.passed
  check reproTotals.failed == ctTotals.failed
  check reproTotals.skipped == ctTotals.skipped

  # Fixture is 4 PASS + 1 SKIP, no failures.
  check reproTotals.passed == 4
  check reproTotals.failed == 0
  check reproTotals.skipped == 1

  # And both must return exit 0 (no failures).
  check reproTotals.exitCode == 0
  check ctTotals.exitCode == 0
  return true

suite "t_ct_test_runner_full_suite_parity":
  test "repro_test_runner and ct-test-runner agree on pass/fail/skip totals":
    let ran = runParityCase()
    if not ran:
      skip()
