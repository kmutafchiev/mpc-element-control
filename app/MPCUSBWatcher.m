#import "MPCUSBWatcher.h"
#import "MPCLog.h"

static const int kVendorID = 0x09E8;
static const int kProductID = 0x0021;
static const int kMIDIInterfaceNumber = 1;
static const int kVendorSpecificClass = 0xFF;

CFMutableDictionaryRef MPCCreateUSBInterfaceMatch(void) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostInterface");
    NSDictionary *properties = @{
        @"idVendor": @(kVendorID),
        @"idProduct": @(kProductID),
        @"bInterfaceNumber": @(kMIDIInterfaceNumber),
        @"bInterfaceClass": @(kVendorSpecificClass),
    };
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), (__bridge CFDictionaryRef)properties);
    return match;
}

@implementation MPCUSBWatcher {
    IONotificationPortRef _port;
    io_iterator_t _iterator;
    dispatch_block_t _handler;
}

/// macOS sends further notifications only once the iterator has been emptied.
static BOOL EmptyIterator(io_iterator_t iterator) {
    BOOL found = NO;
    io_service_t service;
    while ((service = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        found = YES;
        IOObjectRelease(service);
    }
    return found;
}

static void InterfaceAppeared(void *context, io_iterator_t iterator) {
    MPCUSBWatcher *watcher = (__bridge MPCUSBWatcher *)context;
    if (EmptyIterator(iterator)) watcher->_handler();
}

- (instancetype)initWithQueue:(dispatch_queue_t)queue handler:(dispatch_block_t)handler {
    if ((self = [super init])) {
        _handler = [handler copy];
        _port = IONotificationPortCreate(kIOMainPortDefault);
        IONotificationPortSetDispatchQueue(_port, queue);
        const kern_return_t result = IOServiceAddMatchingNotification(
            _port, kIOFirstMatchNotification, MPCCreateUSBInterfaceMatch(), InterfaceAppeared, (__bridge void *)self, &_iterator);
        if (result == KERN_SUCCESS) {
            EmptyIterator(_iterator);
        } else {
            os_log_error(MPCLog(), "Cannot watch USB (error %d); searching regularly instead", result);
        }
    }
    return self;
}

- (void)dealloc {
    if (_iterator) IOObjectRelease(_iterator);
    IONotificationPortDestroy(_port);
}

@end
