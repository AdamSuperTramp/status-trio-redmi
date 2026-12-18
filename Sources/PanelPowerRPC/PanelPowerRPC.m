#import "PanelPowerRPC.h"

void TrioConfigurePower(NSXPCConnection *connection) {
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(TrioLowPower)];
}

// NSXPC proxies forward selectors dynamically. Avoid Swift runtime casts on the proxy.
void TrioRequestPower(NSXPCConnection *connection, BOOL write, BOOL enabled, void (^reply)(BOOL)) {
    id<TrioLowPower> proxy = [connection remoteObjectProxyWithErrorHandler:^(NSError *error) {
        reply(NO);
    }];
    if (!proxy) { reply(NO); return; }
    if (write) [proxy applyLowPower:enabled reply:reply];
    else [proxy checkWithReply:reply];
}
