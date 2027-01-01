## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL: System call implementation and dispatcher
##

# We import this module, but don't call any of its procs directly.
# The SVC handlers are reached through the vector table.
{.used.}

import armv7m/core
import proj
import actr, dataplane, krnl, msgrouter, systimer
import ../krnl_intf/[effects, event, signal, syscall]

type StackedFrame = object
  r0, r1, r2, r3, r12, lr, pc, xpsr: uint32

# The data plane syscalls.  Each copies or compares data inside this SVC, so no
# actr or device ISR sees an item half-updated.

proc registerDataSvc(pargs: ptr SyscallArgs): int32 =
  ## Registers the item, its period converted to the kernel's clock ticks
  registerDataItem(pargs.dataName, pargs.dataSz, msToSysTicks(pargs.periodMs)).int32

proc publishDataSvc(pargs: ptr SyscallArgs) =
  ## Stores the item's new value and notifies its subscribers if it changed
  # The handle carries the slot plus 1, so that an empty handle names no item
  let
    subscribers = publishDataItem(
      pargs.dataSlot.int - 1, pargs.dataName1, pargs.dataSrc, pargs.dataSz1, sysTicks()
    )
    updateEvent = Event(sig: SigSysDataUpdated, val: EventValue(pargs.dataName1))
  postEventTo(subscribers, updateEvent)

proc subscribeDataSvc(pargs: ptr SyscallArgs) =
  ## Subscribes the actr, and notifies it now if the item already has a value
  let actr = pargs.actrAddr3
  assert isRegistered(actr), "Only a registered actr may subscribe"
  if isRegistered(actr) and
      subscribeDataItem(pargs.dataName2, pargs.dataSz2, actr[].irqNmbr):
    postEvent(actr, Event(sig: SigSysDataUpdated, val: EventValue(pargs.dataName2)))

proc readDataSvc(pargs: ptr SyscallArgs): DataState =
  ## Copies out the item's latest value and returns its state
  readDataItem(pargs.dataName3, pargs.dataDst, pargs.dataSz3, sysTicks())

proc dispatchSyscall(pargs: ptr SyscallArgs): SyscallResult {.inline.} =
  if pargs == nil:
    result.syscallId = SyscallInvalid
  else:
    result.syscallId = pargs.syscallId
    case result.syscallId
    of SyscallRegisterActr:
      registerActr(pargs.actrAddr)
    of SyscallRegisterSignals:
      result.token = registerSignals(pargs.nsHash, pargs.maxSig)
    of SyscallRegisterIrqHandler:
      registerIrqHandler(pargs.irqNmbr, pargs.irqHandler)
    of SyscallSubscribeToSig:
      subscribeToSig(pargs.actrAddr1, pargs.sig)
    of SyscallPublishEvent:
      publishEvent(pargs.event)
    of SyscallPostEvent:
      postEvent(pargs.actrAddr2, pargs.event1)
    of SyscallInitActrs:
      initActrs()
    of SyscallAllocMsg:
      result.msg = allocMsgBlock(pargs.msgSz)
    of SyscallPostMsg:
      sendMsg(pargs.dst, pargs.msg)
    of SyscallFreeMsg:
      freeMsg(pargs.msg1)
    of SyscallRegisterData:
      result.dataSlot = registerDataSvc(pargs)
    of SyscallPublishData:
      publishDataSvc(pargs)
    of SyscallSubscribeData:
      subscribeDataSvc(pargs)
    of SyscallReadData:
      result.dataState = readDataSvc(pargs)
    else:
      discard

proc SVC_HandlerBody(frame: ptr StackedFrame, svcArg: uint8) {.exportc, noconv.} =
  ## This handler implements the transition to privileged mode for syscalls.
  ## With this name, the linker places this handler in the nonvol vector table,
  ## which is then copied to the ram vector table at boot.
  # TODO: handle more than SVC #0
  # case svcArg
  # of 0'u8:
  let
    pargs = cast[ptr SyscallArgs](frame.r0)
    presult = cast[ptr SyscallResult](frame.r1)
  presult[] = dispatchSyscall(pargs)

proc SVC_Handler() {.exportc, noconv, asmNoStackFrame, tags: [PrivilegedModeEffect].} =
  asm """
    tst lr, #4          // EXC_RETURN bit 2: 0 = exn used MSP, 1 = used PSP
    ite eq              // Determine which stack pointer is active
    mrseq r0, msp
    mrsne r0, psp       // Stack pointer is in R0
    ldr   r1, [r0, #24] // stacked PC is in R1
    ldrb  r1, [r1, #-2] // SVC arg is in R1
    cmp   r1, #1        // SVC #1: an actr's eventHandler returned
    beq   `dispatchReturnSvc`
    b SVC_HandlerBody   // tail-call with r0 = ptr to StackedFrame
  """
