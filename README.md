# KRNL

An event-driven microkernel
for ARM Cortex-M (ARMv7m and v8m) devices
written in [Nim](https://nim-lang.org/)

Borrows on ideas from:
* Miro Samek's [Super Simple Tasker (SST)](https://github.com/QuantumLeaps/Super-Simple-Tasker)

Things that belong in the microkernel:
* Actr registration
* Event dispatch to Actrs
* NVIC-accelerated scheduler
* Interrupt handling
* Memory management and DMA
* System time management
* Message Passing - Variable length, application-level messages: (time, src, dst, payld), employs Kernel event.
* SBOM and Capabilities security
* Cryptographic identity and authentication

Things to keep OUT of the microkernel:
* Device Drivers that do NOT directly support microkernel objects.
