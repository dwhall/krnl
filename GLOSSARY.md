This glossary is for words and terms that are exposed to outside
the module they are in.  Local variables and private fields of exported
objects do not need to follow this glossary, but should avoid
contradicting it.

|word       |abbreviation |use
|----       |----   |----
| actor     | actr  | As in, the [Actor Model](https://en.wikipedia.org/wiki/Actor_model), except its core communication is via Events
| awsm      | awsm  | Actor With State Machine
| bitflag   |       | A sequence of contiguous bits acting as individual boolean-like state
| bitfield  |       | A sequence of configuous bits grouped for a specific representation
| boot      | boot  | Earliest initialization needed for the bootloader
| channel   | chnl  | One of a number of similar conduits, connection or peripherals
| config[uration]   | cnfg | Data used to affect operation that requires a restart if changed (related: setting)
| count     | cnt   | The quantitative number of a group of things (related: number, size)
| informat'n| info  | Static, un-changing, long-lasting, durable data.
| init      | init  | Initialization BEFORE and within initKrnl().
| interface | intf  | An exported procedural interface
| interrupt | irq   | An exception external to the ARM core
| ISR       | isr   | Interrupt Service Routine; the proc called by the NVIC that handles the interrupt
| kernel    |       | Any given kernel
| krnl      | krnl  | The name of this project
| len       | len   | The Nim procedure that returns the count of a collection
| main      | main  | Initialization AFTER initKrnl() and usually involves dependency injection
| number    | nmbr  | The ordinal index of an item in a sequence (related: count)
| setting   | stng  | Data used to affect operation that may be applied during runtime without restarting (related: configuration)
| size      | sz    | The size of a thing, in bytes unless other units are given (related: count)
