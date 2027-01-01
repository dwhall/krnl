## Copyright 2026 Dean Hall See LICENSE for details

import unittest2

# module under test:
include ../src/krnl_impl/dataplane # not krnl_intf/dataplane

const
  battName = 0xBA77'u32
  usbName = 0x05B0'u32
  period = 100'u64 # ticks
  subA = IrqNmbr(3)
  subB = IrqNmbr(7)

var
  testPool: array[16, byte]
  testRecs: array[3, DataRecord]

proc freshPlane() =
  initDataPlane(testPool, testRecs)
  initKrnlErrs()

proc pub[T](slot: int, name: uint32, value: T, now: SysTick): ActrSet =
  var v = value
  publishDataItem(slot, name, addr v, sizeof(T), now)

proc read[T](name: uint32, now: SysTick): (DataState, T) =
  var v: T
  result[0] = readDataItem(name, addr v, sizeof(T), now)
  result[1] = v

test "registerDataItem SHOULD give each item a slot and its own place in the pool":
  freshPlane()
  let
    batt = registerDataItem(battName, 2, period)
    usb = registerDataItem(usbName, 1, 0)
  check batt == 0
  check usb == 1
  check dataPoolUsed() == (byteCnt: 8, slotCnt: 2) # each rounded up to 4 bytes

test "an item SHOULD read as DataStateNone until it is published":
  freshPlane()
  check read[uint16](battName, 0)[0] == DataStateNone # not registered
  discard registerDataItem(battName, 2, period)
  check read[uint16](battName, 0)[0] == DataStateNone # never published

test "a read SHOULD return the latest published value":
  freshPlane()
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 10)
  discard pub(slot, battName, 3650'u16, 20)
  check read[uint16](battName, 20) == (DataStateSyncFresh, 3650'u16)

test "an async item SHOULD never go stale":
  freshPlane()
  let slot = registerDataItem(usbName, 1, 0)
  discard pub(slot, usbName, true, 0)
  check read[bool](usbName, 1_000_000) == (DataStateAsync, true)

test "a sync item SHOULD go stale after 3 periods and time out after 5":
  freshPlane()
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 1000)
  check read[uint16](battName, 1000 + 3 * period)[0] == DataStateSyncFresh
  check read[uint16](battName, 1001 + 3 * period) == (DataStateSyncStale, 3700'u16)
  check read[uint16](battName, 1000 + 5 * period)[0] == DataStateSyncStale
  check read[uint16](battName, 1001 + 5 * period) == (DataStateSyncTimedOut, 3700'u16)

test "the first publish SHOULD notify every subscriber":
  freshPlane()
  check not subscribeDataItem(battName, 2, subA)
  check not subscribeDataItem(battName, 2, subB)
  let
    slot = registerDataItem(battName, 2, period)
    notified = pub(slot, battName, 3700'u16, 0)
  check subA in notified
  check subB in notified
  check notified.card == 2

test "a publish that changes nothing SHOULD notify nobody":
  freshPlane()
  discard subscribeDataItem(battName, 2, subA)
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 0)
  check pub(slot, battName, 3700'u16, period).isEmpty
  check subA in pub(slot, battName, 3699'u16, 2 * period)

test "an unchanged publish SHOULD restart a fresh item's age":
  freshPlane()
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 0)
  discard pub(slot, battName, 3700'u16, 3 * period)
  check read[uint16](battName, 6 * period)[0] == DataStateSyncFresh

test "an unchanged publish SHOULD notify when it makes a stale item fresh again":
  freshPlane()
  discard subscribeDataItem(battName, 2, subA)
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 0)
  check subA in pub(slot, battName, 3700'u16, 4 * period) # was stale
  check subA in pub(slot, battName, 3700'u16, 10 * period) # was timed out
  check read[uint16](battName, 10 * period)[0] == DataStateSyncFresh

test "subscribing to an item that has a value SHOULD ask to notify straight away":
  freshPlane()
  let slot = registerDataItem(battName, 2, period)
  check not subscribeDataItem(battName, 2, subA) # registered, no value yet
  discard pub(slot, battName, 3700'u16, 0)
  check subscribeDataItem(battName, 2, subB)

test "subscribing before the item is registered SHOULD share the item's record":
  freshPlane()
  discard subscribeDataItem(battName, 2, subA)
  check registerDataItem(battName, 2, period) == 0
  check dataPoolUsed().slotCnt == 1

test "registering a name that has a publisher SHOULD fail and count an error":
  freshPlane()
  check registerDataItem(battName, 2, period) >= 0
  check registerDataItem(battName, 2, period) == -1
  check krnlErrCnt(ErrDataDupName) == 1

test "a publish that names no registered item SHOULD store nothing and count an error":
  freshPlane()
  let slot = registerDataItem(battName, 2, period)
  discard subscribeDataItem(battName, 2, subA)
  check pub(-1, battName, 1'u16, 0).isEmpty # an empty handle
  check pub(slot, usbName, 1'u16, 0).isEmpty # the wrong name
  check pub(slot, battName, 1'u32, 0).isEmpty # the wrong size
  check pub(2, battName, 1'u16, 0).isEmpty # a slot that is not in use
  check krnlErrCnt(ErrDataBadHandle) == 4
  check read[uint16](battName, 0)[0] == DataStateNone

test "using an item with a type of another size SHOULD fail and count an error":
  freshPlane()
  discard subscribeDataItem(battName, 2, subA)
  check registerDataItem(battName, 4, period) == -1
  check not subscribeDataItem(battName, 4, subB)
  let slot = registerDataItem(battName, 2, period)
  discard pub(slot, battName, 3700'u16, 0)
  check read[uint32](battName, 0)[0] == DataStateNone
  check krnlErrCnt(ErrDataSzMismatch) == 3

test "running out of records SHOULD fail and count an error":
  freshPlane()
  for name in 1'u32 .. 3'u32:
    discard subscribeDataItem(name, 1, subA)
  check not subscribeDataItem(4, 1, subA)
  check registerDataItem(4, 1, 0) == -1
  check krnlErrCnt(ErrDataPanicNoRoom) == 2
  check dataPoolUsed() == (byteCnt: 0, slotCnt: 3)

test "running out of pool bytes SHOULD fail and count an error":
  freshPlane()
  discard registerDataItem(1, 12, 0)
  check registerDataItem(2, 8, 0) == -1
  check krnlErrCnt(ErrDataPanicNoRoom) == 1
  check dataPoolUsed().byteCnt == 12
  check pub(1, 2, 7'u64, 0).isEmpty # the item can't be published
  check read[uint64](2, 0)[0] == DataStateNone

test "isPaddingFree SHOULD reject types with padding bytes":
  type
    Packed = object
      a, b: uint16

    Padded = object
      a: uint8
      b: uint32

    Nested = object
      p: Padded

  check isPaddingFree[uint32]()
  check isPaddingFree[Packed]()
  check isPaddingFree[array[3, Packed]]()
  check isPaddingFree[(uint16, uint16)]()
  check not isPaddingFree[Padded]()
  check not isPaddingFree[Nested]()
  check not isPaddingFree[array[2, Padded]]()
  check not isPaddingFree[(uint8, uint32)]()

test "a period longer than 32 bits of ticks SHOULD be clamped, not wrapped":
  freshPlane()
  let
    longPeriod = high(uint32).SysTick + 10
    slot = registerDataItem(battName, 2, longPeriod)
  discard pub(slot, battName, 3700'u16, 0)
  check read[uint16](battName, 3 * high(uint32).SysTick)[0] == DataStateSyncFresh
  check read[uint16](battName, 3 * high(uint32).SysTick + 1)[0] == DataStateSyncStale
