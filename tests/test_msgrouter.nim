## Copyright 2026 Dean Hall See LICENSE for details

import unittest2

# module under test:
include ../src/krnl_impl/msgrouter # not krnl_intf/msgrouter

# The stub proj has two pools: 3 blocks of 8 bytes, 2 blocks of 32 bytes

test "a handle SHOULD pack and unpack its pool, block and generation":
  let handle = toHandle(1, 4095, 0xBEEF)
  check poolOf(handle) == 1
  check blockOf(handle) == 4095
  check genOf(handle) == 0xBEEF

test "allocMsgBlock SHOULD return a live, non-zero handle":
  initMsgPools()
  let handle = allocMsgBlock(4)
  check handle != 0
  check isLive(handle)

test "allocMsgBlock SHOULD take from the smallest pool that fits":
  initMsgPools()
  check poolOf(allocMsgBlock(1)) == 0
  check poolOf(allocMsgBlock(8)) == 0
  check poolOf(allocMsgBlock(9)) == 1
  check poolOf(allocMsgBlock(32)) == 1

test "blocks SHOULD be distinct, aligned and inside message memory":
  initMsgPools()
  let
    a = cast[uint](msgAddr(allocMsgBlock(8)))
    b = cast[uint](msgAddr(allocMsgBlock(8)))
    c = cast[uint](msgAddr(allocMsgBlock(32)))
    memFirst = cast[uint](addr msgMem[0])
  check a != b and b != c
  for blockAddr in [a, b, c]:
    check blockAddr mod msgAlign == 0
    check blockAddr >= memFirst
  check c + 32 <= memFirst + msgMem.len.uint

test "freeMsg SHOULD make the handle stale":
  initMsgPools()
  let handle = allocMsgBlock(8)
  freeMsg(handle)
  check not isLive(handle)

test "a reused block SHOULD get a new handle (ABA)":
  initMsgPools()
  let first = allocMsgBlock(8)
  freeMsg(first)
  let second = allocMsgBlock(8)
  check blockOf(second) == blockOf(first) # the same block, reused
  check second != first
  check isLive(second)
  check not isLive(first)

test "freeing a stale handle SHOULD count an error and leave the block alone":
  initKrnlErrs()
  initMsgPools()
  let first = allocMsgBlock(8)
  freeMsg(first)
  let second = allocMsgBlock(8)
  freeMsg(first) # stale: the block now belongs to second
  check krnlErrCnt(ErrMsgStaleHandle) == 1
  check isLive(second)
  check freeCnt[0] == 2

test "a forged handle SHOULD NOT be live":
  initMsgPools()
  check not isLive(0) # 0 names no message
  check not isLive(toHandle(15, 0, 1)) # no such pool
  check not isLive(toHandle(0, 3, 1)) # no such block
  check not isLive(toHandle(0, 0, 1)) # not allocated

test "the generation SHOULD skip 0 when it wraps":
  check nextGen(1) == 2
  check nextGen(high(uint16)) == 1

test "an empty pool SHOULD call the out-of-memory hook and return no handle":
  var hookCalled {.global.} = false
  proc onOutOfMem() =
    hookCalled = true
  outOfMemHook = onOutOfMem
  initKrnlErrs()
  initMsgPools()
  let first = allocMsgBlock(32)
  discard allocMsgBlock(32)
  check allocMsgBlock(32) == 0 # does not fall back to another pool
  check hookCalled
  outOfMemHook = nil
  check krnlErrCnt(ErrMsgPanicNoBlock) == 1
  check freeCnt == [3, 0]
  freeMsg(first) # the pool recovers once a block is freed
  check isLive(allocMsgBlock(32))

test "a message too big for every pool SHOULD return no handle":
  initKrnlErrs()
  initMsgPools()
  check allocMsgBlock(maxMsgSz + 1) == 0
  check krnlErrCnt(ErrMsgPanicNoBlock) == 1
  check freeCnt == [3, 2]

test "each pool SHOULD record its high-water mark":
  initMsgPools()
  let a = allocMsgBlock(8)
  let b = allocMsgBlock(8)
  freeMsg(a)
  freeMsg(b)
  discard allocMsgBlock(8)
  check msgPoolMaxUsed(0) == 2
  check msgPoolMaxUsed(1) == 0
