## Copyright 2026 Dean Hall See LICENSE for details
##
## Measures krnl's modules for the `modsize` task in config.nims
##

import std/[algorithm, os, strutils]

# A parent project's config may have set --os to its target.  Then os.quoteShell
# is missing, defined(windows) is false and `/` mishandles backslashes.

proc quoted(s: string): string =
  '"' & s & '"'

type
  ModuleSize = tuple[name: string, text, data, bss: int]

proc srcModules(dir, prefix: string): seq[ModuleSize] =
  ## Every Nim and C module under dir, named by its path, e.g. krnl_impl/actr
  for f in listFiles(dir):
    let name = f.replace('\\', '/').rsplit('/', 1)[^1]
    if name == "config.nims":
      continue
    if name.endsWith(".nim"):
      result.add((prefix & name[0 ..< ^4], 0, 0, 0))
    elif name.endsWith(".c"):
      result.add((prefix & name, 0, 0, 0))
  for d in listDirs(dir):
    let name = d.replace('\\', '/').rsplit('/', 1)[^1]
    result.add(srcModules(d, prefix & name & "/"))

proc moduleOfObj(mods: seq[ModuleSize], objPath: string): int =
  ## The module an object file was compiled from, or -1 if it isn't krnl's,
  ## e.g. @pkrnl_impl@sactr.nim.c.o -> krnl_impl/actr
  var name = objPath.replace('\\', '/').rsplit('/', 1)[^1]
  name.removeSuffix(".o")
  name.removeSuffix(".nim.c")
  if name.startsWith("@p") or name.startsWith("@m"):
    name = name[2 .. ^1]
  name = "/" & name.replace("@s", "/")
  result = -1
  for i, m in mods:
    if ("/" & m.name).endsWith(name):
      doAssert result == -1, "ambiguous object file: " & objPath
      result = i

proc moduleOfLine(mods: seq[ModuleSize], line, srcRoot: string): int =
  ## The module named by an objdump "<path>:<line number>" line, or -1
  let path = line.replace('\\', '/')
  # The drive letter's case can differ
  if not path.toLowerAscii.startsWith(srcRoot.toLowerAscii):
    return -1
  var name = path[srcRoot.len .. ^1].rsplit(':', 1)[0]
  name.removeSuffix(".nim")
  for i, m in mods:
    if m.name == name:
      return i
  -1

proc addSizes(mods: var seq[ModuleSize], objdump, srcRoot: string) =
  ## Adds up the output of `objdump -h -w -d -z -l`.  Data counts for the object
  ## file that holds it.  Code counts for the module whose source it came from,
  ## which finds inline procs; code from outside krnl (std, armv7m) counts for
  ## the krnl module whose object file holds it.
  var
    objMod = -1 # module of the current object file
    codeSecs: seq[tuple[name: string, size: int]] # its code sections
    secSize = 0
    curMod = -1 # module of the current source line
    prevMod = -1 # module of the previous instruction
    prevAddr = 0
  template endSection() =
    if prevMod >= 0:
      mods[prevMod].text += secSize - prevAddr
    prevMod = -1
  for line in objdump.splitLines():
    if line.len == 0:
      continue
    let fmtIdx = line.find(":     file format ")
    if fmtIdx > 0:
      endSection()
      objMod = moduleOfObj(mods, line[0 ..< fmtIdx])
      codeSecs.setLen(0)
    elif objMod < 0:
      continue
    elif line.startsWith("Disassembly of section "):
      endSection()
      let name = line["Disassembly of section ".len .. ^2]
      secSize = 0
      for sec in codeSecs:
        if sec.name == name:
          secSize = sec.size
      curMod = objMod
    elif line[0] == ' ' and " ALLOC" in line: # a section header
      let
        f = line.splitWhitespace()
        size = parseHexInt(f[2])
      if "LOAD" notin line:
        mods[objMod].bss += size
      elif "READONLY" notin line:
        mods[objMod].data += size
      elif "CODE" in line:
        codeSecs.add((f[1], size))
      else:
        mods[objMod].text += size
    elif line[0] == ' ' and ":\t" in line: # an instruction
      let address = parseHexInt(line.split(':', 1)[0].strip())
      if prevMod >= 0:
        mods[prevMod].text += address - prevAddr
      prevMod = curMod
      prevAddr = address
    elif line[0] != ' ' and not line.endsWith(":"): # a source line
      let m = moduleOfLine(mods, line, srcRoot)
      curMod = if m >= 0: m else: objMod
  endSection()

proc localDate(): string =
  ## yyyy-mm-dd.  Not CompileDate, which is in UTC.
  let (output, exitCode) =
    when buildOS == "windows":
      gorgeEx("powershell -NoProfile -Command \"Get-Date -Format yyyy-MM-dd\"")
    else:
      gorgeEx("date +%Y-%m-%d")
  result = output.strip()
  if exitCode != 0 or result.len != 10:
    quit("Could not get today's date: " & output)

proc nextReportName(dir: string): string =
  ## One more than the highest-numbered report in dir, e.g. 0001.txt after 0000.txt
  var highest = -1
  for f in listFiles(dir):
    let name = f.replace('\\', '/').rsplit('/', 1)[^1]
    if name.len == 8 and name.endsWith(".txt") and name[0 .. 3].allCharsInSet(Digits):
      highest = max(highest, parseInt(name[0 .. 3]))
  if highest == 9999:
    quit("No report numbers are left in " & dir)
  align($(highest + 1), 4, '0') & ".txt"

proc saveModuleSizes*(krnlDir: string) =
  ## Compiles tests/size/size_main.nim for ARMv7-M, then prints each module's
  ## sizes and saves them to docs/size/<nnnn>.txt, numbered
  ## one higher than the last report
  let krnlDir = krnlDir.replace('\\', '/')
  const objdumpExe = "arm-none-eabi-objdump"
  if findExe("arm-none-eabi-gcc") == "" or findExe(objdumpExe) == "":
    quit("arm-none-eabi-gcc and " & objdumpExe & " must be in PATH")
  if not dirExists(krnlDir / ".." / "svd" / "nrf52840"):
    quit("The nrf52840 package is needed in ../svd, beside krnl")

  # Start clean so that no object file of a removed module is counted
  let cacheDir = nimcacheDir().replace('\\', '/') / "krnl_size"
  rmDir(cacheDir)
  exec("nim c --skipParentCfg --hints:off --warnings:off --nimcache:" &
    cacheDir.quoted & " " & quoted(krnlDir / "tests" / "size" / "size_main.nim"))

  # A response file, because the paths are too long for a Windows command line
  var objs = ""
  for f in listFiles(cacheDir):
    if f.endsWith(".o"):
      objs.add("\"" & f.replace('\\', '/') & "\"\n")
  let rspPath = cacheDir / "objs.rsp"
  writeFile(rspPath, objs)
  let (dump, exitCode) =
    gorgeEx(objdumpExe & " -h -w -d -z -l " & quoted("@" & rspPath))
  if exitCode != 0:
    quit(dump)

  let srcRoot = krnlDir & "/src/"
  var mods = srcModules(krnlDir / "src", "")
  mods.addSizes(dump, srcRoot)
  mods.sort(proc(a, b: ModuleSize): int = cmp(a.name, b.name))

  var
    width = 0
    total: ModuleSize = ("Total", 0, 0, 0)
  for m in mods:
    width = max(width, m.name.len)
    total.text += m.text
    total.data += m.data
    total.bss += m.bss
  proc row(name, text, data, bss: string): string =
    name.alignLeft(width) & "  " & text.align(6) & "  " & data.align(6) & "  " &
      bss.align(6) & "\n"
  proc row(m: ModuleSize): string =
    row(m.name, $m.text, $m.data, $m.bss)

  let
    date = localDate()
    rule = row("-".repeat(width), "------", "------", "------")
    gccVersion = gorgeEx("arm-none-eabi-gcc -dumpfullversion").output.strip()
  var report = "KRNL module sizes in bytes, " & date & "\n" &
    "ARMv7-M (Cortex-M4F), release build, Nim " & NimVersion & ", GCC " & gccVersion & "\n" &
    ".text includes read-only data.  Inlined code counts for the module that wrote it.\n" &
    "0 0 0: the module generates no code of its own, or tests/size/size_main.nim doesn't use it.\n\n"
  report.add(row("Module", ".text", ".data", ".bss") & rule)
  for m in mods:
    report.add(row(m))
  report.add(rule & row(total))

  let outDir = krnlDir / "docs" / "size"
  mkDir(outDir)
  let reportName = nextReportName(outDir)
  writeFile(outDir / reportName, report)
  echo report
  echo "Saved to docs/size/" & reportName
