## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL: System call interface and SVC dispatcher
##

import plat, proj, vectortable # vectortable for IrqHandler
import actr, data_state, event, signal, signal_registry
import ../krnl_intf/namespace
type
  SyscallId* = enum
    SyscallInvalid
    SyscallRegisterActr
    SyscallRegisterSignals # SyscallEnableTimerEvent # How to catch the event (no name)?
    SyscallRegisterIrqHandler
    SyscallSubscribeToSig
    SyscallPostEvent
    SyscallPublishEvent
    SyscallInitActrs
    SyscallAllocMsg
    SyscallPostMsg
    SyscallFreeMsg
    SyscallRegisterData
    SyscallPublishData
    SyscallSubscribeData
    SyscallReadData

  SyscallArgs* = object
    case syscallId*: SyscallId
    of SyscallInvalid, SyscallInitActrs:
      discard
    of SyscallRegisterActr:
      actrAddr*: ptr Actr
    of SyscallRegisterSignals:
      nsHash*: NamespaceHash32
      maxSig*: uint32
    of SyscallRegisterIrqHandler:
      irqNmbr*: IrqNmbr
      irqHandler*: IrqHandler
    of SyscallSubscribeToSig:
      actrAddr1*: ptr Actr
      sig*: Signal
    of SyscallPublishEvent:
      event*: Event
    of SyscallPostEvent:
      actrAddr2*: ptr Actr
      event1*: Event
    of SyscallAllocMsg:
      msgSz*: int
    of SyscallPostMsg:
      dst*: ActrName
      msg*: uint32
    of SyscallFreeMsg:
      msg1*: uint32
    of SyscallRegisterData:
      dataName*: uint32
      dataSz*: int
      periodMs*: uint32
    of SyscallPublishData:
      dataSlot*: uint32
      dataName1*: uint32
      dataSrc*: pointer
      dataSz1*: int
    of SyscallSubscribeData:
      actrAddr3*: ptr Actr
      dataName2*: uint32
      dataSz2*: int
    of SyscallReadData:
      dataName3*: uint32
      dataDst*: pointer
      dataSz3*: int

  SyscallResult* = object
    case syscallId*: SyscallId
    of SyscallInvalid, SyscallRegisterActr, SyscallRegisterIrqHandler,
        SyscallSubscribeToSig, SyscallPostEvent, SyscallPublishEvent, SyscallInitActrs,
        SyscallPostMsg, SyscallFreeMsg, SyscallPublishData, SyscallSubscribeData:
      discard
    of SyscallRegisterSignals:
      token*: SigPubToken
    of SyscallAllocMsg:
      msg*: uint32
    of SyscallRegisterData:
      dataSlot*: int32 # -1 if the item was not registered
    of SyscallReadData:
      dataState*: DataState

proc syscall(syscallArgs: ptr SyscallArgs): SyscallResult {.inline.} =
  ## Issues an SVC with R0 = ptr to SyscallArgs, R1 = ptr to result.
  ## The syscall impl writes the result directly into result;
  ## no value is communicated back via R0.
  when defined(arm):
    let pResult = addr result
    asm """
      mov r0, %0
      mov r1, %1
      svc #0
      :
      : "r"(`syscallArgs`), "r"(`pResult`)
      : "r0", "r1", "memory"
    """
    result
  else:
    # A no-op off target, so modules that issue syscalls still compile for the host tests
    {.hint: "syscall is only supported for ARM targets; it does nothing here".}

proc syscallRegisterActr*(actrAddr: ptr Actr) =
  ## Issues a syscall to register an actor with the kernel.
  ## The kernel rejects an actr whose name is already registered.
  let args = SyscallArgs(syscallId: SyscallRegisterActr, actrAddr: actrAddr)
  discard syscall(addr args)

proc syscallRegisterSignals*(dottedNames: static string, maxSig: uint32): SigPubToken =
  const nsHash = NS32(dottedNames)
  let args =
    SyscallArgs(syscallId: SyscallRegisterSignals, nsHash: nsHash, maxSig: maxSig)
  let scResult = syscall(addr args)
  scResult.token

proc syscallRegisterIrqHandler*(irqNmbr: IrqNmbr, irqHandler: IrqHandler) =
  let args = SyscallArgs(
    syscallId: SyscallRegisterIrqHandler, irqNmbr: irqNmbr, irqHandler: irqHandler
  )
  discard syscall(addr args)

proc syscallSubscribeToSig*(actr: ptr Actr, sig: Signal) =
  let args = SyscallArgs(syscallId: SyscallSubscribeToSig, actrAddr1: actr, sig: sig)
  discard syscall(addr args)

proc syscallPostEvent*(actr: ptr Actr, event: Event) =
  let args = SyscallArgs(syscallId: SyscallPostEvent, actrAddr2: actr, event1: event)
  discard syscall(addr args)

proc syscallPublishEvent*(event: Event) =
  let args = SyscallArgs(syscallId: SyscallPublishEvent, event: event)
  discard syscall(addr args)

proc syscallInitActrs*() =
  ## The krnl posts SigSysInit to every registered actr (once per boot).
  ## The actrs run their init when the SVC returns, before this returns.
  # TODO: sysinit with a value to assist sequencing inits
  let args = SyscallArgs(syscallId: SyscallInitActrs)
  discard syscall(addr args)

# The message syscalls deal in raw handles; use krnl_intf/msgrouter instead,
# whose MsgHandle owns the message and frees it when dropped.

proc syscallAllocMsg*(msgSz: int): uint32 =
  ## The kernel takes a block of at least `msgSz` bytes from its message pools
  ## and returns the handle that names it, or 0 if it has no block to give.
  let args = SyscallArgs(syscallId: SyscallAllocMsg, msgSz: msgSz)
  syscall(addr args).msg

proc syscallPostMsg*(dst: ActrName, msg: uint32) =
  ## The kernel posts SigSysMsgRcvd, with `msg` as its value, to the actr named `dst`
  let args = SyscallArgs(syscallId: SyscallPostMsg, dst: dst, msg: msg)
  discard syscall(addr args)

proc syscallFreeMsg*(msg: uint32) =
  ## The kernel returns the message's block to its pool
  let args = SyscallArgs(syscallId: SyscallFreeMsg, msg1: msg)
  discard syscall(addr args)

# The data plane syscalls deal in raw names and slots; use krnl_intf/dataplane
# instead, whose declarations and handles keep each item's name and type together.

proc syscallRegisterData*(name: uint32, size: int, periodMs: uint32): int =
  ## The kernel gives the item a publisher and a place in the data pool and
  ## returns the item's slot, or -1 if the item already has a publisher
  ## or does not fit.
  let args = SyscallArgs(
    syscallId: SyscallRegisterData, dataName: name, dataSz: size, periodMs: periodMs
  )
  syscall(addr args).dataSlot

proc syscallPublishData*(slot: uint32, name: uint32, src: pointer, size: int) =
  ## The kernel copies the item's new value from `src` and, if the item
  ## changed, posts SigSysDataUpdated to every subscriber.
  ## `slot` is the item's slot plus 1, so that 0 names no item.
  let args = SyscallArgs(
    syscallId: SyscallPublishData,
    dataSlot: slot,
    dataName1: name,
    dataSrc: src,
    dataSz1: size,
  )
  discard syscall(addr args)

proc syscallSubscribeData*(actr: ptr Actr, name: uint32, size: int) =
  ## The kernel subscribes the actr to the item and, if the item already
  ## has a value, posts SigSysDataUpdated to the actr.
  let args = SyscallArgs(
    syscallId: SyscallSubscribeData, actrAddr3: actr, dataName2: name, dataSz2: size
  )
  discard syscall(addr args)

proc syscallReadData*(name: uint32, dst: pointer, size: int): DataState =
  ## The kernel copies the item's latest value to `dst` and returns its state
  let args = SyscallArgs(
    syscallId: SyscallReadData, dataName3: name, dataDst: dst, dataSz3: size
  )
  syscall(addr args).dataState
