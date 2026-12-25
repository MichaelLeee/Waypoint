#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs a command and returns its output, or nil when it fails.
typedef NSString * _Nullable (^WPCommandRunner)(NSString *path, NSArray<NSString *> *args);

/// Points every enabled network service at the local DNS server and puts the
/// previous servers back. Not thread safe: call from one serial queue.
@interface WPDNSOverride : NSObject

- (instancetype)initWithBackupPath:(NSString *)backupPath runner:(WPCommandRunner)runner;

/// Returns nil on success, otherwise what went wrong.
- (nullable NSString *)apply;

/// Does nothing when there is no backup on disk.
- (void)restore;

@end

NS_ASSUME_NONNULL_END
