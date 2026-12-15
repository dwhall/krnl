## Copyright 2025 Dean Hall See LICENSE for details
##
## KRNL interface: Awsm, an Actr With State Machine
##
## An Awsm is an Actr whose eventHandler is a dispatcher that runs each event
## through a hierarchical state machine.  Each state is a StateHandler;
## a StateHandler names its superstate and its transition targets.
## The state machine follows UML statechart transition semantics:
## nested states, entry and exit actions, initial transitions
## and guarded transitions.
##
## Reference: https://www.state-machine.com/active-object
##

import proj
import actr, effects, signal

# Re-export what initAwsm and every StateHandler need, so a module
# that implements an Awsm need only import awsm.
# All of signal: handlers compare Signals and match on the SigSys* constants.
export signal
export ActrPriority, EventValue, HandlerReturn, PrivilegedModeEffect

const
  ## The maximum nesting depth of state handlers (not counting top).
  ## Transition paths are fixed-size arrays of this length, so that
  ## no transition allocates heap memory.
  ## Override at compile time, e.g. -d:MaxHandlerNestDepth=8
  MaxHandlerNestDepth {.intdefine.} = 6

type
  ## An Awsm is an Actr With a State Machine.  Its Actr eventHandler is
  ## `dispatch`, which runs each event through the current state's handler
  ## and, as needed, its superstates' handlers.
  Awsm* = object of Actr
    currentHandler: StateHandler

  ## A StateHandler is one state of an Awsm's state machine.  It may
  ## transition to another StateHandler in response to a signal.
  ##
  ## Every StateHandler takes the base Awsm type.  A StateHandler for an
  ## Awsm subtype reaches the subtype's fields by converting `base` in place:
  ##
  ##   proc s1(base: var Awsm, sig: Signal, val: EventValue): HandlerReturn
  ##       {.forbids: [PrivilegedModeEffect].} =
  ##     MyAwsm(base).foo = 0
  ##
  ## Convert at each use; don't bind the conversion to a local: copying an
  ## Actr is prohibited, so `let`/`var x = MyAwsm(base)` does not compile.
  ## The conversion is checked at runtime: giving a handler the wrong subtype
  ## raises ObjectConversionDefect (unless object checks are off).
  ## Declare the `forbids` pragma on every StateHandler: a handler whose
  ## effects are not yet known (forward-declared, or one that names itself
  ## as a transition target) otherwise does not match this type.
  StateHandler* = proc(self: var Awsm, sig: Signal, val: EventValue): HandlerReturn {.
    nimcall, forbids: [PrivilegedModeEffect]
  .}

  HandlerPath = object ## A fixed-capacity path of handlers through the state hierarchy
    items: array[MaxHandlerNestDepth, StateHandler]
    len: int

func add(path: var HandlerPath, handler: StateHandler) =
  doAssert path.len < MaxHandlerNestDepth,
    "State nesting is deeper than MaxHandlerNestDepth"
  path.items[path.len] = handler
  inc path.len

func contains(path: HandlerPath, handler: StateHandler): bool =
  for i in 0 ..< path.len:
    if path.items[i] == handler:
      return true

func `[]`(path: HandlerPath, i: int): StateHandler =
  assert i < path.len
  path.items[i]

func high(path: HandlerPath): int =
  path.len - 1

when not defined(release):
  func `$`*(s: StateHandler): string =
    ## Emits the handler's address as a string to help debugging
    result = s.repr

func currentHandler*(self: Awsm): StateHandler {.inline.} =
  ## The Awsm's current state (read-only outside this module)
  self.currentHandler

proc setHandler(self: var Awsm, handler: StateHandler) {.inline.} =
  ## Private setter used by the exported templates
  self.currentHandler = handler

proc top*(
    self: var Awsm, sig: Signal, val: EventValue
): HandlerReturn {.nimcall, forbids: [PrivilegedModeEffect].} =
  ## The top handler ignores all events
  discard self
  discard sig
  discard val
  RetIgnored

template returnTransitioned*(self: var Awsm, nextHandler: StateHandler) =
  ## Sets the transition target and returns "RetTransitioned" from the handler
  setHandler(self, nextHandler)
  return RetTransitioned

template returnSuper*(self: var Awsm, superHandler: StateHandler) =
  ## Sets the superstate and returns "RetSuper" from the handler
  setHandler(self, superHandler)
  return RetSuper

template trig(self: var Awsm, state: StateHandler, sig: Signal): HandlerReturn =
  ## Triggers a state handler with the given system signal and no value
  state(self, sig, default(EventValue))

template enter*(self: var Awsm, state: StateHandler): HandlerReturn =
  ## Triggers entry action in an Awsm
  trig(self, state, SigSysEntry)

template exit*(self: var Awsm, state: StateHandler): HandlerReturn =
  ## Triggers exit action in an Awsm
  trig(self, state, SigSysExit)

####

proc followInitialTransitions(self: var Awsm, source: StateHandler): StateHandler =
  ## Follows an initial transition chain if it exists.
  ## Returns the final target state after all initial transitions
  result = source
  if RetTransitioned == self.trig(source, SigSysInit):
    var path: HandlerPath
    # Build path from initial transition target, up to source
    path.add(self.currentHandler) # initial transition target
    discard trig(self, self.currentHandler, SigSysEmpty)
    while self.currentHandler != source:
      # top is its own superstate; reaching it means the walk would never end
      doAssert self.currentHandler != top,
        "Initial transition target is not a substate of its source state"
      path.add(self.currentHandler)
      discard trig(self, self.currentHandler, SigSysEmpty)
    # Restore the initial transition target
    self.currentHandler = path[0]
    # Enter the states in the reverse order of the path (downward to target)
    for i in countdown(path.high, 0):
      discard enter(self, path[i])
    # Recursively follow any further initial transitions
    result = followInitialTransitions(self, path[0])

proc init*(self: var Awsm) =
  ## Execute the top-most and all subsequent initial transitions
  # Call the initial handler outside of assert so it runs even when
  # assertions are disabled (e.g. -d:danger)
  let status = trig(self, self.currentHandler, SigSysInit)
  assert status == RetTransitioned
  let target = self.currentHandler

  # Enter the states from just below top, down to the initial target
  var path: HandlerPath
  var state = target
  while state != top:
    path.add(state)
    discard trig(self, state, SigSysEmpty)
    state = self.currentHandler
  for i in countdown(path.high, 0):
    discard enter(self, path[i])

  self.currentHandler = followInitialTransitions(self, target)

proc findLCA(self: var Awsm, source, target: StateHandler): StateHandler =
  ## Find the Least Common Ancestor of source and target
  var targetPath: HandlerPath

  # Build path from target (inclusive) up to (not including) top, so that
  # a target which is an ancestor of source is found as the LCA
  # (and is not exited/re-entered)
  var state = target
  while state != top:
    targetPath.add(state)
    discard trig(self, state, SigSysEmpty)
    state = self.currentHandler

  # Walk from source (inclusive) toward top; the first state that is
  # also in target's path is the LCA
  state = source
  while state != top:
    if state in targetPath:
      return state
    discard trig(self, state, SigSysEmpty)
    state = self.currentHandler

  # No common ancestor below top
  return top

proc executeTransition(self: var Awsm, source, target: StateHandler) =
  ## Execute the complete transition from source to target

  # Special case: transition to self (exit, re-enter, follow initial transition)
  if source == target:
    discard exit(self, source)
    discard enter(self, target)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # Special case: transition to superstate (superstate is not exited or entered)
  discard trig(self, source, SigSysEmpty)
  if self.currentHandler == target:
    discard exit(self, source)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # Special case: transition to direct substate
  discard trig(self, target, SigSysEmpty)
  if self.currentHandler == source:
    discard enter(self, target)
    self.currentHandler = followInitialTransitions(self, target)
    return

  # General case: transition through LCA
  let lca = findLCA(self, source, target)

  # Exit from source up to (not including) LCA
  var current = source
  while current != lca:
    discard trig(self, current, SigSysExit)
    discard trig(self, current, SigSysEmpty)
    current = self.currentHandler

  # Build entry path in reverse (from target up to LCA)
  var entryPath: HandlerPath
  var state = target
  while state != lca:
    entryPath.add(state)
    discard trig(self, state, SigSysEmpty)
    state = self.currentHandler

  # Enter from LCA down to target
  for i in countdown(entryPath.high, 0):
    discard enter(self, entryPath[i])

  # We may have trainsitioned to a state with an initial transition
  self.currentHandler = followInitialTransitions(self, target)

proc dispatch*(
    self: var Awsm, sig: Signal, val: EventValue
): HandlerReturn {.nimcall, forbids: [PrivilegedModeEffect].} =
  ## Process the event through the Awsm's state handlers.
  ## This is the Awsm's Actr eventHandler, so the krnl calls it for each event.
  ## Returns RetTransitioned if the event caused a transition,
  ## else what the handling (or ignoring) state returned.
  ## SigSysInit from the krnl takes the topmost initial transition (see init),
  ## so the initial handler MUST ignore other events (returnSuper to top)
  ## and the Awsm MUST NOT be init'd before the krnl starts the actrs.
  if sig == SigSysInit:
    self.init()
    return RetTransitioned

  let startState = self.currentHandler

  # Trace event upward
  var source = self.currentHandler
  var status = source(self, sig, val)
  while true:
    # An unhandled event (e.g. a guard evaluated false) continues upward
    # to the superstate, like an event the handler did not mention
    if status == RetUnhandled:
      status = trig(self, source, SigSysEmpty)
    if status != RetSuper:
      break
    source = self.currentHandler
    status = source(self, sig, val)

  # Exit early if no transition
  if status != RetTransitioned:
    self.currentHandler = startState
    return status

  # Remember the target
  let target = self.currentHandler

  # Exit from starting state up to source state
  var state = startState
  while state != source:
    discard trig(self, state, SigSysExit)
    discard trig(self, state, SigSysEmpty) # Get superstate
    state = self.currentHandler

  executeTransition(self, source, target)
  RetTransitioned

proc initAwsm*(
    self: var Awsm, evntQueLen: int, priority: ActrPriority, initial: StateHandler
) =
  ## Initializes the Awsm's Actr part with `dispatch` as its eventHandler
  ## and sets the initial handler.  Call init() to take the initial transition.
  initActr(self, evntQueLen, priority, dispatch)
  self.currentHandler = initial

proc `=copy`(
  dst: var Awsm, src: Awsm
) {.error: "Copying an Awsm is prohibited because its address is given to krnl.".}
