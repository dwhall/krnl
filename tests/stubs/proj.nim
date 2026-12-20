## Copyright 2026 Dean Hall See LICENSE for details
##
## Project-specific definition stubs for testing

type EventValue* = uint32

func msgPoolCnfg*(): array[2, tuple[blockSz, blockCnt: int]] {.compileTime.} =
  ## Message pools, smallest blocks first
  [(blockSz: 8, blockCnt: 3), (blockSz: 32, blockCnt: 2)]

func namespaceIgnoreCase*(): bool {.compileTime.} =
  ## Returns true if the project wants to ignore case in namespace hashing
  true
