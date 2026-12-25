## Copyright 2026 Dean Hall See LICENSE for details

import unittest2
import namespace, proj

# module under test:
include ../src/krnl_intf/dataplane # to reach private fields and toDataRead

# Off target a syscall does nothing, so these tests check what the
# interface builds itself, and the rest at compile time.

type Packed = object
  a, b: uint16

const
  battMv = declareData("app.power.battMv", uint16, SyncData(periodMs: 1000))
  usbPresent = declareData("app.power.usbPresent", bool, AsyncData())
  pair = declareData("app.test.pair", Packed, AsyncData())

test "declareData SHOULD name the item by hashing its dotted name":
  check battMv.nameHash == NS32"app.power.battMv".uint32
  check battMv.name == EventValue(NS32"app.power.battMv".uint32)
  check battMv.name != usbPresent.name

test "declareData SHOULD record the item's period, 0 for async":
  check battMv.periodMs == 1000
  check usbPresent.periodMs == 0
  check pair.periodMs == 0

test "an item's name SHOULD serve as a case label for SigSysDataUpdated's value":
  proc which(val: EventValue): string =
    case val
    of battMv.name: "batt"
    of usbPresent.name: "usb"
    else: "other"

  check which(battMv.name) == "batt"
  check which(usbPresent.name) == "usb"
  check which(0) == "other"

test "declareData SHOULD reject a type that isn't plain data":
  check not compiles(declareData("app.test.s", string, AsyncData()))
  check not compiles(declareData("app.test.q", seq[int], AsyncData()))
  check not compiles(declareData("app.test.r", ref int, AsyncData()))

test "declareData SHOULD reject a type with padding bytes":
  type Padded = object
    a: uint8
    b: uint32

  check not compiles(declareData("app.test.padded", Padded, AsyncData()))

test "declareData SHOULD reject an item bigger than proj.maxDataSz()":
  check not compiles(
    declareData("app.test.big", array[maxDataSz() + 1, byte], AsyncData())
  )
  check compiles(declareData("app.test.max", array[maxDataSz(), byte], AsyncData()))

test "declareData SHOULD require three dotted names":
  check not compiles(declareData("app.test", uint8, AsyncData()))

test "an empty DataPublisher SHOULD name no item":
  let pub = default(DataPublisher[uint16])
  check pub.slot == 0

test "readData's states SHOULD each carry the value, except DataNone":
  proc describe(r: DataRead[uint16]): string =
    case r
    of DataNone:
      "none"
    of Async(v):
      "async " & $v
    of SyncFresh(v):
      "fresh " & $v
    of SyncStale(v):
      "stale " & $v
    of SyncTimedOut(v):
      "timed out " & $v

  check describe(toDataRead(DataStateNone, 7'u16)) == "none"
  check describe(toDataRead(DataStateAsync, 7'u16)) == "async 7"
  check describe(toDataRead(DataStateSyncFresh, 7'u16)) == "fresh 7"
  check describe(toDataRead(DataStateSyncStale, 7'u16)) == "stale 7"
  check describe(toDataRead(DataStateSyncTimedOut, 7'u16)) == "timed out 7"

test "the publisher's API SHOULD compile":
  # Compile-only: registerData, publish, subscribeData and readData issue syscalls
  type Publisher = object of Actr
    battPub: Option[DataPublisher[uint16]]

  var p: Publisher
  check compiles((p.battPub = registerData(battMv)))
    # parenthesized: not a named argument
  check compiles(p.battPub.get.publishData(3700'u16))
  check compiles(subscribeData(addr p, battMv))
  check compiles(readData(battMv))
  check not compiles(p.battPub.get.publishData(3700'u32)) # the item's type only

test "SigSysDataUpdated SHOULD be a system signal":
  check isSysSig(SigSysDataUpdated)
