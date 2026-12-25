## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL interface: the data plane
##
## The data plane is how actrs share data.  One actr publishes a named value,
## the kernel keeps the latest copy, and every subscribed actr is notified
## when the value changes.  Values are copied in when published and copied out
## when read, inside syscalls, so actrs share nothing.
##
## A publisher declares its items in its interface module.  Subscribers import
## that module, so both sides use the same name and the same type:
##
##   # power_intf.nim
##   const
##     battMv* = declareData("c2lora.power.battMv", uint16, SyncData(periodMs: 1000))
##     usbPresent* = declareData("c2lora.power.usbPresent", bool, AsyncData())
##
## The publisher registers each item once, usually on SigSysInit, and keeps
## the handle it gets back:
##
##   battPub: Option[DataPublisher[uint16]] # in the publishing actr's object
##   self.battPub = registerData(battMv) # on SigSysInit
##   self.battPub.get.publishData(3700'u16) # each time there is a new reading
##
## A subscriber subscribes on SigSysInit, then reacts to SigSysDataUpdated,
## whose value is the item's name, by reading the item:
##
##   subscribeData(addr self, battMv) # on SigSysInit
##
##   of SigSysDataUpdated:
##     case val
##     of battMv.name:
##       case readData(battMv)
##       of {Async, SyncFresh}(mv): showVoltage(mv)
##       of SyncStale(mv): showOldVoltage(mv)
##       of SyncTimedOut(mv): showCrossedOutVoltage(mv)
##       of DataNone: showNoVoltage()
##     else: discard
##
## A subscriber gets one SigSysDataUpdated each time a publish changes the item's
## value or its state, and every read returns the latest value.  Its event
## queue needs room for the changes that can arrive before it runs.
## The project's main module creates the pool with krnl_impl/dataplane's
## `declareDataPool`, after importing every module that declares data.
##

import std/[options, strutils, typetraits]
import proj
import actr, namespace, signal, syscall
import ../krnl_impl/dataplane

export options, SigSysDataUpdated

type
  ## How often an item is published.  A SyncData item is published every
  ## `periodMs`, and goes stale after 3 periods without a publish and times
  ## out after 5.  An AsyncData item is published whenever it changes.
  Timeliness* = object
    case
    of AsyncData: discard
    of SyncData: periodMs*: uint32

  ## Describes a data item: its name, its type T and its timeliness.
  ## Create one with `declareData`.
  DataDecl*[T] = object
    nameHash: uint32
    periodMs: uint32 # 0 for an AsyncData item

  ## The right to publish a data item, from `registerData`.
  ## It can't be copied, and only this module builds one;
  ## the kernel rejects an empty one, such as from `default()`.
  DataPublisher*[T] = object
    slot: uint32 # the kernel's slot for the item, plus 1; 0 names no item
    nameHash: uint32

  ## The result of reading a data item.  Every state but DataNone carries
  ## the item's last published value.
  DataRead*[T] = object
    case
    of DataNone: discard
    of Async, SyncFresh, SyncStale, SyncTimedOut: value*: T

proc `=copy`*[T](dst: var DataPublisher[T], src: DataPublisher[T]) {.error.}
proc `=dup`*[T](src: DataPublisher[T]): DataPublisher[T] {.error.}

func periodMsOf(timeliness: Timeliness): uint32 =
  case timeliness
  of AsyncData: 0'u32
  of SyncData(periodMs): periodMs

func initDataDecl[T](nameHash: uint32, timeliness: Timeliness): DataDecl[T] =
  DataDecl[T](nameHash: nameHash, periodMs: periodMsOf(timeliness))

template declareData*(
    dottedName: static string, T: typedesc, timeliness: static Timeliness
): DataDecl[T] =
  ## Declares a data item named by hashing "<package>.<module>.<name>".
  ## T must be plain data (no string, seq or ref) with no padding bytes,
  ## and no bigger than proj.maxDataSz().  Every declaration adds to the
  ## size of the data pool, so declare items in a `const`.
  static:
    when dottedName.count('.') != 2:
      {.error: "a data item's name is <package>.<module>.<name>".}
    when not supportsCopyMem(T):
      {.error: "a data item is plain data: no string, seq or ref".}
    when not isPaddingFree[T]():
      {.error: "a data item's type MUST NOT have padding bytes".}
    when sizeof(T) > proj.maxDataSz():
      {.error: "a data item is bigger than proj.maxDataSz()".}
    when NS32(dottedName).uint32 == 0:
      {.error: "pick another name; this one hashes to 0".}
    countDataDecl(sizeof(T))
  initDataDecl[T](NS32(dottedName).uint32, timeliness)

func name*[T](decl: DataDecl[T]): EventValue =
  ## The item's name, as it comes in the value of SigSysDataUpdated
  EventValue(decl.nameHash)

proc registerData*[T](decl: DataDecl[T]): Option[DataPublisher[T]] =
  ## Makes the calling actr the item's one publisher.  Returns no handle if
  ## the item already has a publisher; the kernel counts that as an error.
  let slot = syscallRegisterData(decl.nameHash, sizeof(T), decl.periodMs)
  if slot >= 0:
    some(DataPublisher[T](slot: uint32(slot + 1), nameHash: decl.nameHash))
  else:
    none(DataPublisher[T])

proc publishData*[T](pub: DataPublisher[T], value: T) =
  ## Stores `value` as the item's latest value.  The kernel notifies every
  ## subscriber if this changes the item's value or its state.
  var newValue = value
  syscallPublishData(pub.slot, pub.nameHash, addr newValue, sizeof(T))

proc subscribeData*[T](actr: ptr Actr, decl: DataDecl[T]) =
  ## Subscribes the actr to the item, which need not be registered yet.
  ## If the item already has a value, the actr is notified straight away.
  syscallSubscribeData(actr, decl.nameHash, sizeof(T))

func toDataRead[T](state: DataState, value: T): DataRead[T] =
  case state
  of DataStateNone: DataNone()
  of DataStateAsync: Async(value: value)
  of DataStateSyncFresh: SyncFresh(value: value)
  of DataStateSyncStale: SyncStale(value: value)
  of DataStateSyncTimedOut: SyncTimedOut(value: value)

proc readData*[T](decl: DataDecl[T]): DataRead[T] =
  ## The item's latest value and how old it is.  Any actr may read any item.
  var value: T
  let state = syscallReadData(decl.nameHash, addr value, sizeof(T))
  toDataRead(state, value)
