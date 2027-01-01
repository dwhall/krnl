## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL errors
##
## The kernel does not report an error to the code that caused it.  It counts
## each kind of error since boot so a monitor can read the counts later.
##
## Only the kernel records errors, inside syscalls and the dispatcher.
## Reading a count is reserved for debugging for now.
##

type
  ## Kinds of error the kernel counts.  Each has a counter (see krnlErrCnt).
  ## Each is named Err<Topic><Detail>, e.g. ErrMsgStaleHandle.
  KrnlErr* = enum
    ErrEventQueueEmpty ## attempt to pop an actr's event queue when it is empty
    ErrEventQueueFull ## attempt to add an event to an actr's event queue when it is full
    ErrMsgNoReceiver ## no actr is registered under a message's receiver name
    ErrMsgStaleHandle ## a message handle's generation does not match its block
    ErrMsgPanicNoBlock ## no message pool has blocks big enough for the message
    ErrDataDupName
      ## a data item was registered under a name that already has a publisher
    ErrDataBadHandle ## a publish named no registered data item
    ErrDataSzMismatch ## a data item was used with a type of a different size
    ErrDataPanicNoRoom ## the data pool has no room for another item's value or record

var errCnts: array[KrnlErr, uint32]

proc initKrnlErrs*() =
  ## Zeroes every counter.  Called by initKrnl, before any actr runs.
  for cnt in errCnts.mitems:
    cnt = 0

proc recordKrnlErr*(err: KrnlErr) =
  inc errCnts[err]

proc krnlErrCnt*(err: KrnlErr): uint32 =
  ## How many times `err` happened since boot
  errCnts[err]
