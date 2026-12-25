#import <os/log.h>

/// Read it with: log show --last 1h --predicate 'subsystem == "local.mpc-element-control"'
static inline os_log_t MPCLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("local.mpc-element-control", "app"); });
    return log;
}
