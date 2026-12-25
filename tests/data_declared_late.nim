## Copyright 2026 Dean Hall See LICENSE for details

## This module MUST NOT compile: an item declared after declareDataPool
## sized the pool would have no room in it.  `nim test` compiles this file
## and expects failure.

# modules under test:
import ../src/krnl_impl/dataplane as dataplaneImpl
import dataplane

declareDataPool()

const late = declareData("app.test.late", uint16, AsyncData())
