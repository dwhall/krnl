# KRNL Project Context

KRNL is a Nim microkernel for 32-bit ARM Cortex-M devices with an MPU. It also carries the
ARMv7-M platform support (`src/plat/`). Projects (e.g. c2lora) include it as a git submodule.
Source: https://github.com/dwhall/krnl

## Design
- Actrs are event-driven with an event queue (FIFO), a priority and possibly children.
  Each runs one event to completion before starting the next (run-to-completion).
- The NVIC is the scheduler: each actr owns a vector table slot; a non-empty queue pends its IRQ,
  and pending actrs run in priority order via tail-chaining. All actrs and ISRs share one stack.
- Share-nothing: actrs exchange data only through events with copy semantics.
  No semaphores or mutexes.
- ISRs either service a kernel-level driver, post an event to a user-level driver,
  dispatch an event to actrs, or do nothing.
- Privilege: actrs run unprivileged and reach the kernel through syscalls (`svc`).
  ISRs are already privileged and call kernel procs (e.g. `publishEvent`) directly;
  never issue a `syscall*` from Handler mode.
  Procs that access hardware requiring privileged mode are tagged `PrivilegedModeEffect`
  (not every proc that merely runs in privileged mode); an EventHandler may declare
  `{.forbids: [PrivilegedModeEffect].}` to have the compiler check it.
- Priorities: `ActrPriority` 0 is the LOWEST; NVIC priority 0 is the HIGHEST and is reserved
  for device ISRs, so an actr's dispatch ISR tail-chains after a device ISR that posts to it.
- Memory: prefer static allocation; use `ref` objects and the Nim stdlib sparingly;
  `arc`/`orc` where needed. Avoid exceptions in the kernel.

## Components
| Component | Module(s) | Description | Status |
|---|---|---|---|
| `krnl` | `krnl_impl/krnl` | Init, RAM vector table, NVIC priorities, actr dispatch and registry | Working |
| `syscall` | `krnl_intf/syscall`, `krnl_impl/syscall` | Register actr/signals/IRQ handler, subscribe, postEvent, publishEvent | Working |
| `signal`, `namespace` | `krnl_intf/signal`, `krnl_intf/namespace` | Signals named by dotted namespaces, hashed to compact values | Working |
| signal registry | `krnl_impl/signal_registry` | Actrs register signals they provide and subscribe to those they need | Working |
| `event` | `krnl_intf/event` | Signal + value, published to subscribers or posted to one actr | Working |
| `krnl_err` | `krnl_intf/krnl_err`, `krnl_impl/krnl_err` | Counts each kind of kernel error since boot; callers are not told | Working |
| `systimer` | `krnl_intf/systimer`, `krnl_impl/systimer`, `plat/<platform>/timer_<platform>` | 64-bit SysTick; project timers (published after init) and private timers (one actr; one-shot or periodic) | Working |
| data plane | `krnl_intf/dataplane`, `krnl_intf/data_state`, `krnl_impl/dataplane` | Named values one actr publishes and others subscribe to and read; latest value kept in a build-sized kernel pool | Working, not yet tested on hardware |
| event queue | `std/deques` | Per-actr FIFO event queue | Working, lightly exercised |
| actr set | `krnl_intf/actr_set`, `krnl_intf/bitflags` | Bitflags of actr IrqNmbr matching the NVIC pending registers | Working |
| `plat` | `plat/` | Boot, reset, vector table, RTT debug output, per-MCU support (`nrf52` first) | Working |
| system events | | Events all actrs must handle, or that most actrs find useful | Not started |
| `awsm`    | | Actrs With State Machines: actrs update their event handler to effect a hierarchical state machine | Not started |
| `prot` | | MPU memory and peripheral protection | Far back burner |

## Coding Conventions
- Nim >= 2.4 (the data plane uses sum types), NEP 1 style, formatted with nph (`#!fmt: off` allowed where it aids clarity,
  alignment or compactness). 2-space indent, ~100-col lines.
- Constants from C use UPPER_SNAKE_CASE. Abbreviations follow `GLOSSARY.md` (actr, irq, nmbr, cnt, intf, ...).

## Source Layout & Imports
| Folder | Contents | Importable by |
|---|---|---|
| `src/krnl_intf/` | Interface and shared types; operations not needing privileged mode | Anyone |
| `src/krnl_impl/` | Kernel implementation; usually privileged | krnl, `plat/`, project-support modules |
| `src/plat/` | Generic ARMv7-M support | krnl, project-support modules |
| `src/plat/<platform>/` | One MCU's modules, named `*_<platform>.nim` | same as `plat/` |

- Contract modules are imported by bare name via the search path so tests can stub them
  (`tests/stubs/`): `plat`, `vectortable` (krnl's), `plat_<platform>` and `proj` (project's).
- Within krnl: siblings by bare name (`import actr, event`), other folders by relative path
  (`import ../../krnl_impl/systimer`). Project code imports krnl by qualified path (`plat/debug_rtt`).
- Import order: `std/`, third-party (`armv7m/`, `nrf52840/`, ...), contract modules, krnl modules.

## Platform & Project Contracts
- `plat.nim` defines the `Platform` concept and `include`s `plat_<platform>` chosen by
  `-d:platform=<platform>` (unknown value = compile error). 
- A platform provides compile-time `irqCnt`, `fpuAvail`, `nvicPriorityBits`, `vtorAlignment`
  and run-time `initPlat`.
- To add an ARMv7-M MCU: create `src/plat/<mcu>/`, add a case to `plat.nim`, set `platform`.
- The project's `proj` module provides `EventValue` (see `deps/cnfg/proj.md`).

## Building
KRNL is built for hardware only from a project, whose `config.nims` supplies:
- `--path:` for `deps/krnl/src`, `deps/krnl/src/plat`, `deps/krnl/src/plat/<platform>`, `src`, `src/proj`
- `-d:platform=<platform>`
- `-d:rttPath=<abs path>` to a SEGGER RTT checkout for `debug` builds (default: `deps/RTT` beside krnl).
  `debug_rtt` also needs the `pathX` package (see `krnl.nimble`).

Module sizes: `nim modsize` compiles `tests/size/size_main.nim` for ARMv7-M and saves each
module's `.text`, `.data` and `.bss` to `docs/size/<nnnn>.txt`, numbered one higher than the last.
It needs the project's `nrf52840` package in `../svd`. Import new modules in `size_main.nim`, and
call what they add to the API, so they are counted.

## Testing
- unittest2; tests are `tests/test_*.nim` (`*.nim.disable` are parked). Prefer TDD for new code.
- Run `nim test` (task in `config.nims`; compiles each test with `--skipParentCfg`).
- `tests/config.nims` puts `tests/stubs/` ahead of the real modules and defines `domain=test`.

## AI Assistance
This project is designed by humans. AI may assist but humans review and commit the code.
