## Copyright 2026 Dean Hall See LICENSE for details
##
## KRNL interface: a data item's state when it is read
##
## The kernel returns this from the read syscall, and an application's
## DataRead (krnl_intf/dataplane) is keyed by it, so both use the same names.
## It has its own module because krnl_intf/syscall and krnl_impl/dataplane
## both need it, and neither may import krnl_intf/dataplane.
##

type
  ## An item's state at the moment it is read
  DataState* = enum
    DataStateNone ## not registered, or never published
    DataStateAsync ## published at least once; has no period
    DataStateSyncFresh ## last published no more than 3 periods ago
    DataStateSyncStale ## last published more than 3 and up to 5 periods ago
    DataStateSyncTimedOut ## last published more than 5 periods ago
