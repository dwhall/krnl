## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL interface: message passing
##
## A message is variable-length data sent to exactly one actr.  The sender
## builds it once, in a block the kernel owns; after that only its 32-bit
## handle moves.  Ownership moves from sender to receiver with the handle.
##
## A receiver's `<actr>_intf` module sends each of its message types:
##
##   type LedMsg* = object
##     case kind*: LedMsgKind # the kind lives in the message's own bytes
##     of LedSetBlinkRate: rate*: uint16
##
##   proc sendMsgSetBlinkRate*(rate: uint16) =
##     var msg = allocMsg(LedMsg)
##     if msg.isEmpty: # out of message memory
##       return
##     msg[LedMsg] = LedMsg(kind: LedSetBlinkRate, rate: rate)
##     sendMsg(ledActrName, msg)
##
## The receiver takes the message in its EventHandler:
##
##   of SigSysMsgRcvd:
##     let msg = takeMsg(val)
##     case msg[LedMsg].kind
##     of LedSetBlinkRate: blinkRate = msg[LedMsg].rate
##
## The block returns to its pool when the receiver's handle goes out of scope,
## at the latest when the handler returns, so copy out anything needed later.
## A message that cannot be delivered is dropped; the sender is not told,
## but the kernel counts it (see krnl_intf/krnl_err).
##

import std/typetraits
import proj
import actr, signal, syscall
import ../krnl_impl/msgrouter

export ActrName, SigSysMsgRcvd, msgPoolMaxUsed

type
  ## A MsgHandle both names a message and owns it.  It only moves, so the
  ## compiler allows one owner at a time; dropping it frees the message.
  MsgHandle* = object
    raw: uint32 # [pool | block | generation]; 0 owns nothing

proc `=destroy`*(msg: MsgHandle) =
  if msg.raw != 0:
    syscallFreeMsg(msg.raw)

proc `=wasMoved`*(msg: var MsgHandle) =
  msg.raw = 0

proc `=copy`*(dst: var MsgHandle, src: MsgHandle) {.error.}
proc `=dup`*(src: MsgHandle): MsgHandle {.error.}

proc allocMsg*(T: typedesc): MsgHandle =
  ## Gets a block big enough for a T from the kernel.
  ## The handle is empty if no block is free: check `isEmpty` before using it.
  ## Its contents are undefined until the sender assigns a whole T.
  static:
    assert supportsCopyMem(T), "a message is plain data: no ref, seq or string"
    assert sizeof(T) <= maxMsgSz, "no message pool has blocks this big"
    assert alignof(T) <= msgAlign
  MsgHandle(raw: syscallAllocMsg(sizeof(T)))

func isEmpty*(msg: MsgHandle): bool =
  ## True if the handle owns no message, such as when `allocMsg` found no free block
  msg.raw == 0

proc `[]`*[T](msg: MsgHandle, _: typedesc[T]): var T =
  ## The message, in place in its block, as a T.
  ## The handle MUST NOT be empty: builds without assertions don't check.
  cast[ptr T](msgAddr(msg.raw))[]

proc sendMsg*(dst: ActrName, msg: sink MsgHandle) =
  ## Sends the message to the actr named `dst`; the kernel takes ownership.
  syscallPostMsg(dst, msg.raw)
  wasMoved(msg)

proc takeMsg*(val: EventValue): MsgHandle =
  ## Takes ownership of the message that came with SigSysMsgRcvd.
  ## Call it once per message.
  MsgHandle(raw: val.uint32)
