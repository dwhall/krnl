## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL interface: system timer types
##
## The tick type of the kernel's clock, and the interface a platform's timer
## gives krnl_impl/systimer.  This module imports nothing heavy, so the
## platform timers and the kernel's data plane can use it without pulling in
## the kernel.
##

import effects

type
  ## Ticks of the kernel's clock: the platform timer's count since it started
  SysTick* = uint64

  ## The platform timer handler passes the current tick count to the callback,
  ## and the callback returns the absolute tick count for the next callback.
  PrivilegedModeCallback* =
    proc(nowTicks: SysTick): SysTick {.tags: [PrivilegedModeEffect].}

  ## What a platform's timer provides.  The platform fills in the procs;
  ## mainSysTimer() sets `prescaler` to the one it starts the timer with,
  ## so code that converts later passes the same one to `toTicks`.
  PlatTimerIntf* = object
    toTicks*: proc(millisecs: uint32, prescaler: uint32): SysTick
    stopTimer*: proc()
    startTimer*:
      proc(firstCallTicks: SysTick, callback: PrivilegedModeCallback, prescaler: uint32)
    getTicks*: proc(): SysTick
    prescaler*: uint32
