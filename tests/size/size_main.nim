## Copyright 2026 Dean Hall See LICENSE for details
##
## A program for the `modsize` task to measure.  It is compiled, never run.
##
## Nim generates no code for a proc that nothing uses, so this uses each part
## of krnl's API.  Import every module in src/ here, and call what you add to
## the API, or its size will not be counted.

{.warning[UnusedImport]: off.}

import plat/[boot, debug_rtt, plat, reset, vectortable]
import plat/nrf52/[adc_nrf52, timer_nrf52]
import proj
import
  krnl_impl/[
    actr, actr_set, dataplane, krnl, krnl_err, msgrouter, ringque, signal_registry,
    syscall, systimer,
  ]
import
  krnl_intf/[
    actr, actr_set, awsm, bitflags, data_state, dataplane, effects, event, msgrouter,
    namespace, signal, signal_registry, syscall, systimer,
  ]

type SizeMsg = object
  a, b: uint32

const
  sizeActrName = "krnl.size.awsm"
  sizeData = declareData("krnl.size.data", uint32, SyncData(periodMs: 1000))
  sigTimer = SigSysTimer(0'u32)
  timerDecls = [declareSysTimer(intervalMs = 1000'u32, sigOrd = 0'u32)]

var
  sizeAwsm: Awsm
  dataPub: Option[DataPublisher[uint32]]

proc stRunning(
    self: var Awsm, sig: Signal, val: EventValue
): HandlerReturn {.forbids: [PrivilegedModeEffect].} =
  case sig
  of sigTimer:
    if dataPub.isSome:
      dataPub.get.publishData(val)
    let msg = allocMsg(SizeMsg)
    if not msg.isEmpty:
      msg[SizeMsg] = SizeMsg(a: val, b: val)
      sendMsg(ActrName(NS32(sizeActrName)), msg)
    syscallPostEvent(addr sizeAwsm, Event(sig: sig, val: val))
    syscallPublishEvent(Event(sig: sig, val: val))
    RetHandled
  of SigSysMsgRcvd:
    let msg = takeMsg(val)
    debugPrint($msg[SizeMsg].a)
    RetHandled
  of SigSysDataUpdated:
    let data = readData(sizeData)
    if data.state != DataStateNone:
      debugPrint($data.value)
    RetHandled
  else:
    returnSuper(self, top)

proc stInitializing(
    self: var Awsm, sig: Signal, val: EventValue
): HandlerReturn {.forbids: [PrivilegedModeEffect].} =
  case sig
  of SigSysInit:
    dataPub = registerData(sizeData)
    subscribeData(addr sizeAwsm, sizeData)
    syscallSubscribe(addr sizeAwsm, sigTimer)
    returnTransitioned(self, stRunning)
  else:
    returnSuper(self, top)

declareDataPool()

bootPlat()
initRTT()
initPlat()
initKrnl()
switchToRamVectorTable()
mainSysTimer(rtc1Timer, timerDecls)
discard syscallRegisterSignals("krnl.size", 4)
initAwsm(sizeAwsm, sizeActrName, 8, 1, stInitializing)
syscallRegisterActr(addr sizeAwsm)
mainKrnl()
