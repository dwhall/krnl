#!fmt: off

import unittest2

include awsm_all_trans

import std/importutils
# Tests set the current state directly to start from a given state
privateAccess(Awsm)

echo "s:    " & repr s
echo "s1:   " & repr s1
echo "s11:  " & repr s11
echo "s2:   " & repr s2
echo "s21:  " & repr s21
echo "s211: " & repr s211
echo "top:  " & repr top

test "States can test for state equality":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = top
  check a.currentHandler == top

test "Handlers can access the subtype's custom fields":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.foo = 42
  a.currentHandler = s
  a.dispatch(IEvt)  # s: I [me->foo] / me->foo = 0
  check a.foo == 0

type OtherAwsm = object of Awsm

test "A handler given the wrong Awsm subtype fails (when checks are on)":
  var b: OtherAwsm
  b.initAwsm("app.test.other", 4, 0.ActrPriority, s1)  # s1 is a handler for AllTransAwsm, not OtherAwsm
  expect ObjectConversionDefect:
    b.dispatch(AEvt)

test "Initial transitions are taken from implicit 'initial' handler":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  discard awsm.dispatch(a, SigSysInit, 0)
  check a.foo == 0
  check a.currentHandler == s211

test "Initial transitions are taken from explicit 'initial' handler":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = initial
  discard awsm.dispatch(a, SigSysInit, 0)
  check a.foo == 0
  # Initial to s2, then to s211
  check a.currentHandler == s211

test "Initial transition enters every state from top down to the leaf":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  discard awsm.dispatch(a, SigSysInit, 0)
  check a.exitCount == 0
  check a.entryCount == 4  # enter s, s2, s21, s211

test "SigSysInit from the krnl takes the initial transitions":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.foo = 42
  check awsm.dispatch(a, SigSysInit, 0) == RetTransitioned
  check a.foo == 0  # set by the initial handler
  check a.currentHandler == s211
  check a.exitCount == 0
  check a.entryCount == 4  # enter s, s2, s21, s211

proc badInitTarget(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  # Malformed: the initial transition targets s2, which is not a substate
  case sig:
  of SigSysInit:
    returnTransitioned(base, s2)
  else:
    returnSuper(base, s)

proc badInitial(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  returnTransitioned(base, badInitTarget)

test "Initial transition to a non-substate fails instead of looping forever":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = badInitial
  expect AssertionDefect:
    discard awsm.dispatch(a, SigSysInit, 0)

proc guarded(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  # A guarded transition written without a case/else must not fall through
  if sig == ASig:
    returnTransitioned(base, s1)
  returnSuper(base, s)

test "returnTransitioned returns from the handler":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = guarded
  a.dispatch(AEvt)
  check a.currentHandler == s11  # s1, then initial to s11

proc unhandledA(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  # Returns RetUnhandled for A, as when a guard evaluates false
  if sig == ASig:
    return RetUnhandled
  returnSuper(base, s1)

test "RetUnhandled passes the event to the superstate":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = unhandledA
  a.dispatch(AEvt)
  check a.currentHandler == s11  # s1 -A-> s1, initial to s11

# A chain nested 7 deep (s, d1..d6), one deeper than MaxHandlerNestDepth
proc d1(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, s)
proc d2(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, d1)
proc d3(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, d2)
proc d4(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, d3)
proc d5(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, d4)
proc d6(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} = returnSuper(self, d5)
proc tooDeepInitial(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
    {.forbids: [PrivilegedModeEffect].} =
  returnTransitioned(base, d6)

test "Nesting deeper than MaxHandlerNestDepth fails instead of overflowing":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = tooDeepInitial
  expect AssertionDefect:
    discard awsm.dispatch(a, SigSysInit, 0)

test "Unhandled event remains in current state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(AEvt)
  check a.exitCount == 0
  check a.entryCount == 0
  check a.currentHandler == s

test "Handled event remains in current state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(IEvt)
  check a.exitCount == 0
  check a.entryCount == 0
  check a.currentHandler == s

test "Transition to same state should exit, re-enter and follow initial":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(AEvt)
  check a.exitCount == 1  # exit s1
  check a.entryCount == 2  # enter s1, enter s11
  # After transition to self, follow initial transition to s11
  check a.currentHandler == s11

test "This particular transition to same state does not change the awsm variable":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.foo = 42
  a.dispatch(AEvt)
  check a.foo == 42

test "An event can cause a transition to super state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.dispatch(DEvt)
  # from s1, D transitions to s, then initial transition to s11
  check a.currentHandler == s11

test "Transition to super state should enter via initial transition":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(DEvt)
  check a.exitCount == 1  # exit s1
  check a.entryCount == 2  # enter s1, s11

test "Transition to sub state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.dispatch(BEvt)
  check a.currentHandler == s11

test "Transition to sub state should not exit the starting state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(BEvt)
  check a.exitCount == 0
  check a.entryCount == 1  # enter s11

test "Transition up two states":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s11
  a.dispatch(HEvt)
  # After transition to s, follow initial transition to s11
  check a.currentHandler == s11

test "Transition up two states does not exit or re-enter the target":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s11
  a.dispatch(HEvt)
  check a.exitCount == 2   # exit s11, s1
  check a.entryCount == 2  # enter s1, s11 (via s's initial transition)

test "Transition down two states":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s
  a.dispatch(EEvt)
  check a.currentHandler == s11

test "Transition up one, down one":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s1
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(CEvt)
  check a.exitCount == 1  # exit s1
  check a.entryCount == 3  # enter s2, s21, s211
  # After transition to s2, follow initial transition to s211
  check a.currentHandler == s211

test "Transition up one, down one (reverse from other test)":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s2
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(CEvt)
  check a.exitCount == 1  # exit s2
  check a.entryCount == 2  # enter s1, s11
  # After transition to s1, follow initial transition to s11
  check a.currentHandler == s11

test "Transition up two, down two":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s21
  a.dispatch(FEvt)
  check a.currentHandler == s11

test "Indirect initial transitions are taken":
  # Indirect initial transitions occur when a transition target
  # has an initial transition, which must be processed.
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s211
  a.dispatch(GEvt)
  # G transitions to s1, which has an initial transition to s11
  check a.currentHandler == s11

test "Indirect initial transitions are taken after transition to same state":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  a.currentHandler = s11
  a.entryCount = 0
  a.exitCount = 0
  a.dispatch(AEvt)
  check a.exitCount == 2  # exit s11, exit s1
  check a.entryCount == 2  # enter s1, enter s11
  # After transition to s1, follow initial transition to s11
  check a.currentHandler == s11

test "Sequential transitions from PSiCC2 Fig. 2.12":
  var a: AllTransAwsm
  a.initAllTransAwsm()
  discard awsm.dispatch(a, SigSysInit, 0)  # foo = 0; s2, then initial to s21, s211
  check a.currentHandler == s211
  check a.foo == 0
  a.dispatch(GEvt)  # s211 -> s21 -G-> s1 (then initial to s11)
  check a.currentHandler == s11
  a.dispatch(IEvt)  # s11 -> s1 -I-> (internal, stay in s11)
  check a.currentHandler == s11
  a.dispatch(AEvt)  # s11 -> s1 -A-> s1 (self-transition, then initial to s11)
  check a.currentHandler == s11
  a.dispatch(DEvt)  # s11 D [foo] false -> s1 -D [!foo]-> s (foo = 1, initial to s11)
  check a.currentHandler == s11
  check a.foo == 1
  a.dispatch(DEvt)  # s11 -D [foo]-> s1 (foo = 0, then initial to s11)
  check a.currentHandler == s11
  check a.foo == 0
  a.dispatch(CEvt)  # s11 -> s1 -C-> s2 (then initial to s21, s211)
  check a.currentHandler == s211
  a.dispatch(EEvt)  # s211 -> s21 -> s2 -> s -E-> s11
  check a.currentHandler == s11
  a.dispatch(EEvt)  # s11 -> s1 -> s -E-> s11
  check a.currentHandler == s11
  a.dispatch(GEvt)  # s11 -G-> s211
  check a.currentHandler == s211
  a.dispatch(IEvt)  # s211 -> s21 -> s2 -I [!foo]-> (foo = 1, stay in s211)
  check a.currentHandler == s211
  check a.foo == 1
  a.dispatch(IEvt)  # s2 I [!foo] false -> s -I [foo]-> (foo = 0, stay in s211)
  check a.currentHandler == s211
  check a.foo == 0
