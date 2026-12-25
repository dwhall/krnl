## Copyright 2026 Dean Hall See LICENSE for details

## This module MUST NOT compile: copying a DataPublisher is prohibited, so an
## item has one publisher.  `compiles` cannot detect a prohibited `=copy`
## (hooks are injected after semantic checking), so `nim test` compiles this
## file and expects failure.

# module under test:
import dataplane

proc copyDataPublisher() =
  let a = default(DataPublisher[uint16])
  let b = a # a is read again below, so this is a copy, not a move
  discard a
  discard b

copyDataPublisher()
