## Copyright 2026 Dean Hall See LICENSE for details

## This module MUST NOT compile: copying a MsgHandle is prohibited.
## `compiles` cannot detect a prohibited `=copy` (hooks are injected after
## semantic checking), so `nim test` compiles this file and expects failure.

# module under test:
import msgrouter

proc copyMsgHandle() =
  let a = takeMsg(0)
  let b = a # a is read again below, so this is a copy, not a move
  discard a
  discard b

copyMsgHandle()
