#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@protocol TrioLowPower
- (void)applyLowPower:(BOOL)enabled reply:(void (^)(BOOL))reply;
- (void)checkWithReply:(void (^)(BOOL))reply;
@end

void TrioConfigurePower(NSXPCConnection *connection);
void TrioRequestPower(NSXPCConnection *connection, BOOL write, BOOL enabled, void (^reply)(BOOL));
NS_ASSUME_NONNULL_END
