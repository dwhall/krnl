import std/[os, strutils]
import "tools/module_sizes.nims"

proc testPath(f: string): string =
  ## Nim puts the project dir, as spelled, in every generated C file;
  ## pin the drive letter's case so shells that spell it differently
  ## (VS Code: d:, Git Bash: D:) share the cache instead of rebuilding it all
  result = thisDir() / f
  if result.len > 1 and result[1] == ':':
    result[0] = result[0].toUpperAscii

task test, "run unit tests":
  for testFile in listFiles("tests/"):
    # NimScript's splitPath only splits on '/', but listFiles gives '\' on Windows
    let fileName = testFile.replace('\\', '/').splitPath.tail
    if fileName.endsWith(".nim") and fileName.startsWith("test_"):
      echo "TEST: ", testFile
      exec("nim c -r --skipParentCfg " & testPath(testFile))

  # Modules that MUST fail to compile, with the error message expected from each
  const compileFailTests = [
    ("tests/actr_copy_prevent.nim", "'=copy' is not available for type <Actr>"),
    ("tests/awsm_copy_prevent.nim", "'=copy' is not available for type <Awsm>"),
    ("tests/msghandle_copy_prevent.nim", "'=copy' is not available for type <MsgHandle>"),
    ("tests/datapublisher_copy_prevent.nim", "'=copy' is not available for type <DataPublisher>"),
    ("tests/data_declared_late.nim", "declareData came after declareDataPool"),
  ]
  for (testFile, expectedErr) in compileFailTests:
    echo "COMPILE-FAIL TEST: ", testFile
    let (output, exitCode) =
      gorgeEx("nim c --skipParentCfg --hints:off " & testPath(testFile))
    if exitCode == 0 or expectedErr notin output:
      echo output
      quit("FAILED: " & testFile & " expected compile error: " & expectedErr)

task modsize, "save each module's ARMv7-M .text, .data and .bss sizes to docs/size/<nnnn>.txt":
  # Not named `size`: a parent project's task of the same name would run instead
  saveModuleSizes(thisDir())
