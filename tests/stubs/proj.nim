## Copyright 2026 Dean Hall See LICENSE for details
##
## Project-specific definition stubs for testing

type EventValue* = uint32

func actrEventQueCap*(): int {.compileTime.} =
  ## The most events that can be queued for any actr
  8

func msgPoolCnfg*(): array[2, tuple[blockSz, blockCnt: int]] {.compileTime.} =
  ## Message pools, smallest blocks first
  [(blockSz: 8, blockCnt: 3), (blockSz: 32, blockCnt: 2)]

func namespaceIgnoreCase*(): bool {.compileTime.} =
  ## Returns true if the project wants to ignore case in namespace hashing
  true

func maxDataSz*(): int {.compileTime.} =
  ## The largest data item, in bytes
  16

func dataPoolSpare*(): tuple[byteCnt, slotCnt: int] {.compileTime.} =
  ## Room in the data pool for actrs loaded at runtime
  (byteCnt: 8, slotCnt: 1)
