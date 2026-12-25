## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL system timers
##
## A system timer is a timer that emits an Event when it expires.  There are two
## kinds of system timers: project and private.  Project timers are declared in
## the project and are published to all subscribed Actrs.  Project timers do
## not start being published until after system init is complete.  Private
## timers are declared by a single Actr and are posted only to that Actr.
## Private timers may be one-shot or periodic.
##

import std/heapqueue
import proj
import krnl
import ../krnl_intf/[effects, event, signal, systimer]

# The platform timers implement these; the project names them through this module
export SysTick, PrivilegedModeCallback, PlatTimerIntf

const nsSysTimer = "sys.krnl.timer"

type
  SysTimer* = object
    timers: HeapQueue[TimerInstance]
    platTimer: PlatTimerIntf

  TimerInstance = object
    nextCallTicks: SysTick
    intervalTicks: SysTick
    sig: Signal
    periodic: bool

  SysTimerDecl = object
    intervalMs: uint32
    sig: Signal

## The system timer that keeps the kernel's clock; set only by mainSysTimer()
# TODO: use not-nil semantics when a future Nim has them (Nimony does now),
# so the compiler, not the asserts below, proves mainSysTimer() set it.
var clock: ptr SysTimer

proc sysTicks*(): SysTick =
  ## The kernel's clock: the system timer's tick count now
  assert clock != nil, "mainSysTimer() MUST run before mainKrnl()"
  clock[].platTimer.getTicks()

proc msToSysTicks*(millisecs: uint32): SysTick =
  ## The number of the kernel's clock ticks in `millisecs`.
  ## Callers get the conversion without knowing the platform timer's prescaler:
  ## that detail stays with the PlatTimerIntf that mainSysTimer() was given.
  assert clock != nil, "mainSysTimer() MUST run before mainKrnl()"
  clock[].platTimer.toTicks(millisecs, clock[].platTimer.prescaler)

proc SigSysTimer*(sigOrd: static uint32): Signal {.compiletime.} =
  ## Returns a signal for the system timer with the given ordinal.
  Sig(nsSysTimer, sigOrd)

proc declareSysTimer*(
    intervalMs: static uint32, sigOrd: static uint32
): SysTimerDecl {.compiletime.} =
  ## Returns a system timer declaration for the given interval and signal ordinal.
  SysTimerDecl(intervalMs: intervalMs, sig: SigSysTimer(sigOrd))

proc `<`(a, b: TimerInstance): bool =
  ## Imposes order in the heapqueue based on the next timer to expire
  a.nextCallTicks < b.nextCallTicks

proc mainSysTimer*(
    sysTimer: ptr SysTimer,
    platTimer: sink PlatTimerIntf,
    timerDeclarationList: openArray[SysTimerDecl],
    prescaler: uint32 = 0,
) =
  ## Initializes the system timer with the given platform timer interface.
  ## switchToRamVectorTable() MUST be called before this.
  ## This MUST be called before any timers are created or used,
  ## and before mainKrnl().

  proc timerCallback(nowTicks: SysTick): SysTick =
    ## This is the callback that is called by the platform timer when a timer expires.
    ## It keeps a reference to the sysTimer,publishes the signal of the expired timer
    ## and returns the next absolute tick count for the next timer to expire.
    # For each timer that has expired, publish its signal.
    # If the timer is periodic, reschedule it for its next expiration;
    # TODO: support margins for timer expiration (~5ms worth of ticks?)
    while sysTimer[].timers.len > 0 and sysTimer[].timers[0].nextCallTicks <= nowTicks:
      var expiredTimer = sysTimer[].timers.pop()
      # The event value carries the low 32 bits of the tick count
      let evnt =
        Event(sig: expiredTimer.sig, val: EventValue(nowTicks and 0xFFFF_FFFF'u64))
      publishEvent(evnt)
      if expiredTimer.periodic:
        inc expiredTimer.nextCallTicks, expiredTimer.intervalTicks
        sysTimer[].timers.push(expiredTimer)
    if sysTimer[].timers.len > 0:
      result = sysTimer[].timers[0].nextCallTicks
    else:
      result = 0.SysTick

  sysTimer[].platTimer = platTimer
  sysTimer[].platTimer.prescaler = prescaler
  clock = sysTimer
  let now = platTimer.getTicks()
  for i, decl in timerDeclarationList.pairs:
    let
      intervalTicks = platTimer.toTicks(decl.intervalMs, prescaler)
      firstCallTicks = now + intervalTicks
      timer = TimerInstance(
        nextCallTicks: firstCallTicks,
        intervalTicks: intervalTicks,
        sig: decl.sig,
        periodic: true,
      )
    sysTimer[].timers.push(timer)
  # The heap's 0th element is the next timer to expire
  let firstCallTicks = sysTimer[].timers[0].nextCallTicks
  sysTimer[].platTimer.startTimer(firstCallTicks, timerCallback, prescaler)
