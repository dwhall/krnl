## Copyright 2026 Dean Hall See LICENSE for details

import unittest2
import event

# module under test:
include ../src/krnl_impl/actr # not krnl_intf/actr

test "SHOULD be able to declare an Actr":
  check compiles (var a: Actr)

test "SHOULD be able to init an Actr":
  var a: Actr
  check compiles a.initActr("app.test.a", 8, 3.ActrPriority, nil)

test "SHOULD be able to set the interrupt number field":
  var a: Actr
  a.initActr("app.test.a", 3, 5.ActrPriority, nil)
  a.irqNmbr = 42
  check a.irqNmbr == 42

test "SHOULD be able to get the priority":
  var a: Actr
  a.initActr("app.test.a", 3, 6.ActrPriority, nil)
  check a.priority.int == 6

test "SHOULD be able to add an event":
  let s = Sig("a.b.c", 123)
  var a: Actr
  a.initActr("app.test.a", 3, 5.ActrPriority, nil)
  a.addEvent(Event(sig: s, val: 880))
  a.addEvent(Event(sig: s, val: 881))
  a.addEvent(Event(sig: s, val: 882))
  let e = a.popEvent().evnt
  check e.val == 880

test "SHOULD be able to pop an event":
  let s = Sig("a.b.c", 123)
  var a: Actr
  a.initActr("app.test.a", 3, 5.ActrPriority, nil)
  a.addEvent(Event(sig: s, val: 990))
  a.addEvent(Event(sig: s, val: 991))
  a.addEvent(Event(sig: s, val: 992))
  discard a.popEvent()
  let e = a.popEvent().evnt
  check e.val == 991

test "popEvent SHOULD pop the oldest event":
  let s = Sig("a.b.c", 123)
  var a: Actr
  a.initActr("app.test.a", 3, 5.ActrPriority, nil)
  a.addEvent(Event(sig: s, val: 770))
  a.addEvent(Event(sig: s, val: 771))
  check a.popEvent().evnt.val == 770

test "popEvent SHOULD report whether more events remain":
  let s = Sig("a.b.c", 123)
  var a: Actr
  a.initActr("app.test.a", 3, 5.ActrPriority, nil)
  a.addEvent(Event(sig: s, val: 1))
  a.addEvent(Event(sig: s, val: 2))
  check a.popEvent().moreEvents
  check not a.popEvent().moreEvents

test "every event posted before dispatch SHOULD be dispatched (issue #1)":
  # Models the NVIC: an IRQ's pending flag is one bit, so several posts
  # before dispatch pend it once, and dispatchIsr's entry clears it.
  # Dispatch pends again only when popEvent reports more remain.
  let s = Sig("a.b.c", 123)
  var a: Actr
  a.initActr("app.test.a", 4, 5.ActrPriority, nil)
  var pending = false
  for v in 1'u32 .. 3'u32:
    a.addEvent(Event(sig: s, val: v)) # postEvent
    pending = true
  var handled: seq[uint32]
  while pending:
    pending = false # exception entry clears the pending bit
    let (evnt, more) = a.popEvent()
    if more:
      pending = true # dispatchIsrBody re-pends the IRQ
    handled.add evnt.val
  check handled == @[1'u32, 2, 3]

test "initActr SHOULD name the Actr by hashing its dotted name":
  var a: Actr
  a.initActr("app.led.led", 3, 5.ActrPriority, nil)
  check a.name == ActrName(NS32"app.led.led".uint32)
  check a.name != NoActrName

test "initActr SHOULD require three dotted names":
  var a: Actr
  check not compiles(a.initActr("app.led", 3, 5.ActrPriority, nil))
