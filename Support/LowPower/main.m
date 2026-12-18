#import <Foundation/Foundation.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import <unistd.h>

// The caller can supply only a boolean. The active power source is resolved
// here, and no paths, arguments or environment are accepted over XPC.
#import "../../Sources/PanelPowerRPC/include/PanelPowerRPC.h"

@interface Controller : NSObject <NSXPCListenerDelegate, TrioLowPower>
@property(nonatomic, strong) dispatch_queue_t work;
@property(nonatomic, strong) dispatch_source_t idle;
@end

@implementation Controller
- (void)armExit {
    dispatch_source_set_timer(self.idle, dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC),
                              DISPATCH_TIME_FOREVER, NSEC_PER_SEC);
}

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)peer {
    if (peer.effectiveUserIdentifier == 0) return NO;
    peer.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(TrioLowPower)];
    peer.exportedObject = self;
    [peer resume];
    return YES;
}

- (void)checkWithReply:(void (^)(BOOL))reply {
    reply(geteuid() == 0);
}

- (void)applyLowPower:(BOOL)enabled reply:(void (^)(BOOL))reply {
    dispatch_async(self.work, ^{
        @autoreleasepool {
            [self armExit];
            CFTypeRef sources = IOPSCopyPowerSourcesInfo();
            if (!sources) { reply(NO); return; }
            CFStringRef type = IOPSGetProvidingPowerSourceType(sources);
            NSString *profile = nil;
            if (type && CFEqual(type, CFSTR(kIOPSBatteryPowerValue))) profile = @"-b";
            if (type && CFEqual(type, CFSTR(kIOPSACPowerValue))) profile = @"-c";
            CFRelease(sources);
            if (!profile) { reply(NO); return; }
            NSTask *task = [[NSTask alloc] init];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/pmset"];
            task.arguments = @[profile, @"lowpowermode", enabled ? @"1" : @"0"];
            task.environment = @{};
            if (![task launchAndReturnError:NULL]) { reply(NO); return; }
            [task waitUntilExit];
            reply(task.terminationReason == NSTaskTerminationReasonExit && task.terminationStatus == 0);
            [self armExit];
        }
    });
}
@end

int main(void) {
    @autoreleasepool {
        if (geteuid() != 0) return 1;
        __attribute__((objc_precise_lifetime)) Controller *controller = [Controller new];
        controller.work = dispatch_queue_create("LowPower.apply", DISPATCH_QUEUE_SERIAL);
        controller.idle = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, controller.work);
        dispatch_source_set_event_handler(controller.idle, ^{ exit(0); });
        [controller armExit];
        dispatch_resume(controller.idle);
        __attribute__((objc_precise_lifetime)) NSXPCListener *listener = [[NSXPCListener alloc]
            initWithMachServiceName:@"com.lingsmbp.StatusTrio.dev.redmiair.lowpower"];
        [listener setConnectionCodeSigningRequirement:
            @"identifier \"com.lingsmbp.StatusTrio.dev.redmiair\" and certificate leaf = H\"" TRIO_PIN "\""];
        listener.delegate = controller;
        [listener resume];
        dispatch_main();
    }
}
