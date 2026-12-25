#import "MPCProcessWatcher.h"
#import <libproc.h>

static pid_t FindProcess(NSString *name) {
    const int capacity = proc_listallpids(NULL, 0) + 64;  // some may start in the meantime
    NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)capacity * sizeof(pid_t)];
    pid_t *identifiers = buffer.mutableBytes;
    const int count = proc_listallpids(identifiers, (int)buffer.length);
    for (int index = 0; index < count; index++) {
        struct proc_bsdinfo info;
        if (proc_pidinfo(identifiers[index], PROC_PIDTBSDINFO, 0, &info, sizeof info) != sizeof info) continue;
        if (info.pbi_uid == getuid() && strcmp(info.pbi_name, name.UTF8String) == 0) return identifiers[index];
    }
    return 0;
}

@implementation MPCProcessWatcher {
    dispatch_source_t _source;
}

- (instancetype)initWithProcessName:(NSString *)name queue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler {
    const pid_t identifier = FindProcess(name);
    return identifier ? [self initWithProcessIdentifier:identifier queue:queue handler:handler] : nil;
}

- (instancetype)initWithProcessIdentifier:(pid_t)identifier queue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler {
    if ((self = [super init])) {
        _source = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)identifier, DISPATCH_PROC_EXIT, queue);
        dispatch_source_set_event_handler(_source, handler);
        dispatch_resume(_source);
    }
    return self;
}

- (void)dealloc {
    if (_source) dispatch_source_cancel(_source);  // nil if no process was found
}

@end
