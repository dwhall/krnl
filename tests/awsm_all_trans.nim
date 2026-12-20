#!fmt: off

# This is a pedagogical state machine that contains all possible state
# transition topologies up to four levels of state nesting;
# making it a good example for testing the code which handles transitions.
# Reference: PSiCC2, Figure 2.11, p. 88 (PDF p.105)
# https://www.state-machine.com/doc/PSiCC2.pdf
# Fig 2.11 is updated in the PSiCC2 Errata, p. 6 (PDF p.11):
# https://www.state-machine.com/doc/PSiCC2_Updates+Errata.pdf
# This machine follows the Errata figure (e.g. s21 -G-> s1, not s11).
# A guard that evaluates false returns RetUnhandled so the event
# continues to the superstate. The TERMINATE transition is omitted.

import proj
import actr, awsm, effects, event, signal

type
  AllTransAwsm = object of Awsm
    foo: int
    entryCount: int # strictly for testing
    exitCount: int  # strictly for testing

const
  ASig = Sig("test.awsm.alltrans", 0)
  BSig = Sig("test.awsm.alltrans", 1)
  CSig = Sig("test.awsm.alltrans", 2)
  DSig = Sig("test.awsm.alltrans", 3)
  ESig = Sig("test.awsm.alltrans", 4)
  FSig = Sig("test.awsm.alltrans", 5)
  GSig = Sig("test.awsm.alltrans", 6)
  HSig = Sig("test.awsm.alltrans", 7)
  ISig = Sig("test.awsm.alltrans", 8)

  AEvt* = Event(sig:ASig, val:0)
  BEvt* = Event(sig:BSig, val:0)
  CEvt* = Event(sig:CSig, val:0)
  DEvt* = Event(sig:DSig, val:0)
  EEvt* = Event(sig:ESig, val:0)
  FEvt* = Event(sig:FSig, val:0)
  GEvt* = Event(sig:GSig, val:0)
  HEvt* = Event(sig:HSig, val:0)
  IEvt* = Event(sig:ISig, val:0)

proc dispatch(self: var Awsm, evt: Event) =
  ## Test convenience: dispatch an Event as the krnl would (sig, val)
  discard awsm.dispatch(self, evt.sig, evt.val)

# Fwd decls
proc s2(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].}
proc s11(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].}
proc s211(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].}

proc initial(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  AllTransAwsm(base).foo = 0
  returnTransitioned(base, s2)

proc initAllTransAwsm*(self: var AllTransAwsm) =
  self.initAwsm("app.test.allTrans", 4, 0.ActrPriority, initial)

proc s(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysInit:
    returnTransitioned(base, s11)
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of ESig:
    returnTransitioned(base, s11)
  of ISig:  # I [me->foo] / me->foo = 0
    if AllTransAwsm(base).foo != 0:
      AllTransAwsm(base).foo = 0
      return RetHandled
    return RetUnhandled
  else:
    returnSuper(base, top)

proc s1(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysInit:
    returnTransitioned(base, s11)
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of ASig:
    returnTransitioned(base, s1)
  of BSig:
    returnTransitioned(base, s11)
  of CSig:
    returnTransitioned(base, s2)
  of DSig:  # D [!me->foo] / me->foo = 1
    if AllTransAwsm(base).foo == 0:
      AllTransAwsm(base).foo = 1
      returnTransitioned(base, s)
    return RetUnhandled
  of FSig:
    returnTransitioned(base, s211)
  of ISig:
    return RetHandled
  else:
    returnSuper(base, s)

proc s11(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of DSig:  # D [me->foo] / me->foo = 0
    if AllTransAwsm(base).foo != 0:
      AllTransAwsm(base).foo = 0
      returnTransitioned(base, s1)
    return RetUnhandled
  of GSig:
    returnTransitioned(base, s211)
  of HSig:
    returnTransitioned(base, s)
  else:
    returnSuper(base, s1)

proc s2(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysInit:
    returnTransitioned(base, s211)
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of CSig:
    returnTransitioned(base, s1)
  of FSig:
    returnTransitioned(base, s11)
  of ISig:  # I [!me->foo] / me->foo = 1
    if AllTransAwsm(base).foo == 0:
      AllTransAwsm(base).foo = 1
      return RetHandled
    return RetUnhandled
  else:
    returnSuper(base, s)

proc s21(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysInit:
    returnTransitioned(base, s211)
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of ASig:
    returnTransitioned(base, s21)
  of BSig:
    returnTransitioned(base, s211)
  of GSig:
    returnTransitioned(base, s1)
  else:
    returnSuper(base, s2)

proc s211(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  case sig:
  of SigSysEntry:
    inc AllTransAwsm(base).entryCount
    return RetHandled
  of SigSysExit:
    inc AllTransAwsm(base).exitCount
    return RetHandled
  of DSig:
    returnTransitioned(base, s21)
  of HSig:
    returnTransitioned(base, s)
  else:
    returnSuper(base, s21)
