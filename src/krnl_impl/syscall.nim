## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL: System call implementation and dispatcher
##

# We import this module, but don't call any of its procs directly.
# The SVC handlers are reached through the vector table.
{.used.}

import armv7m/core
import krnl, msgrouter
import ../krnl_intf/[effects, syscall]

type StackedFrame = object
  r0, r1, r2, r3, r12, lr, pc, xpsr: uint32

proc dispatchSyscall(pargs: ptr SyscallArgs): SyscallResult {.inline.} =
  if pargs == nil:
    result.syscallId = SyscallInvalid
  else:
    result.syscallId = pargs.syscallId
    case result.syscallId
    of SyscallRegisterActr:
      registerActr(pargs.actrAddr, pargs.actrName)
    of SyscallRegisterSignals:
      result.token = registerSignals(pargs.nsHash, pargs.maxSig)
    of SyscallRegisterIrqHandler:
      registerIrqHandler(pargs.irqNmbr, pargs.irqHandler)
    of SyscallSubscribe:
      subscribe(pargs.actrAddr1, pargs.sig)
    of SyscallPublishEvent:
      publishEvent(pargs.event)
    of SyscallPostEvent:
      postEvent(pargs.actrAddr2, pargs.event1)
    of SyscallInitActrs:
      initActrs()
    of SyscallAllocMsg:
      result.msg = allocMsg(pargs.msgSz)
    of SyscallPostMsg:
      postMsg(pargs.dst, pargs.msg)
    of SyscallFreeMsg:
      freeMsg(pargs.msg1)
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
