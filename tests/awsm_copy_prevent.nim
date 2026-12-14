## Copyright 2026 Dean Hall See LICENSE for details

## This module MUST NOT compile: copying an Awsm is prohibited,
## because an Awsm is an Actr (see actr_copy_prevent.nim).

import awsm

proc copyAwsm() =
  var a: Awsm
  let b = a # a is read again below, so this is a copy, not a move
  discard a.currentHandler
  discard b.currentHandler

copyAwsm()
