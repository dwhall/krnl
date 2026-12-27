## Copyright 2026 Dean Hall See LICENSE for details
##
## Project-specific definitions for the size build.
## The queue and pool sizes here set krnl's .bss sizes.

type EventValue* = uint32

func actrEventQueCap*(): int {.compileTime.} =
  8

proc default_Handler() {.exportc, noconv.} =
  while true:
    discard

func msgPoolCnfg*(): array[2, tuple[blockSz, blockCnt: int]] {.compileTime.} =
  [(blockSz: 16, blockCnt: 8), (blockSz: 64, blockCnt: 4)]

func namespaceIgnoreCase*(): bool {.compileTime.} =
  true

func maxDataSz*(): int {.compileTime.} =
  32
