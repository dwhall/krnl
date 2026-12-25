## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL data plane: the kernel's side
##
## The data pool holds the latest value of every data item, and a record per
## item holds its name, size, place in the pool, period, last publish time and
## subscribers.  Application code uses krnl_intf/dataplane instead.
##
## Sizing happens at compile time: every `declareData` (krnl_intf/dataplane)
## counts its item here, and `declareDataPool`, used once in the project's
## main module after it imports every actr, closes the count and creates the
## pool.  A declaration that comes after the pool is sized fails the build.
##
## Only the kernel calls the procs that change the pool, inside syscalls.
## They post no events themselves: each returns whom to notify and the
## syscall dispatcher posts SigSysDataUpdated, so this module runs on the host.
##

import std/macros
import plat, proj
import krnl_err
import ../krnl_intf/[actr_set, bitflags, systimer]

const dataAlign* = 4 ## Every item's place in the pool starts on this boundary

# A subscriber learns which item changed from the event's value.
# Not `static: assert`: a build with --assertions:off skips those.
when sizeof(EventValue) != sizeof(uint32):
  {.error: "the data plane needs a 32-bit EventValue to carry an item's name".}

type
  ## An item's state at the moment it is read
  DataState* = enum
    DataStateNone ## not registered, or never published
    DataStateAsync ## published at least once; has no period
    DataStateSyncFresh ## last published no more than 3 periods ago
    DataStateSyncStale ## last published more than 3 and up to 5 periods ago
    DataStateSyncTimedOut ## last published more than 5 periods ago

  ## The kernel's record of one data item
  DataRecord* = object
    lastPubTicks: SysTick
    subscribers: ActrSet
    periodTicks: uint32 # 0 for an async item; 32 bits keep the record small
    name: uint32
    offset: uint32 # where the item's value starts in the pool
    size: uint16
    placed: bool # the item has its place in the pool; it keeps it for good
    registered: bool # a publisher holds the item
    published: bool # the item has had a value since it was registered

  ## What `declareDataPool` gives the kernel
  DataPoolSz* = tuple[byteCnt, slotCnt: int]

## Compile-time sizing

var
  declByteCnt {.compileTime.} = 0
  declSlotCnt {.compileTime.} = 0
  declsClosed {.compileTime.} = false

func roundUpToAlign(size: int): int =
  (size + dataAlign - 1) and not (dataAlign - 1)

proc dataDeclsClosed*(): bool {.compileTime.} =
  ## True once `declareDataPool` has sized the pool
  declsClosed

proc countDataDecl*(size: int) {.compileTime.} =
  ## Adds one declared item to the pool's size.  Called by `declareData`.
  if declsClosed:
    error(
      "declareData came after declareDataPool sized the data pool; " &
        "import every module that declares data before declareDataPool"
    )
  declByteCnt += roundUpToAlign(size)
  inc declSlotCnt

proc closeDataDecls*(): DataPoolSz {.compileTime.} =
  ## Ends the count of declared items and returns the pool's size,
  ## including the project's spare room for actrs loaded at runtime.
  if declsClosed:
    error("declareDataPool may be used only once")
  declsClosed = true
  result = (byteCnt: declByteCnt, slotCnt: declSlotCnt)
  when declared(proj.dataPoolSpare):
    const spare = proj.dataPoolSpare()
    result.byteCnt += roundUpToAlign(spare.byteCnt)
    result.slotCnt += spare.slotCnt

func isPaddingFree*[T](): bool {.compileTime.} =
  ## True if no byte of a T is padding.  Padding can differ when the fields
  ## don't, so comparing the bytes of a padded type finds false changes.
  ## Case objects are not supported: their fields can't be iterated.
  when T is object or T is tuple:
    var fieldBytes = 0
    result = true
    for field in default(T).fields:
      fieldBytes += sizeof(field)
      result = result and isPaddingFree[typeof(field)]()
    result = result and fieldBytes == sizeof(T)
  elif T is array:
    isPaddingFree[typeof(default(T)[0])]()
  else:
    true

## The pool and the records

var
  pool: ptr UncheckedArray[byte]
  poolCap: int # bytes in the pool
  poolUsed: int # bytes given to items
  records: ptr UncheckedArray[DataRecord]
  recordCap: int
  recordCnt: int

proc initDataPlane*(mem: var openArray[byte], recs: var openArray[DataRecord]) =
  ## Hands the kernel the pool and the records that `declareDataPool` created.
  pool =
    if mem.len > 0:
      cast[ptr UncheckedArray[byte]](addr mem[0])
    else:
      nil
  poolCap = mem.len
  poolUsed = 0
  records =
    if recs.len > 0:
      cast[ptr UncheckedArray[DataRecord]](addr recs[0])
    else:
      nil
  recordCap = recs.len
  recordCnt = 0
  for rec in recs.mitems:
    rec = default(DataRecord)

template declareDataPool*() =
  ## Creates the data pool and hands it to the kernel.  Use it once, at the top
  ## level of the project's main module, after importing every module that
  ## declares data: the pool holds exactly the items declared so far,
  ## plus the project's spare room (`proj.dataPoolSpare`, if declared).
  const dataPoolSz = closeDataDecls()
  var
    krnlDataPool {.align: dataAlign.}: array[dataPoolSz.byteCnt, byte]
    krnlDataRecords: array[dataPoolSz.slotCnt, DataRecord]
  initDataPlane(krnlDataPool, krnlDataRecords)

proc panicNoRoom() {.noreturn.} =
  ## Running out of pool is a sizing error: every item needs a declareData,
  ## and actrs loaded at runtime need room from proj.dataPoolSpare().
  recordKrnlErr(ErrDataNoRoom)
  if outOfMemHook != nil:
    outOfMemHook()
  raiseAssert "KRNL's data pool has no room for another item"

proc findSlot(name: uint32): int =
  ## The slot of the record named `name`, or -1
  for slot in 0 ..< recordCnt:
    if records[slot].name == name:
      return slot
  -1

proc newSlot(name: uint32, size: int): int =
  ## Takes a fresh record for an item that has no publisher yet
  if recordCnt == recordCap:
    panicNoRoom()
  result = recordCnt
  inc recordCnt
  records[result] = DataRecord(name: name, size: size.uint16)

func stateAt(rec: DataRecord, now: SysTick): DataState =
  ## The item's state at `now`, from the time of its last publish
  if not (rec.registered and rec.published):
    DataStateNone
  elif rec.periodTicks == 0:
    DataStateAsync
  else:
    let
      age =
        if now > rec.lastPubTicks:
          now - rec.lastPubTicks
        else:
          0
      period = rec.periodTicks.SysTick
    if age <= 3 * period:
      DataStateSyncFresh
    elif age <= 5 * period:
      DataStateSyncStale
    else:
      DataStateSyncTimedOut

proc registerDataItem*(name: uint32, size: int, periodTicks: SysTick): int =
  ## Gives the item named `name` a publisher and a place in the pool.
  ## Returns the item's slot, or -1 if the item already has a publisher
  ## or was subscribed to with a type of a different size.
  if name == 0:
    recordKrnlErr(ErrDataBadHandle)
    return -1
  result = findSlot(name)
  if result < 0:
    result = newSlot(name, size)
  elif records[result].registered:
    recordKrnlErr(ErrDataDupName)
    return -1
  elif records[result].size.int != size:
    recordKrnlErr(ErrDataSzMismatch)
    return -1
  let rec = addr records[result]
  if not rec.placed:
    let roomNeeded = roundUpToAlign(size)
    if poolUsed + roomNeeded > poolCap:
      panicNoRoom()
    rec.offset = poolUsed.uint32
    poolUsed += roomNeeded
    rec.placed = true
  rec.registered = true
  rec.published = false
  # A longer period than 32 bits of ticks holds (about 36 hours at 32768 Hz)
  # is clamped to the longest one they hold
  rec.periodTicks = uint32(min(periodTicks, high(uint32).SysTick))

proc publishDataItem*(
    slot: int, name: uint32, src: pointer, size: int, now: SysTick
): ActrSet =
  ## Stores the item's new value.  Returns the subscribers to notify:
  ## all of them if the publish changed the item's value or its state,
  ## otherwise none.  A publish that names no registered item stores nothing.
  if slot notin 0 ..< recordCnt:
    recordKrnlErr(ErrDataBadHandle)
    return
  let rec = addr records[slot]
  if not rec.registered or rec.name != name or rec.size.int != size:
    recordKrnlErr(ErrDataBadHandle)
    return
  let
    stateBefore = stateAt(rec[], now)
    dst = addr pool[rec.offset]
  rec.lastPubTicks = now
  if stateBefore in {DataStateAsync, DataStateSyncFresh} and equalMem(dst, src, size):
    return
  copyMem(dst, src, size)
  rec.published = true
  # TODO: consider notifying subscribers when data goes stale.  For now an
  # actr that only waits for events finds out when it next reads the item,
  # though it is told when the item becomes fresh again.
  rec.subscribers

proc subscribeDataItem*(name: uint32, size: int, irqNmbr: IrqNmbr): bool =
  ## Subscribes the actr with `irqNmbr` to the item named `name`, which need
  ## not be registered yet.  Returns true if the item already has a value,
  ## so the new subscriber is to be notified straight away.
  if name == 0:
    return false
  var slot = findSlot(name)
  if slot < 0:
    slot = newSlot(name, size)
  elif records[slot].size.int != size:
    recordKrnlErr(ErrDataSzMismatch)
    return false
  let rec = addr records[slot]
  rec.subscribers.incl(irqNmbr)
  rec.registered and rec.published

proc readDataItem*(name: uint32, dst: pointer, size: int, now: SysTick): DataState =
  ## Copies the item's latest value to `dst` and returns the item's state.
  ## Copies nothing if the state is DataStateNone.
  let slot = findSlot(name)
  if slot < 0:
    return DataStateNone
  let rec = addr records[slot]
  if rec.size.int != size:
    recordKrnlErr(ErrDataSzMismatch)
    return DataStateNone
  result = stateAt(rec[], now)
  if result != DataStateNone:
    copyMem(dst, addr pool[rec.offset], size)

proc dataPoolUsed*(): tuple[byteCnt, slotCnt: int] =
  ## How much of the pool is taken: bytes given to items, and records in use
  (byteCnt: poolUsed, slotCnt: recordCnt)
