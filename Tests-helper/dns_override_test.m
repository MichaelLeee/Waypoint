// Tests WPDNSOverride against a fake networksetup; touches no real settings.
#import <Foundation/Foundation.h>
#import "WPDNSOverride.h"

static int failures = 0;
#define CHECK(cond, name) do { if (!(cond)) { failures++; NSLog(@"FAIL: %@", name); } } while (0)

static NSMutableDictionary<NSString *, NSArray *> *dns;
static NSString *broken; // service whose -setdnsservers fails

static WPCommandRunner fakeRunner(void) {
    return ^NSString *(NSString *path, NSArray<NSString *> *args) {
        if (![path hasSuffix:@"networksetup"]) return @"";
        if ([args[0] isEqualToString:@"-listallnetworkservices"]) {
            return @"An asterisk (*) denotes that a network service is disabled.\nWi-Fi\nEthernet\n*Off\n";
        }
        NSString *service = args[1];
        if ([args[0] isEqualToString:@"-getdnsservers"]) {
            NSArray *servers = dns[service];
            return servers.count ? [servers componentsJoinedByString:@"\n"]
                                 : @"There aren't any DNS Servers set on this service.\n";
        }
        if ([service isEqualToString:broken]) return nil;
        NSArray *values = [args subarrayWithRange:NSMakeRange(2, args.count - 2)];
        dns[service] = [values isEqualToArray:@[@"Empty"]] ? @[] : values;
        return @"";
    };
}

int main(void) {
    @autoreleasepool {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *original = @{@"Wi-Fi": @[], @"Ethernet": @[@"1.1.1.1", @"8.8.8.8"], @"Off": @[@"9.9.9.9"]};
        dns = [original mutableCopy];
        WPDNSOverride *override = [[WPDNSOverride alloc] initWithBackupPath:path runner:fakeRunner()];

        CHECK([override apply] == nil, @"apply succeeds");
        CHECK([dns[@"Wi-Fi"] isEqual:@[@"127.0.0.1"]], @"Wi-Fi overridden");
        CHECK([dns[@"Off"] isEqual:@[@"9.9.9.9"]], @"disabled service untouched");
        CHECK([override apply] == nil, @"second apply succeeds");

        // A new instance stands in for the helper restarting after a crash.
        [[[WPDNSOverride alloc] initWithBackupPath:path runner:fakeRunner()] restore];
        CHECK([dns isEqual:original], @"originals restored after restart");
        CHECK(![fm fileExistsAtPath:path], @"backup removed");

        CHECK([override apply] == nil, @"apply again");
        broken = @"Ethernet";
        [override restore];
        CHECK([fm fileExistsAtPath:path], @"backup kept when a restore fails");
        broken = nil;
        [override restore];
        CHECK([dns isEqual:original], @"retry restores the rest");

        broken = @"Wi-Fi";
        CHECK([override apply] != nil, @"apply reports a failed service");
        broken = nil;
        [override restore];
        CHECK([dns isEqual:original], @"clean after partial apply");
    }
    if (!failures) NSLog(@"DNS override tests passed");
    return failures ? 1 : 0;
}
