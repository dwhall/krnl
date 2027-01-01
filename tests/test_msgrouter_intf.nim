## Copyright 2026 Dean Hall See LICENSE for details

import unittest2
import actr, effects, namespace, proj
import ../src/krnl_impl/msgrouter
from ../src/krnl_impl/actr as actrImpl import name # not exported by the intf

# module under test:
include ../src/krnl_intf/msgrouter # to reach MsgHandle.raw

# Off target a syscall does nothing, so these tests build handles from
# krnl_impl/msgrouter directly and check the rest at compile time.

type
  LedMsg = object
    case
    of LedSetBlinkRate:
      rate: uint16
    of LedSetColor:
      rgb: array[3, uint8]

# The name initActr gives the LED actr; see the last test
const ledActrName = ActrName(NS32"app.led.led".uint32)

proc sendMsgSetBlinkRate(rate: uint16) =
  ## A function in the LED actr's _intf module
  var msg = allocMsg(LedMsg)
  if msg.isEmpty:
    return
  msg[LedMsg] = LedSetBlinkRate(rate: rate)
  sendMsg(ledActrName, msg)

var blinkRate: uint16

proc ledHandler(
    self: var Actr, sig: Signal, val: EventValue
): HandlerReturn {.forbids: [PrivilegedModeEffect].} =
  ## The LED actr's EventHandler
  if sig == SigSysMsgRcvd:
    let msg = takeMsg(val)
    case msg[LedMsg]
    of LedSetBlinkRate(rate):
      blinkRate = rate
    of LedSetColor(rgb):
      discard
    RetHandled
  else:
    RetUnhandled

test "a sender and a receiver SHOULD compile":
  var led: Actr
  check compiles(sendMsgSetBlinkRate(5))
  check compiles(led.initActr("app.led.led", 4, 1.ActrPriority, ledHandler))

test "allocMsg SHOULD reject a message that is not plain data":
  check not compiles(allocMsg(seq[int]))
  check not compiles(allocMsg(string))
  check not compiles(allocMsg(ref LedMsg))

test "allocMsg SHOULD reject a message too big for every pool":
  check compiles(allocMsg(array[maxMsgSz, byte]))
  check not compiles(allocMsg(array[maxMsgSz + 1, byte]))

test "a message SHOULD be built and read in place in its block":
  initMsgPools()
  var msg = MsgHandle(raw: allocMsgBlock(sizeof(LedMsg)))
  msg[LedMsg] = LedSetColor(rgb: [1'u8, 2, 3])
  case msg[LedMsg]
  of LedSetColor(rgb):
    check rgb == [1'u8, 2, 3]
    rgb[0] = 9
  else:
    discard
  let m = cast[ptr LedMsg](msgAddr(msg.raw))
  case m[]
  of LedSetColor(rgb):
    check rgb[0] == 9
  else:
    discard

test "isEmpty SHOULD be true only for a handle that owns no message":
  initMsgPools()
  for i in 1 .. 2:
    check not MsgHandle(raw: allocMsgBlock(32)).isEmpty
  check MsgHandle(raw: allocMsgBlock(32)).isEmpty # the pool is used up

test "takeMsg SHOULD own the handle that came as the event's value":
  let msg = takeMsg(EventValue(0x1234_5678))
  check msg.raw == 0x1234_5678

test "a moved-from MsgHandle SHOULD own nothing":
  var a = takeMsg(EventValue(7))
  let b = move a
  check a.raw == 0
  check b.raw == 7

test "the sender SHOULD name the receiver as initActr does":
  var led: Actr
  led.initActr("app.led.led", 4, 1.ActrPriority, ledHandler)
  check led.name == ledActrName
