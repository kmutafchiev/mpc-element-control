// MPC Element Control: lights, remapping and presets for the Akai MPC Element on macOS, without Akai's driver. See README.md.
#import "MPCApplication.h"
#import "MPCLog.h"

static void PrintUsageAndExit(void) {
    fprintf(stderr, "usage: mpc-element-control [--idle 0-63] [--hit velocity|0-63] [--buttons 0|1]\n");
    exit(2);
}

static int ParseNumber(const char *text, int maximum) {
    char *end = NULL;
    const long number = strtol(text, &end, 10);
    if (end == text || *end != '\0' || number < 0 || number > maximum) PrintUsageAndExit();
    return (int)number;
}

static MPCConfiguration ParseArguments(int argc, const char *argv[]) {
    int restColor = 1;
    int hitColor = MPCHitColorByVelocity;
    int buttonsLit = 0;
    for (int index = 1; index < argc; index += 2) {
        if (index + 1 == argc) PrintUsageAndExit();
        const char *option = argv[index];
        const char *value = argv[index + 1];
        if (strcmp(option, "--idle") == 0) {
            restColor = ParseNumber(value, MPCMaximumColor);
        } else if (strcmp(option, "--buttons") == 0) {
            buttonsLit = ParseNumber(value, 1);
        } else if (strcmp(option, "--hit") == 0) {
            const BOOL byVelocity = strcmp(value, "velocity") == 0;
            hitColor = byVelocity ? MPCHitColorByVelocity : ParseNumber(value, MPCMaximumColor);
        } else {
            PrintUsageAndExit();
        }
    }
    return MPCFactoryConfiguration((uint8_t)restColor, (int8_t)hitColor, buttonsLit != 0);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        MPCApplication *application = [[MPCApplication alloc] initWithConfiguration:ParseArguments(argc, argv)];
        NSError *error = nil;
        if (![application start:&error]) {
            const BOOL portTaken = [error.domain isEqualToString:NSPOSIXErrorDomain] && error.code == EADDRINUSE;
            NSString *reason = portTaken ? @"MPC Element Control is already running" : error.localizedDescription;
            os_log_error(MPCLog(), "Cannot start: %{public}@", reason);
            fprintf(stderr, "Cannot start: %s\n", reason.UTF8String);
            return 1;
        }

        NSMutableArray<dispatch_source_t> *signalSources = [NSMutableArray array];
        for (NSNumber *number in @[@SIGINT, @SIGTERM]) {
            signal(number.intValue, SIG_IGN);  // handled by the source instead
            dispatch_source_t source =
                dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, number.unsignedLongValue, 0, dispatch_get_main_queue());
            dispatch_source_set_event_handler(source, ^{
                [application stopWithCompletion:^{ CFRunLoopStop(CFRunLoopGetMain()); }];
            });
            dispatch_resume(source);
            [signalSources addObject:source];
        }
        CFRunLoopRun();
    }
    return 0;
}
