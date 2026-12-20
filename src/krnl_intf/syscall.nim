## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL: System call interface and SVC dispatcher
##

import plat, proj, vectortable # vectortable for IrqHandler
import actr, event, signal, signal_registry
import ../krnl_intf/namespace
type
  SyscallId* = enum
    SyscallInvalid
    SyscallRegisterActr
    SyscallRegisterSignals # SyscallEnableTimerEvent # How to catch the event (no name)?
    SyscallRegisterIrqHandler
    SyscallSubscribe
    SyscallPostEvent
    SyscallPublishEvent
    SyscallInitActrs
    SyscallAllocMsg
    SyscallPostMsg
    SyscallFreeMsg

  SyscallArgs* = object
    case syscallId*: SyscallId
    of SyscallInvalid, SyscallInitActrs:
      discard
    of SyscallRegisterActr:
      actrAddr*: ptr Actr
      actrName*: ActrName
    of SyscallRegisterSignals:
      nsHash*: NamespaceHash32
      maxSig*: uint32
    of SyscallRegisterIrqHandler:
      irqNmbr*: IrqNmbr
      irqHandler*: IrqHandler
    of SyscallSubscribe:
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

  SyscallResult* = object
    case syscallId*: SyscallId
    of SyscallInvalid, SyscallRegisterActr, SyscallRegisterIrqHandler, SyscallSubscribe,
        SyscallPostEvent, SyscallPublishEvent, SyscallInitActrs, SyscallPostMsg,
        SyscallFreeMsg:
      discard
    of SyscallRegisterSignals:
      token*: SigPubToken
    of SyscallAllocMsg:
      msg*: uint32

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

proc syscallRegisterActr*(actrAddr: ptr Actr, name = NoActrName) =
  ## Issues a syscall to register an actor with the kernel.
  ## Give a `name` (see actrName) if the actr receives messages;
  ## the kernel rejects a name that is already registered.
  let args =
    SyscallArgs(syscallId: SyscallRegisterActr, actrAddr: actrAddr, actrName: name)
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

proc syscallSubscribe*(actr: ptr Actr, sig: Signal) =
  let args = SyscallArgs(syscallId: SyscallSubscribe, actrAddr1: actr, sig: sig)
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
  ## and returns the handle that names it.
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
