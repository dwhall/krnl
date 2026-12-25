## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL Signal

import std/[hashes, strutils]
import ../krnl_intf/namespace

type
  ## A Signal is a value that discriminates an Event.
  Signal* = distinct uint32

  SignalKind* = enum
    SigShort = 0 # 23-bit signal identity, 8-bit enumerator
    SigLong = 1 # 21-bit signal identity, 10-bit enumerator

  SigSeries* = object
    nsHash*: NamespaceHash32
    maxSig*: uint32
    kind*: SignalKind = SigShort

const
  # Bit 31 of a Signal holds its SignalKind; the kind splits bits 30..0
  # into the namespace identity and the ordinal.
  shortIdentMask = 0x7FFF_FF00'u32 # 23-bit identity
  shortOrdMask = 0xFF'u32 # 8-bit ordinal
  longIdentMask = 0x7FFF_FC00'u32 # 21-bit identity
  longOrdMask = 0x3FF'u32 # 10-bit ordinal

proc `==`*(a, b: Signal): bool {.borrow.}
proc hash*(sig: Signal): Hash {.borrow.}

func Sig*(
    dottedNames: static string,
    sigOrd: static uint32,
    kind: static SignalKind = SigShort,
): Signal {.compileTime.} =
  ## Composes a signal from the dotted namespace (case insensitive) and signal enum.
  when kind == SigShort:
    const
      sigIdentMask = shortIdentMask
      sigOrdMask = shortOrdMask
  else:
    const
      sigIdentMask = longIdentMask
      sigOrdMask = longOrdMask
  assert sigOrd <= sigOrdMask, "sigOrd exceeds bitfield limit"
  assert dottedNames.count('.') == 2
  const
    nsHash = NS32(dottedNames)
    sigIdent =
      (kind.uint32 shl 31) or (nsHash.uint32 and sigIdentMask) or (
        sigOrd and sigOrdMask
      )
  Signal(sigIdent)

func Sig*(
    dottedNames: static string, sigOrd: uint32, kind: SignalKind = SigShort
): Signal =
  ## Composes a signal from the dotted namespace (case insensitive) and signal enum.
  # NOTE: sigOrd is not static
  let
    sigIdentMask = if kind == SigShort: shortIdentMask else: longIdentMask
    sigOrdMask = if kind == SigShort: shortOrdMask else: longOrdMask
  assert sigOrd <= sigOrdMask, "sigOrd exceeds bitfield limit"
  assert dottedNames.count('.') == 2
  const nsHash = NS32(dottedNames)
  let sigIdent =
    (kind.uint32 shl 31) or (nsHash.uint32 and sigIdentMask) or (sigOrd and sigOrdMask)
  Signal(sigIdent)

const
  ## System signals
  nsSysKrnlSig = "sys.krnl.sig"
  ## The Awsm framework triggers a StateHandler with these
  ## directly to traverse nested states; they are never published through the krnl.
  ## The exceptions: the krnl posts SigSysInit once to every actr when the
  ## system starts (see mainKrnl); an Awsm's `dispatch` turns it into `init`.
  ## The krnl posts SigSysMsgRcvd to deliver a message; the event's value
  ## is the message's handle (see krnl_intf/msgrouter).
  ## The krnl posts SigSysDataUpdated to a data item's subscribers when a publish
  ## changes the item; the event's value is the item's name
  ## (see krnl_intf/dataplane).
  SigSysEmpty* = Sig(nsSysKrnlSig, 0)
  SigSysEntry* = Sig(nsSysKrnlSig, 1)
  SigSysExit* = Sig(nsSysKrnlSig, 2)
  SigSysInit* = Sig(nsSysKrnlSig, 3)
  SigSysMsgRcvd* = Sig(nsSysKrnlSig, 4)
  SigSysDataUpdated* = Sig(nsSysKrnlSig, 5)

func isSysSig*(sig: Signal): bool =
  ## Returns true if `sig` is in the system signal namespace, of either 
  ## SignalKind and any ordinal.
  const nsHash = NS32(nsSysKrnlSig).uint32
  let identMask =
    if SignalKind(sig.uint32 shr 31) == SigShort: shortIdentMask else: longIdentMask
  (sig.uint32 and identMask) == (nsHash and identMask)

# TODO: await clarification on (dottednames, sig) vs (nsHash, sig)
# converter toSignal*(sigTuple: SigSeries): Signal =
#   ## Converts a SigSeries to a Signal
#   Sig(sigTuple.nsHash.uint32 or sigTuple.sig)
