## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL message router: message memory
##
## Messages live in kernel-owned pools of fixed-size blocks, not on the heap.
## The project sets the pools with `proj.msgPoolCnfg()`, smallest blocks first.
## A message is named by a 32-bit handle:
##
##   [pool:4 | block:12 | generation:16]
##
## Each block has a generation that increments every time the block is freed,
## so a handle to an earlier occupant of the block no longer matches.
## The generation is never 0, so the handle value 0 names no message.
##
## Allocating and freeing are privileged: they run only inside syscalls and
## the dispatcher.  Resolving a handle to its block's address and reading the
## counters are plain reads, so unprivileged code may call them.
##

import proj
import ../krnl_intf/effects

const
  poolCnfg = proj.msgPoolCnfg()
  poolCnt = poolCnfg.len
  msgAlign* = 8 ## Every block starts on this boundary

static:
  # A handle travels to its receiver as an EventValue
  assert sizeof(EventValue) == sizeof(uint32)
  assert poolCnt in 1 .. 16, "a handle has 4 bits for the pool"
  for i, pool in poolCnfg:
    assert pool.blockCnt in 1 .. 4096, "a handle has 12 bits for the block"
    assert pool.blockSz mod msgAlign == 0, "blockSz must be a multiple of msgAlign"
    if i > 0:
      assert pool.blockSz > poolCnfg[i - 1].blockSz, "order pools by blockSz"

const maxMsgSz* = poolCnfg[^1].blockSz ## The largest message that fits a block

type
  ## Kinds of error that drop a message.  Each has a counter (see msgErrCnt).
  MsgErr* = enum
    MsgErrNoReceiver ## no actr is registered under the receiver's name
    MsgErrStaleHandle ## the handle's generation does not match its block

  BlockState = object
    gen: uint16 # increments every time the block is freed
    inUse: bool

  PoolLayout = object
    firstBlock: array[poolCnt, int] # each pool's first entry in the block tables
    firstByte: array[poolCnt, int] # each pool's first byte in msgMem
    blockTotal, byteTotal: int

func poolLayout(): PoolLayout {.compileTime.} =
  ## Places every pool, one after another, in shared block tables and memory
  for i, pool in poolCnfg:
    result.firstBlock[i] = result.blockTotal
    result.firstByte[i] = result.byteTotal
    result.blockTotal += pool.blockCnt
    result.byteTotal += pool.blockCnt * pool.blockSz

const layout = poolLayout()

var
  msgMem {.align: msgAlign.}: array[layout.byteTotal, byte]
  blocks: array[layout.blockTotal, BlockState]
  # Each pool's free block numbers form a stack in the pool's range of entries
  freeStack: array[layout.blockTotal, uint16]
  freeCnt: array[poolCnt, int]
  maxUsed: array[poolCnt, int] # high-water mark of blocks in use
  errCnts: array[MsgErr, uint32]

func poolOf(handle: uint32): int =
  int(handle shr 28)

func blockOf(handle: uint32): int =
  int((handle shr 16) and 0xFFF)

func genOf(handle: uint32): uint16 =
  uint16(handle and 0xFFFF)

func toHandle(pool, blk: int, gen: uint16): uint32 =
  (pool.uint32 shl 28) or (blk.uint32 shl 16) or gen.uint32

func entry(pool, nmbr: int): int =
  ## Where a pool's `nmbr`th entry sits in the tables shared by every pool
  layout.firstBlock[pool] + nmbr

func nextGen(gen: uint16): uint16 =
  ## Skips 0 when the generation wraps, so no handle is ever 0
  if gen == high(uint16): 1'u16 else: gen + 1

proc initMsgPools*() {.tags: [PrivilegedModeEffect].} =
  ## Marks every block free.  Called by initKrnl, before any actr runs.
  for pool in 0 ..< poolCnt:
    let blockCnt = poolCnfg[pool].blockCnt
    for blk in 0 ..< blockCnt:
      # Stacked in reverse, so a pool hands out block 0 first
      freeStack[entry(pool, blk)] = uint16(blockCnt - 1 - blk)
    freeCnt[pool] = blockCnt
    maxUsed[pool] = 0
  for state in blocks.mitems:
    state = BlockState(gen: 1)
  for cnt in errCnts.mitems:
    cnt = 0

proc isLive*(handle: uint32): bool =
  ## True if `handle` names a block that is in use by the message it was issued for
  let pool = poolOf(handle)
  if pool >= poolCnt or blockOf(handle) >= poolCnfg[pool].blockCnt:
    return false
  let state = blocks[entry(pool, blockOf(handle))]
  state.inUse and state.gen == genOf(handle)

proc msgAddr*(handle: uint32): pointer =
  ## The address of the block that `handle` names
  assert isLive(handle), "stale message handle"
  let pool = poolOf(handle)
  addr msgMem[layout.firstByte[pool] + blockOf(handle) * poolCnfg[pool].blockSz]

proc panicNoBlock() {.noreturn.} =
  ## Running out of blocks is a sizing error: adjust proj.msgPoolCnfg().
  if outOfMemHook != nil:
    outOfMemHook()
  raiseAssert "KRNL has no message block to fit the message"

proc allocMsg*(msgSz: int): uint32 {.tags: [PrivilegedModeEffect].} =
  ## Takes a block from the smallest pool whose blocks hold `msgSz` bytes
  ## and returns the handle that names it.
  for pool in 0 ..< poolCnt:
    if poolCnfg[pool].blockSz >= msgSz:
      if freeCnt[pool] == 0:
        panicNoBlock()
      dec freeCnt[pool]
      maxUsed[pool] = max(maxUsed[pool], poolCnfg[pool].blockCnt - freeCnt[pool])
      let blk = freeStack[entry(pool, freeCnt[pool])].int
      blocks[entry(pool, blk)].inUse = true
      return toHandle(pool, blk, blocks[entry(pool, blk)].gen)
  panicNoBlock() # no pool has blocks this big

proc recordMsgErr*(err: MsgErr) {.tags: [PrivilegedModeEffect].} =
  inc errCnts[err]

proc freeMsg*(handle: uint32) {.tags: [PrivilegedModeEffect].} =
  ## Returns the block to its pool and bumps its generation, so every
  ## handle issued for it so far is stale.  A stale handle frees nothing.
  if not isLive(handle):
    recordMsgErr(MsgErrStaleHandle)
    return
  let
    pool = poolOf(handle)
    blk = blockOf(handle)
  blocks[entry(pool, blk)] = BlockState(gen: nextGen(genOf(handle)), inUse: false)
  freeStack[entry(pool, freeCnt[pool])] = blk.uint16
  inc freeCnt[pool]

proc msgErrCnt*(err: MsgErr): uint32 =
  ## How many messages were dropped for `err` since boot
  errCnts[err]

proc msgPoolMaxUsed*(pool: int): int =
  ## The most blocks of `pool` that were ever in use at once
  maxUsed[pool]
