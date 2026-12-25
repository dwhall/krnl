# KRNL Configuration Dependencies

This document enumerates the project-specific items
REQUIRED by KRNL that must be provided by the project
through the `proj.nim` module.

## Project-specific items needed by KRNL

| Identifier | type | explanation | options |
|---- |---- |---- |---- |
| EventValue | type | The datatype used for the `.value` field of the Event type | type of fixed, preferably small size |
| maxDataSz | `func(): int {.compileTime.}` | The largest data item, in bytes. Publishing and reading copy an item inside a syscall, at device ISR priority, so this bounds the latency the data plane adds | e.g. 32 |
| dataPoolSpare | `func(): tuple[byteCnt, slotCnt: int] {.compileTime.}` | OPTIONAL. Room in the data pool for items of actrs loaded at runtime; 0 bytes and 0 slots if not declared | e.g. `(byteCnt: 0, slotCnt: 0)` |
