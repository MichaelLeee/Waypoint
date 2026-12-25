#import "WPDNSOverride.h"

static NSString * const kNetworkSetup = @"/usr/sbin/networksetup";

@interface WPDNSOverride ()
@property (nonatomic, copy) NSString *backupPath;
@property (nonatomic, copy) WPCommandRunner runner;
@end

@implementation WPDNSOverride

- (instancetype)initWithBackupPath:(NSString *)backupPath runner:(WPCommandRunner)runner {
    if (self = [super init]) {
        _backupPath = [backupPath copy];
        _runner = [runner copy];
    }
    return self;
}

- (BOOL)setDNS:(NSArray<NSString *> *)servers service:(NSString *)service {
    NSArray *args = [@[@"-setdnsservers", service] arrayByAddingObjectsFromArray:servers.count ? servers : @[@"Empty"]];
    return self.runner(kNetworkSetup, args) != nil;
}

- (void)flushCache {
    self.runner(@"/usr/bin/dscacheutil", @[@"-flushcache"]);
    self.runner(@"/usr/bin/killall", @[@"-HUP", @"mDNSResponder"]);
}

- (NSString *)apply {
    NSString *list = self.runner(kNetworkSetup, @[@"-listallnetworkservices"]);
    if (!list) {
        return @"Could not list network services";
    }
    NSMutableDictionary *backup = [NSMutableDictionary dictionaryWithContentsOfFile:self.backupPath] ?: [NSMutableDictionary dictionary];
    NSArray<NSString *> *lines = [list componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *services = [NSMutableArray array];
    // The first line is a heading; a leading * marks a disabled service.
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *service = lines[i];
        if (service.length == 0 || [service hasPrefix:@"*"]) {
            continue;
        }
        [services addObject:service];
        // Keep the first saved value: a later read would return our own.
        if (backup[service]) {
            continue;
        }
        NSString *output = self.runner(kNetworkSetup, @[@"-getdnsservers", service]);
        if (!output) {
            return [NSString stringWithFormat:@"Could not read DNS for %@", service];
        }
        NSMutableArray *servers = [NSMutableArray array];
        for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
            // The "no servers set" sentence contains spaces; addresses don't.
            if (line.length && ![line containsString:@" "] && ![line isEqualToString:@"127.0.0.1"]) {
                [servers addObject:line];
            }
        }
        backup[service] = servers;
    }
    // Save before changing anything, so a crash can always be undone.
    [[NSFileManager defaultManager] createDirectoryAtPath:self.backupPath.stringByDeletingLastPathComponent
                              withIntermediateDirectories:YES attributes:nil error:nil];
    if (![backup writeToFile:self.backupPath atomically:YES]) {
        return @"Could not save the current DNS settings";
    }
    NSString *problem = nil;
    for (NSString *service in services) {
        if (![self setDNS:@[@"127.0.0.1"] service:service]) {
            problem = [NSString stringWithFormat:@"Could not set DNS for %@", service];
        }
    }
    [self flushCache];
    return problem;
}

- (void)restore {
    NSDictionary *backup = [NSDictionary dictionaryWithContentsOfFile:self.backupPath];
    if (!backup) {
        return;
    }
    NSMutableDictionary *failed = [NSMutableDictionary dictionary];
    for (NSString *service in backup) {
        if (![self setDNS:backup[service] service:service]) {
            failed[service] = backup[service];
        }
    }
    if (failed.count) {
        [failed writeToFile:self.backupPath atomically:YES];
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:self.backupPath error:nil];
    }
    [self flushCache];
}

@end
