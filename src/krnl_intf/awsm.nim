## Copyright 2025 Dean Hall
##
## awsm: active objects with state machines.
## an event-driven framework for real-time concurrency in embedded systems
##
## Reference: https://www.state-machine.com/active-object
##

## The Signal is an ordinal value that discriminates an Event.
## Its size is defined at compile-time, defaulting to 8-bit signed.
when defined(sig16):
  type Signal* = int16
elif defined(sig32):
  type Signal* = int32
else:
  type Signal* = int8

## The Value is an optional, arbitrary value that accompanies a signal.
## Its size is defined at compile-time, defaulting to 32-bit signed.
when defined(val64):
  type Value* = int64
elif defined(val16):
  type Value* = int16
else:
  type Value* = int32

type
  ## An Awsm is an Active object With a State Machine that acts on
  ## events serialized in its event queue.  It can also spawn child Awsms.
  Awsm* = ref object of RootObj
    currentHandler: EventHandler
    evtQueue: seq[Event]
    children: seq[Awsm]

  ## Events are the fundamental and primary communication between Awsms.
  ## Events are posted from one Awsm to a child Awsm,
  ## or published so that every Awsm might receive the Event.
  Event* = object
    sig*: Signal
    val*: Value

  ## An Awsm has at least one EventHandler, which may optionally transition
  ## to another EventHandler in response to an Event; forming a state machine.
  ##
  ## Every handler takes the base Awsm type.  A handler for an Awsm subtype
  ## converts it (without a cast) to reach the subtype's fields,
  ## using declareSelf:
  ##
  ##   proc s1(base: Awsm, evt: Event): HandlerReturn =
  ##     declareSelf(base, MyAwsm)
  ##
  ## The conversion is checked at runtime: giving a handler the wrong subtype
  ## raises ObjectConversionDefect (unless checks are off, e.g. -d:danger).
  EventHandler* = proc(self: Awsm, event: Event): HandlerReturn {.nimcall.}

  ## Every EventHandler returns a HandlerReturn code to indicate
  ## how the event was processed.
  HandlerReturn* = enum
    RetSuper
    #RetSuperSub
    RetUnhandled
    RetHandled
    RetIgnored
    RetEntry
    RetExit
    #RetNull
    RetTransitioned
    #RetTransInit
    #RetTransEp
    #RetTransHist
    #RetTransXp

  ## There are three categories of signals meant for different use cases.
  ## Private signals are posted to self and children only; they cannot be published.
  ## System signals are for use by the Awsm framework.
  ## Public signals are used for inter-Awsm communication via publishing,
  ## but may also be posted to self and children.
  PrvSignal* = Signal.low .. -1.Signal
  SysSignal = 0.Signal .. 3.Signal
  PubSignal* = SysSignal.high + 1.Signal .. Signal.high

const
  ## The maximum nesting depth of event handlers (not counting top).
  ## Transition paths are fixed-size arrays of this length, so that
  ## no transition allocates heap memory.
  ## Override at compile time, e.g. -d:MaxHandlerNestDepth=8
  MaxHandlerNestDepth {.intdefine.} = 6

  ## SysSignals are used internally by the Awsm framework
  ## for hierarchical traversal of nested event handlers
  Empty = 0.SysSignal
  Entry = 1.SysSignal
  Exit = 2.SysSignal
  Init = 3.SysSignal
  ## System signals
  EmptySig* = Empty.Signal
  EntrySig* = Entry.Signal
  ExitSig* = Exit.Signal
  InitSig* = Init.Signal
  ## System events (index via system signals) are declared constants
  ## as an optimization to avoid repeated construction of often-used events
  SystemEvt = [
    Event(sig: EmptySig, val: default(Value)),
    Event(sig: EntrySig, val: default(Value)),
    Event(sig: ExitSig, val: default(Value)),
    Event(sig: InitSig, val: default(Value)),
  ]

type
  HandlerPath = object
    ## A fixed-capacity path of handlers through the state hierarchy
    items: array[MaxHandlerNestDepth, EventHandler]
    len: int

func add(path: var HandlerPath, handler: EventHandler) =
  doAssert path.len < MaxHandlerNestDepth,
    "State nesting is deeper than MaxHandlerNestDepth"
  path.items[path.len] = handler
  inc path.len

func contains(path: HandlerPath, handler: EventHandler): bool =
  for i in 0 ..< path.len:
    if path.items[i] == handler:
      return true

func `[]`(path: HandlerPath, i: int): EventHandler =
  assert i < path.len
  path.items[i]

func high(path: HandlerPath): int = path.len - 1

when not defined(release):
  func `$`*(s: EventHandler): string =
    ## Emits the handler's address as a string to help debugging
    result = s.repr

func currentHandler*(self: Awsm): EventHandler {.inline.} =
  ## The Awsm's current state (read-only outside this module)
  self.currentHandler

proc setHandler(self: Awsm, handler: EventHandler) {.inline.} =
  ## Private setter used by the exported templates
  self.currentHandler = handler

proc initAwsm*(self: Awsm, initial: EventHandler) =
  ## Sets the initial handler.  Call init() to take the initial transition.
  self.currentHandler = initial

func postEvent*(self: Awsm, evt: Event) {.inline.} =
  ## Post an event to the Awsm's queue
  self.evtQueue.add(evt)

proc top*(self: Awsm, evt: Event): HandlerReturn {.nimcall.} =
  ## The top handler ignores all events
  discard self
  discard evt
  RetIgnored

template returnTransitioned*(self: Awsm, nextHandler: EventHandler) =
  ## Sets the transition target and returns "RetTransitioned" from the handler
  setHandler(self, nextHandler)
  return RetTransitioned

template returnSuper*(self: Awsm, superHandler: EventHandler) =
  ## Sets the superstate and returns "RetSuper" from the handler
  setHandler(self, superHandler)
  return RetSuper

template declareSelf*(base: Awsm, T: typedesc) =
  ## Declares `self`, the handler's Awsm converted to its subtype T.
  ## The conversion is checked unless object checks are off (e.g. -d:danger).
  ## `self` is a cursor (it does not own the object, which the dispatcher
  ## keeps alive), so there is no reference counting on each handler call.
  let self {.inject, cursor.} = T(base)

template trig(self: Awsm, state: EventHandler, sig: SysSignal): HandlerReturn =
  ## Triggers an event with the given system signal
  state(self, SystemEvt[sig.Signal])

template enter*(self: Awsm, state: EventHandler): HandlerReturn =
  ## Triggers entry action in an Awsm
  trig(self, state, Entry)

template exit*(self: Awsm, state: EventHandler): HandlerReturn =
  ## Triggers exit action in an Awsm
  trig(self, state, Exit)

####

proc followInitialTransitions(self: Awsm, source: EventHandler): EventHandler =
  ## Follows an initial transition chain if it exists.
  ## Returns the final target state after all initial transitions
  result = source
  if RetTransitioned == self.trig(source, Init):
    var path: HandlerPath
    # Build path from initial transition target, up to source
    path.add(self.currentHandler) # initial transition target
    discard trig(self, self.currentHandler, Empty)
    while self.currentHandler != source:
      # top is its own superstate; reaching it means the walk would never end
      doAssert self.currentHandler != top,
        "Initial transition target is not a substate of its source state"
      path.add(self.currentHandler)
      discard trig(self, self.currentHandler, Empty)
    # Restore the initial transition target
    self.currentHandler = path[0]
    # Enter the states in the reverse order of the path (downward to target)
    for i in countdown(path.high, 0):
      discard enter(self, path[i])
    # Recursively follow any further initial transitions
    result = followInitialTransitions(self, path[0])

proc init*(self: Awsm) =
  ## Execute the top-most and all subsequent initial transitions
  # Call the initial handler outside of assert so it runs even when
  # assertions are disabled (e.g. -d:danger)
  let status = self.currentHandler(self, SystemEvt[InitSig])
  assert status == RetTransitioned
  let target = self.currentHandler

  # Enter the states from just below top, down to the initial target
  var path: HandlerPath
  var state = target
  while state != top:
    path.add(state)
    discard trig(self, state, Empty)
    state = self.currentHandler
  for i in countdown(path.high, 0):
    discard enter(self, path[i])

  self.currentHandler = followInitialTransitions(self, target)

proc findLCA(self: Awsm, source, target: EventHandler): EventHandler =
  ## Find the Least Common Ancestor of source and target
  var targetPath: HandlerPath

  # Build path from target (inclusive) up to (not including) top, so that
  # a target which is an ancestor of source is found as the LCA
  # (and is not exited/re-entered)
  var state = target
  while state != top:
    targetPath.add(state)
    discard trig(self, state, Empty)
    state = self.currentHandler

  # Walk from source (inclusive) toward top; the first state that is
  # also in target's path is the LCA
  state = source
  while state != top:
    if state in targetPath:
      return state
    discard trig(self, state, Empty)
    state = self.currentHandler

  # No common ancestor below top
  return top

proc executeTransition(self: Awsm, source, target: EventHandler) =
  ## Execute the complete transition from source to target

  # Special case: transition to self (exit, re-enter, follow initial transition)
  if source == target:
    discard exit(self, source)
    discard enter(self, target)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # Special case: transition to superstate (superstate is not exited or entered)
  discard trig(self, source, Empty)
  if self.currentHandler == target:
    discard exit(self, source)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # Special case: transition to direct substate
  discard trig(self, target, Empty)
  if self.currentHandler == source:
    discard enter(self, target)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # General case: transition through LCA
  let lca = findLCA(self, source, target)

  # Exit from source up to (not including) LCA
  var current = source
  while current != lca:
    discard trig(self, current, Exit)
    discard trig(self, current, Empty)
    current = self.currentHandler

  # Build entry path in reverse (from target up to LCA)
  var entryPath: HandlerPath
  var state = target
  while state != lca:
    entryPath.add(state)
    discard trig(self, state, Empty)
    state = self.currentHandler

  # Enter from LCA down to target
  for i in countdown(entryPath.high, 0):
    discard enter(self, entryPath[i])

  # We may have trainsitioned to a state with an initial transition
  self.currentHandler = followInitialTransitions(self, target)

proc dispatch*(self: Awsm, evt: Event) =
  ## Process the event through the Awsm's handler
  let startState = self.currentHandler

  # Trace event upward
  var source = self.currentHandler
  var status = source(self, evt)
  while true:
    # An unhandled event (e.g. a guard evaluated false) continues upward
    # to the superstate, like an event the handler did not mention
    if status == RetUnhandled:
      status = trig(self, source, Empty)
    if status != RetSuper:
      break
    source = self.currentHandler
    status = source(self, evt)

  # Exit early if no transition
  if status != RetTransitioned:
    self.currentHandler = startState
    return

  # Remember the target
  let target = self.currentHandler

  # Exit from starting state up to source state
  var state = startState
  while state != source:
    discard trig(self, state, Exit)
    discard trig(self, state, Empty)  # Get superstate
    state = self.currentHandler

  executeTransition(self, source, target)
