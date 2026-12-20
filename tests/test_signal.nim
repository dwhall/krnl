## Copyright 2026 Dean Hall See LICENSE for details

import unittest2

# module under test:
include signal

test "SHOULD be able to create a signal":
  check compiles Sig("one.two.three", 42)

test "dotted signal source SHOULD be able to create a signal":
  check Sig("one.two.three", 42) is Signal

test "too many dots SHOULD not compile":
  check not compiles Sig("one.two.three.four", 64)

test "too few dots SHOULD not compile":
  check not compiles Sig("three.four", 64)

test "string case SHOULD NOT affect the signal value":
  check Sig("one.two.three", 42) == Sig("ONE.TWO.THREE", 42)

test "sig argument SHOULD affect the signal value":
  check Sig("one.two.three", 6) != Sig("one.two.three", 7)

test "A Signal compare to a uint32 SHOULD NOT compile":
  check not compiles(Sig("one.two.three", 6) == 6'u32)

test "the system signals SHOULD be different from each other":
  check SigSysEmpty != SigSysEntry
  check SigSysEmpty != SigSysExit
  check SigSysEmpty != SigSysInit
  check SigSysEntry != SigSysExit
  check SigSysEntry != SigSysInit
  check SigSysExit != SigSysInit
  check SigSysInit != SigSysMsgRcvd

test "isSysSig SHOULD be true for the system signals of either kind":
  check isSysSig(SigSysEmpty)
  check isSysSig(SigSysEntry)
  check isSysSig(SigSysExit)
  check isSysSig(SigSysInit)
  check isSysSig(SigSysMsgRcvd)
  check isSysSig(Sig(nsSysKrnlSig, 255))
  check isSysSig(Sig(nsSysKrnlSig, 0, SigLong))
  check isSysSig(Sig(nsSysKrnlSig, 1023, SigLong))

test "isSysSig SHOULD be false for signals in other namespaces":
  check not isSysSig(Sig("one.two.three", 0))
  check not isSysSig(Sig("one.two.three", 0, SigLong))
  check not isSysSig(Sig("sys.krnl.awsm", 3))

test "A Signal SHOULD NOT be assignable to a uint32":
  check not compiles((let u: uint32 = Sig("one.two.three", 6)))
