#!fmt: off
# Builds size_main.nim for an ARMv7-M (Cortex-M4F) target; see the `modsize` task
import std/os

const
  krnlDir = thisDir() / ".." / ".."
  platform = "nrf52" # must match a case in plat.nim

# krnl modules, by the bare names that krnl's own modules import
switch("path", thisDir()) # proj
switch("path", krnlDir / "src")
switch("path", krnlDir / "src" / "plat")
switch("path", krnlDir / "src" / "plat" / platform)
switch("path", krnlDir / "deps" / "arm_cores")
switch("path", krnlDir / ".." / "svd") # the project's nrf52840 package
switch("define", "platform=" & platform)
switch("define", "domain=size")

# The same target and code generation as a project's release build
# Set these before cc, which is when Nim reads them
switch("arm.any.gcc.exe", "arm-none-eabi-gcc")
switch("arm.any.gcc.options.always", "-w -fmax-errors=4 -march=armv7e-m -mtune=cortex-m4 -mthumb -mfloat-abi=hard -mfpu=fpv4-sp-d16 -ffunction-sections -fdata-sections -g")
switch("os", "any")
switch("cpu", "arm")
switch("cc", "gcc")
switch("define", "release")
switch("opt", "size")
switch("mm", "arc")
switch("panics", "on")
switch("threads", "off")
switch("checks", "off")
switch("assertions", "off")
switch("stackTrace", "off")
switch("lineTrace", "off")
switch("lineDir", "on") # with -g, credits inlined code to its own module; does not change the code
switch("exceptions", "goto")
switch("define", "useMalloc")
switch("define", "noSignalHandler")
switch("define", "nimAllocPagesViaMalloc")
switch("define", "nimPage512")
switch("define", "nimMemAlignTiny")

# Object files are enough to measure; linking needs a project's linker script
switch("noLinking", "on")
