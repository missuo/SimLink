#import "CarrierEngine.h"
#import "WQAccess.h"
#import "WQAccessSafety.h"
#import "WQHotdog.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct __SecTask *CSSecTaskRef;
extern CSSecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(CSSecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

NSString * const CSCarrierBundleLinksPath = @"/private/var/mobile/Library/Carrier Bundles/BundleLinks";
NSString * const CSCarrier1LinkName = @"Carrier1Bundle.bundle";
NSString * const CSCarrier2LinkName = @"Carrier2Bundle.bundle";
NSString * const CSCMCCBundlePath = @"/System/Library/Carrier Bundles/iPhone/46000";
NSString * const CSCMCCNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CMCC_cn.bundle";
NSString * const CSCMHKBundlePath = @"/System/Library/Carrier Bundles/iPhone/45412";
NSString * const CSCMHKNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CMCC_hk.bundle";
NSString * const CSCTMBundlePath = @"/System/Library/Carrier Bundles/iPhone/45501";
NSString * const CSCTMNamedBundlePath = @"/System/Library/Carrier Bundles/iPhone/CTM_mo.bundle";
NSString * const CSNonPublicBundlePath = @"/System/Library/Carrier Bundles/iPhone/NonPublicNetwork.bundle";

NSString * const CSSystemCarrierBundlesPath = @"/System/Library/Carrier Bundles/iPhone";

@implementation CSBackupItem
@end

@implementation CSDefaultCandidate
@end

@implementation CSWorkspaceStatus
@end

@implementation CSOperationResult
@end

static BOOL CSValidLinkName(NSString *linkName)
{
    return [linkName isEqualToString:CSCarrier1LinkName] || [linkName isEqualToString:CSCarrier2LinkName];
}

static NSString *CSBackupPrefix(NSString *linkName)
{
    return [linkName stringByAppendingString:@"."];
}

static NSString *CSLocalized(NSString *key, NSString *fallback)
{
    NSString *value = [NSBundle.mainBundle localizedStringForKey:key value:fallback table:@"Localizable"];
    return value.length ? value : fallback;
}

static NSString *CSErrorText(int error)
{
    const char *text = strerror(error);
    return text ? [NSString stringWithUTF8String:text] : @"Unknown error";
}

static BOOL CSIsDenied(int error)
{
    return error == EACCES || error == EPERM;
}

static BOOL CSLstat(NSString *path, struct stat *st)
{
    int saved = errno;
    if (lstat(path.fileSystemRepresentation, st) == 0) return YES;
    int error = errno;
    if (!CSIsDenied(error)) { errno = error; return NO; }
    BOOL ok = wq_stat(path, st);
    if (!ok && errno == 0) errno = saved;
    return ok;
}

static NSString *_Nullable CSReadLink(NSString *path)
{
    char buffer[PATH_MAX] = {0};
    ssize_t length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
    if (length < 0 && CSIsDenied(errno)) {
        NSString *parent = path.stringByDeletingLastPathComponent;
        if (parent.length) wq_grant(parent);
        length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
        if (length < 0 && CSIsDenied(errno)) {
            wq_grant(path);
            length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
        }
    }
    if (length <= 0 || (NSUInteger)length >= sizeof(buffer)) return nil;
    return [[NSString alloc] initWithBytes:buffer length:(NSUInteger)length encoding:NSUTF8StringEncoding];
}

static CSLinkKind CSLinkKindFromMode(mode_t mode)
{
    if (S_ISLNK(mode)) return CSLinkKindSymbolicLink;
    if (S_ISDIR(mode)) return CSLinkKindDirectory;
    if (S_ISREG(mode)) return CSLinkKindRegularFile;
    return CSLinkKindOther;
}

static BOOL CSValidPath(NSString *path)
{
    if (![path isKindOfClass:NSString.class] || !path.length || ![path isAbsolutePath]) return NO;
    if ([path rangeOfString:@"\0"].location != NSNotFound) return NO;
    for (NSString *part in path.pathComponents) {
        if ([part isEqualToString:@".."] || [part isEqualToString:@"."]) return NO;
    }
    return YES;
}

static BOOL CSValidBackupName(NSString *name)
{
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    if ([name containsString:@"/"] || [name rangeOfString:@"\0"].location != NSNotFound) return NO;
    if ([name isEqualToString:@"."] || [name isEqualToString:@".."]) return NO;
    return YES;
}

/// Only names this app generates: "<link>.carrierswitch-….bak" from a switch
/// and "<link>.carrierswitch.replaced-…" from a restore. Backups the user made
/// by hand never match.
static BOOL CSIsAutomaticBackupName(NSString *name, NSString *linkName)
{
    NSString *switchPrefix = [linkName stringByAppendingString:@".carrierswitch-"];
    NSString *restorePrefix = [linkName stringByAppendingString:@".carrierswitch.replaced-"];
    return ([name hasPrefix:switchPrefix] && [name hasSuffix:@".bak"]) || [name hasPrefix:restorePrefix];
}

/// Not matched by CSIsAutomaticBackupName, so older app versions keep it too.
NSString *CSOriginalBackupPrefix(NSString *linkName)
{
    return [linkName stringByAppendingString:@".carrierswitch.original-"];
}

static NSDictionary<NSString *, NSNumber *> *_Nullable CSIdentity(NSString *path)
{
    return wq_item_identity(path);
}

static BOOL CSHasNoSandboxEntitlement(void)
{
    static BOOL hasNoSandbox = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CSSecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
        if (!task) return;
        CFTypeRef value = SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.private.security.no-sandbox"), NULL);
        if (value) {
            if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
                hasNoSandbox = CFBooleanGetValue((CFBooleanRef)value);
            }
            CFRelease(value);
        }
        CFRelease(task);
    });
    return hasNoSandbox;
}

/// Probes whether `directory` can be opened directly without invoking wq_grant.
/// The first observation per canonical path is cached because once a sandbox
/// extension is consumed in-process, subsequent direct opendir() calls succeed.
static BOOL CSDirectoryRequiresSandboxEscape(NSString *directory)
{
    if (CSHasNoSandboxEntitlement()) return NO;
    static NSMutableDictionary<NSString *, NSNumber *> *escapeNeededByPath;
    static NSLock *probeLock;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        escapeNeededByPath = [NSMutableDictionary dictionary];
        probeLock = [NSLock new];
    });

    [probeLock lock];
    NSNumber *cached = escapeNeededByPath[directory];
    [probeLock unlock];
    if (cached != nil) return cached.boolValue;

    BOOL requiresEscape = NO;
    DIR *dir = opendir(directory.fileSystemRepresentation);
    if (dir != NULL) {
        closedir(dir);
        requiresEscape = NO;
    } else if (CSIsDenied(errno)) {
        requiresEscape = YES;
    } else {
        // ENOENT or another error: don't cache yet so a later check retries.
        return NO;
    }

    [probeLock lock];
    if (escapeNeededByPath[directory] == nil) {
        escapeNeededByPath[directory] = @(requiresEscape);
    } else {
        requiresEscape = escapeNeededByPath[directory].boolValue;
    }
    [probeLock unlock];
    return requiresEscape;
}

static CSWorkspaceStatus *CSBaseStatus(NSString *directoryPath, NSString *linkName)
{
    CSWorkspaceStatus *status = [CSWorkspaceStatus new];
    status.directoryPath = WQCanonicalVarPath(directoryPath);
    status.linkName = linkName ?: @"";
    status.backups = @[];
    status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
    status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
    status.worseQueryAvailable = wq_worse_query_available();
    status.appGroupIdentifier = wq_app_group();
    return status;
}

CSWorkspaceStatus *CSInspectWorkspace(NSString *directoryPath, NSString *linkName)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    CSWorkspaceStatus *status = CSBaseStatus(directory, linkName);
    if (!CSValidPath(directory)) {
        status.accessError = CSLocalized(@"engine.error.invalid_path", @"无效的 BundleLinks 路径");
        return status;
    }
    if (!CSValidLinkName(linkName)) {
        status.accessError = CSLocalized(@"engine.error.invalid_slot_link", @"不支持的卡槽链接名");
        return status;
    }

    BOOL requiresEscape = CSDirectoryRequiresSandboxEscape(directory);

    struct stat directoryStat;
    if (!CSLstat(directory, &directoryStat)) {
        int error = errno;
        if (error == ENOENT) {
            status.accessError = CSLocalized(@"engine.error.dir_missing", @"找不到 BundleLinks 目录");
        } else if (CSIsDenied(error)) {
            // A Hotdog token is scoped per path. Asking for the directory is
            // the only way to tell a file-permission refusal from a sandbox
            // refusal; wq_stat has already made that attempt when denied.
            status.accessError = [NSString stringWithFormat:CSLocalized(@"engine.error.dir_denied", @"没有读取 BundleLinks 的权限（%@）"), CSErrorText(error)];
        } else {
            status.accessError = [NSString stringWithFormat:CSLocalized(@"engine.error.dir_read_failed", @"无法读取 BundleLinks：%@"), CSErrorText(error)];
        }
        status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
        status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
        return status;
    }

    if (!S_ISDIR(directoryStat.st_mode)) {
        status.accessError = CSLocalized(@"engine.error.dir_not_folder", @"BundleLinks 路径不是一个文件夹");
        return status;
    }

    status.directoryExists = YES;
    status.directoryMode = (unsigned int)(directoryStat.st_mode & 07777);
    status.directoryModeString = [NSString stringWithFormat:@"%04o", status.directoryMode];

    NSString *listError = nil;
    NSArray<NSString *> *names = wq_list(directory, &listError);
    if (!names) {
        NSString *detail = listError.length ? [NSString stringWithFormat:@" (%@)", listError] : @"";
        status.accessError = [NSString stringWithFormat:CSLocalized(@"engine.error.dir_list_failed", @"没有列出 BundleLinks 的权限%@"), detail];
        status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
        status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
        return status;
    }

    status.accessReady = YES;
    status.directoryReadable = YES;

    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    struct stat linkStat;
    if (CSLstat(linkPath, &linkStat)) {
        status.linkKind = CSLinkKindFromMode(linkStat.st_mode);
        if (status.linkKind == CSLinkKindSymbolicLink) {
            status.linkTarget = CSReadLink(linkPath);
            if (!status.linkTarget.length) {
                status.linkKind = CSLinkKindOther;
            } else {
                struct stat targetStat;
                if (CSLstat(status.linkTarget, &targetStat)) {
                    status.linkTargetExists = YES;
                    status.linkTargetIsDirectory = S_ISDIR(targetStat.st_mode);
                }
            }
        }
    } else if (errno != ENOENT) {
        status.linkKind = CSLinkKindOther;
    }

    NSMutableArray<CSBackupItem *> *backups = [NSMutableArray array];
    for (NSString *name in names) {
        if (![name hasPrefix:CSBackupPrefix(linkName)] || [name isEqualToString:linkName]) continue;
        NSString *candidate = [directory stringByAppendingPathComponent:name];
        struct stat candidateStat;
        if (!CSLstat(candidate, &candidateStat) || !S_ISLNK(candidateStat.st_mode)) continue;
        NSString *target = CSReadLink(candidate);
        if (!target.length) continue;
        CSBackupItem *item = [CSBackupItem new];
        item.name = name;
        item.target = target;
        item.automatic = CSIsAutomaticBackupName(name, linkName);
        item.original = [name hasPrefix:CSOriginalBackupPrefix(linkName)];
        item.savedAt = candidateStat.st_ctime;
        [backups addObject:item];
    }
    [backups sortUsingComparator:^NSComparisonResult(CSBackupItem *a, CSBackupItem *b) {
        // Names from a switch and from a restore don't sort by age together.
        if (a.savedAt != b.savedAt) return a.savedAt > b.savedAt ? NSOrderedAscending : NSOrderedDescending;
        return [b.name compare:a.name options:NSNumericSearch];
    }];
    status.backups = backups;
    status.hotdogStatus = wq_hotdog_status() ?: @"unknown";
    status.hotdogCarrierState = (NSInteger)wq_hotdog_carrier_state();
    if (!status.accessReady) {
        status.accessMode = CSAccessModeUnavailable;
    } else if (!requiresEscape || CSHasNoSandboxEntitlement()) {
        status.accessMode = CSAccessModeDirect;
    } else if ([status.hotdogStatus hasPrefix:@"active ("] || !status.worseQueryAvailable) {
        status.accessMode = CSAccessModeHotdog;
    } else {
        status.accessMode = CSAccessModeWorseQuery;
    }
    return status;
}

static CSOperationResult *CSMakeResult(BOOL ok, NSString *message, CSWorkspaceStatus *status)
{
    CSOperationResult *result = [CSOperationResult new];
    result.ok = ok;
    result.message = message;
    result.status = status;
    result.warnings = @[];
    return result;
}

static BOOL CSSetDirectoryMode(NSString *directory, unsigned int mode, NSString **errorText)
{
    NSDictionary<NSString *, NSNumber *> *identity = CSIdentity(directory);
    if (!identity) {
        if (errorText) *errorText = [NSString stringWithFormat:CSLocalized(@"engine.error.stat_failed", @"无法读取目录信息：%@"), CSErrorText(errno)];
        return NO;
    }
    NSString *error = nil;
    BOOL ok = wq_chmod_expecting(directory, (mode_t)(mode & 0777), identity, &error);
    if (!ok && errorText) *errorText = error.length ? error : CSLocalized(@"engine.error.chmod_failed", @"修改目录权限失败");
    return ok;
}

/// Keeps one automatic backup per slot, plus the original one. The original is
/// removed only when keepName is itself a newer original. Call only after the new live link was
/// read back successfully and while the directory is still writable. A failure
/// leaves an extra backup behind, so it is a warning and not an error.
static void CSPruneAutomaticBackups(NSString *directory,
                                    NSString *linkName,
                                    NSString *keepName,
                                    NSMutableArray<NSString *> *warnings)
{
    struct stat keepStat;
    NSString *keepPath = [directory stringByAppendingPathComponent:keepName];
    NSArray<NSString *> *names = wq_list(directory, NULL);
    if (!names || !CSLstat(keepPath, &keepStat) || !S_ISLNK(keepStat.st_mode)) {
        [warnings addObject:CSLocalized(@"engine.warn.prune_verify_failed", @"无法确认最新备份，旧的自动备份未清理")];
        return;
    }
    NSString *originalPrefix = CSOriginalBackupPrefix(linkName);
    BOOL replacesOriginal = [keepName hasPrefix:originalPrefix];
    for (NSString *name in names) {
        if ([name isEqualToString:keepName]) continue;
        if (!CSIsAutomaticBackupName(name, linkName) &&
            !(replacesOriginal && [name hasPrefix:originalPrefix])) continue;
        NSString *path = [directory stringByAppendingPathComponent:name];
        struct stat st;
        if (!CSLstat(path, &st) || !S_ISLNK(st.st_mode)) continue;
        NSString *error = nil;
        if (!wq_delete_expecting(path, wq_identity_for_stat(&st), &error)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.prune_delete_failed", @"旧的自动备份 %@ 未能清理：%@"), name, error ?: @"unknown"]];
        }
    }
}

static NSString *CSUniqueReplacementName(NSString *directory, NSString *linkName, BOOL original)
{
    NSString *prefix = original ? CSOriginalBackupPrefix(linkName)
                                : [linkName stringByAppendingString:@".carrierswitch.replaced-"];
    NSString *base = [prefix stringByAppendingFormat:@"%lld", (long long)time(NULL)];
    for (NSUInteger i = 1; i < 1000; i++) {
        NSString *name = i == 1 ? base : [base stringByAppendingFormat:@"-%lu", (unsigned long)i];
        struct stat st;
        if (!CSLstat([directory stringByAppendingPathComponent:name], &st)) {
            if (errno == ENOENT) return name;
        }
    }
    return [prefix stringByAppendingString:NSUUID.UUID.UUIDString];
}

static BOOL CSCreateSymlink(NSString *target, NSString *path)
{
    if (symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0) return YES;
    if (!CSIsDenied(errno)) return NO;
    // A sandbox extension for the directory normally covers its children.
    wq_grant(path.stringByDeletingLastPathComponent);
    int saved = errno;
    if (symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0) return YES;
    errno = saved;
    if (!CSIsDenied(errno)) return NO;
    wq_grant(path);
    return symlink(target.fileSystemRepresentation, path.fileSystemRepresentation) == 0;
}

static BOOL CSUnlinkIfPresent(NSString *path)
{
    if (unlink(path.fileSystemRepresentation) == 0) return YES;
    if (errno == ENOENT) return YES;
    if (CSIsDenied(errno)) {
        wq_grant(path.stringByDeletingLastPathComponent);
        if (unlink(path.fileSystemRepresentation) == 0) return YES;
        if (errno == ENOENT) return YES;
    }
    return NO;
}

/// Calls after the link was renamed away. It only removes the link it made
/// itself, and only when its identity still matches. The original symlink is
/// then renamed back. This is intentionally narrow: a failed rollback is
/// reported instead of guessing which file is safe to touch.
static BOOL CSRollbackSwitch(NSString *directory,
                             NSString *linkName,
                             NSString *backupName,
                             NSDictionary<NSString *, NSNumber *> *_Nullable madeIdentity,
                             BOOL directoryWasUnlocked,
                             unsigned int originalDirectoryMode,
                             NSMutableArray<NSString *> *warnings)
{
    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    NSString *error = nil;
    BOOL linkHandled = YES;

    struct stat linkStat;
    if (CSLstat(linkPath, &linkStat)) {
        NSDictionary<NSString *, NSNumber *> *currentIdentity = wq_identity_for_stat(&linkStat);
        BOOL isOurs = S_ISLNK(linkStat.st_mode) && madeIdentity &&
                      [currentIdentity isEqualToDictionary:madeIdentity];
        if (!isOurs) {
            linkHandled = NO;
            [warnings addObject:CSLocalized(@"engine.warn.rollback_modified", @"回滚时发现链接被其他操作改动，未覆盖它；请检查备份")];
        } else {
            NSString *tempName = [NSString stringWithFormat:@".%@.carrierswitch-rollback-%@", linkName,
                                  NSUUID.UUID.UUIDString];
            NSString *tempPath = [directory stringByAppendingPathComponent:tempName];
            if (wq_rename_expecting(linkPath, tempName, currentIdentity, &error)) {
                if (!CSUnlinkIfPresent(tempPath)) {
                    [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.rollback_cleanup_failed", @"回滚时无法清理临时链接：%@"), CSErrorText(errno)]];
                }
            } else {
                linkHandled = NO;
                [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.rollback_revoke_failed", @"回滚时撤销新链接失败：%@"), error ?: @"unknown"]];
            }
        }
    } else if (errno != ENOENT) {
        linkHandled = NO;
        [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.rollback_check_failed", @"回滚时无法检查新链接：%@"), CSErrorText(errno)]];
    }

    BOOL restored = NO;
    struct stat backupStat;
    if (linkHandled && CSLstat(backupPath, &backupStat)) {
        NSDictionary<NSString *, NSNumber *> *identity = wq_identity_for_stat(&backupStat);
        restored = wq_rename_expecting(backupPath, linkName, identity, &error);
        if (!restored) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.rollback_restore_failed", @"原备份回滚失败：%@"), error ?: @"unknown"]];
        }
    } else if (linkHandled) {
        [warnings addObject:CSLocalized(@"engine.warn.rollback_missing_backup", @"回滚时找不到原来的备份符号链接")];
    }

    if (directoryWasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalDirectoryMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.rollback_chmod_failed", @"回滚时恢复目录权限失败：%@"), permissionError ?: @"unknown"]];
        }
    }
    return restored;
}

static CSOperationResult *CSSwitchLinkInternal(NSString *directoryPath,
                                               NSString *linkName,
                                               NSString *target,
                                               NSString *backupName,
                                               BOOL lockDirectory,
                                               BOOL allowUnverifiedTarget)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_slot_link", @"不支持的卡槽链接名"), CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        CSOperationResult *result = CSMakeResult(NO, before.accessError ?: CSLocalized(@"engine.error.no_access", @"没有 BundleLinks 的访问权限"), before);
        return result;
    }
    if (!CSValidPath(target)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_target", @"目标路径无效"), before);
    }
    if (!CSValidBackupName(backupName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_backup_name", @"备份文件名无效"), before);
    }
    if (![backupName hasPrefix:CSBackupPrefix(linkName)]) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.backup_prefix", @"备份文件名必须以 %@. 开头"), linkName], before);
    }

    if (before.linkKind == CSLinkKindMissing) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.link_missing", @"找不到 %@，未做任何修改"), linkName], before);
    }
    if (before.linkKind != CSLinkKindSymbolicLink || !before.linkTarget.length) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.link_not_symlink", @"当前 %@ 不是符号链接；为保护现有数据，未做修改"), linkName], before);
    }

    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    struct stat backupStat;
    if (CSLstat(backupPath, &backupStat)) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.backup_exists", @"备份文件名已存在：%@"), backupName], before);
    }

    struct stat targetStat;
    BOOL targetKnown = CSLstat(target, &targetStat);
    if (!targetKnown && errno == ENOENT && !allowUnverifiedTarget) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.target_missing", @"目标不存在：%@"), target], before);
    } else if (!targetKnown) {
        [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.target_unverified", @"无法预先确认目标是否存在（%@），将通过符号链接指向它"),
                             CSErrorText(errno)]];
    }

    // A directory that was locked by step 10 would reject the rename. Open
    // owner-write temporarily; every failure path tries to put the old mode
    // back, and success either locks it again or restores the old mode.
    unsigned int originalMode = before.directoryMode;
    BOOL wasUnlocked = (originalMode & S_IWUSR) == 0;
    if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.temp_unlock_failed", @"无法临时解锁目录：%@"), permissionError ?: @"unknown"], before);
            result.temporaryUnlockFailed = YES;
            return result;
        }
    }

    NSString *oldTarget = before.linkTarget;
    NSDictionary<NSString *, NSNumber *> *oldIdentity = CSIdentity(linkPath);
    NSString *error = nil;
    if (!oldIdentity || !wq_rename_expecting(linkPath, backupName, oldIdentity, &error)) {
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.backup_rename_failed", @"无法备份原链接：%@"), error ?: CSLocalized(@"engine.error.file_changed", @"文件已变化")], CSInspectWorkspace(directory, linkName));
    }

    NSString *tempName = [NSString stringWithFormat:@".%@.carrierswitch-%@", linkName, NSUUID.UUID.UUIDString];
    NSString *tempPath = [directory stringByAppendingPathComponent:tempName];
    NSDictionary<NSString *, NSNumber *> *madeIdentity = nil;
    BOOL made = CSCreateSymlink(target, tempPath);
    if (made) {
        struct stat tempStat;
        if (CSLstat(tempPath, &tempStat)) madeIdentity = wq_identity_for_stat(&tempStat);
    }
    if (!made || !madeIdentity) {
        int createErr = errno;
        CSRollbackSwitch(directory, linkName, backupName, nil, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.create_symlink_failed", @"无法创建新的符号链接：%@"), CSErrorText(createErr)], after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    if (!wq_rename_expecting(tempPath, linkName, madeIdentity, &error)) {
        CSUnlinkIfPresent(tempPath);
        CSRollbackSwitch(directory, linkName, backupName, nil, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.activate_symlink_failed", @"无法启用新链接：%@"), error ?: CSLocalized(@"common.unknown", @"未知")], after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    NSString *readBack = CSReadLink(linkPath);
    if (![readBack isEqualToString:target]) {
        [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.readback_mismatch", @"写入后指向不符：预期 %@，实际 %@"), target, readBack ?: @"—"]];
        CSRollbackSwitch(directory, linkName, backupName, madeIdentity, wasUnlocked, originalMode, warnings);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, CSLocalized(@"engine.error.verify_failed", @"无法验证新符号链接，已尝试回滚"), after);
        result.backupName = backupName;
        result.previousTarget = oldTarget;
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:oldTarget]);
        result.warnings = warnings.copy;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        return result;
    }

    CSPruneAutomaticBackups(directory, linkName, backupName, warnings);

    BOOL locked = NO;
    if (lockDirectory) {
        NSString *permissionError = nil;
        // A successful chmod to 0555 is not proof that this access route can
        // chmod it back later. On hotd0g-only devices that 0555 would leave
        // the directory unusable. Probe the current mode first; if that is
        // refused, report success without locking.
        unsigned int currentMode = (wasUnlocked ? (originalMode & 0777) | S_IWUSR
                                                 : (originalMode & 0777));
        if (!CSSetDirectoryMode(directory, currentMode, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.lock_probe_failed", @"切换成功，但未锁定 BundleLinks：当前访问通道无法验证之后能解锁（%@）"), permissionError ?: @"unknown"]];
        } else if (CSSetDirectoryMode(directory, 0555, &permissionError)) {
            locked = YES;
        } else {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.lock_failed", @"切换成功，但锁定 BundleLinks 失败：%@"), permissionError ?: @"unknown"]];
        }
    } else if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.restore_mode_failed", @"切换成功，但恢复目录权限失败：%@"), permissionError ?: @"unknown"]];
        }
    }

    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    CSOperationResult *result = CSMakeResult(YES, [NSString stringWithFormat:CSLocalized(@"engine.success.switched", @"已切换 %@ 的指向"), linkName], after);
    result.backupName = backupName;
    result.previousTarget = oldTarget;
    result.resultingTarget = target;
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = locked;
    result.warnings = warnings.copy;
    return result;
}

CSOperationResult *CSSwitchLink(NSString *directoryPath,
                                NSString *linkName,
                                NSString *target,
                                NSString *backupName,
                                BOOL lockDirectory)
{
    return CSSwitchLinkInternal(directoryPath, linkName, target, backupName, lockDirectory, NO);
}

static NSString *CSTargetPathResolution(NSArray<NSString *> *candidates, BOOL *outUnverified)
{
    if (outUnverified) *outUnverified = NO;
    NSMutableArray<NSString *> *valid = [NSMutableArray array];
    for (NSString *candidate in candidates) {
        if (![candidate isKindOfClass:NSString.class] || !CSValidPath(candidate)) continue;
        [valid addObject:candidate];
        struct stat candidateStat;
        if (CSLstat(candidate, &candidateStat)) return candidate;
    }
    if (!valid.count) return nil;

    // On a normal sandbox 15 (or a patched iOS 27.3+) hotd0g only grants
    // access under /var/mobile. The carrier bundle paths under /System may
    // return EACCES, or the sandbox may hide them. Listing the parent tells
    // us whether the absence is real; when it is not readable, preserve the
    // guide's candidate order and let the system resolve the symlink.
    NSString *parent = [valid[0] stringByDeletingLastPathComponent];
    NSString *listError = nil;
    NSArray<NSString *> *entries = wq_list(parent, &listError);
    if (entries) {
        for (NSString *candidate in valid) {
            if ([entries containsObject:candidate.lastPathComponent]) {
                if (outUnverified) *outUnverified = YES;
                return candidate;
            }
        }
        return nil;
    }
    struct stat parentStat;
    if (!CSLstat(parent, &parentStat) && errno == ENOENT) return nil;
    if (outUnverified) *outUnverified = YES;
    return valid[0];
}

NSString *CSTargetPathFromCandidates(NSArray<NSString *> *candidates)
{
    return CSTargetPathResolution(candidates, NULL);
}

CSOperationResult *CSSwitchLinkToCandidates(NSString *directoryPath,
                                            NSString *linkName,
                                            NSArray<NSString *> *targetCandidates,
                                            NSString *backupName,
                                            BOOL lockDirectory)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_slot_link", @"不支持的卡槽链接名"), CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: CSLocalized(@"engine.error.no_access", @"没有 BundleLinks 的访问权限"), before);
    }
    BOOL unverified = NO;
    NSString *resolved = CSTargetPathResolution(targetCandidates, &unverified);
    if (!resolved.length) {
        NSString *listed = targetCandidates.count ? [targetCandidates componentsJoinedByString:@"\n"] : @"—";
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.no_candidate", @"找不到可用的目标 Carrier Bundle：\n%@"), listed], before);
    }
    return CSSwitchLinkInternal(directory, linkName, resolved, backupName, lockDirectory, unverified);
}

CSOperationResult *CSSetBundleLinksLocked(NSString *directoryPath, BOOL locked, NSString *linkName)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) linkName = CSCarrier1LinkName;
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.directoryExists) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.dir_missing", @"找不到 BundleLinks 目录"), before);
    }
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: CSLocalized(@"engine.error.no_access", @"没有 BundleLinks 的访问权限"), before);
    }

    unsigned int currentMode = before.directoryMode & 0777;
    BOOL currentlyLocked = (currentMode & 0222) == 0;
    if (currentlyLocked == locked) {
        CSOperationResult *result = CSMakeResult(YES, locked ? CSLocalized(@"engine.success.already_locked", @"BundleLinks 已经锁定") : CSLocalized(@"engine.success.already_unlocked", @"BundleLinks 已经解锁"), before);
        result.directoryModeBefore = currentMode;
        result.directoryModeAfter = currentMode;
        result.lockedAfter = locked;
        return result;
    }

    unsigned int targetMode = locked ? 0555 : (currentMode | S_IWUSR);
    NSString *error = nil;
    BOOL ok = CSSetDirectoryMode(directory, targetMode, &error);
    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    NSString *failureFormat = locked ? CSLocalized(@"engine.error.lock_action_failed", @"无法锁定 BundleLinks：%@")
                                     : CSLocalized(@"engine.error.unlock_action_failed", @"无法解锁 BundleLinks：%@");
    CSOperationResult *result = CSMakeResult(
        ok,
        ok ? (locked ? CSLocalized(@"engine.success.locked", @"已锁定 BundleLinks（0555）") : CSLocalized(@"engine.success.unlocked", @"已解锁 BundleLinks"))
           : [NSString stringWithFormat:failureFormat, error ?: CSLocalized(@"common.unknown", @"未知")],
        after);
    result.directoryModeBefore = currentMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = locked;
    return result;
}

CSOperationResult *CSRestoreBackup(NSString *directoryPath,
                                   NSString *linkName,
                                   NSString *backupName,
                                   unsigned int restoreDirectoryMode)
{
    return CSRestoreBackupKeepingOriginal(directoryPath, linkName, backupName, restoreDirectoryMode, NO);
}

CSOperationResult *CSRestoreBackupKeepingOriginal(NSString *directoryPath,
                                                  NSString *linkName,
                                                  NSString *backupName,
                                                  unsigned int restoreDirectoryMode,
                                                  BOOL currentIsOriginal)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_slot_link", @"不支持的卡槽链接名"), CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: CSLocalized(@"engine.error.no_access", @"没有 BundleLinks 的访问权限"), before);
    }
    if (!CSValidBackupName(backupName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_backup_name", @"备份文件名无效"), before);
    }

    NSString *backupPath = [directory stringByAppendingPathComponent:backupName];
    NSString *linkPath = [directory stringByAppendingPathComponent:linkName];
    NSString *originalBackupTarget = nil;
    for (CSBackupItem *item in before.backups) {
        if ([item.name isEqualToString:backupName]) {
            originalBackupTarget = item.target;
            break;
        }
    }
    if (!originalBackupTarget.length) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.backup_not_found", @"找不到这个备份，或它已经不是有效的符号链接"), before);
    }

    struct stat backupStat;
    if (!CSLstat(backupPath, &backupStat) || !S_ISLNK(backupStat.st_mode)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.backup_invalid", @"备份已不存在或不是符号链接"), before);
    }
    NSDictionary<NSString *, NSNumber *> *backupIdentity = wq_identity_for_stat(&backupStat);

    unsigned int originalMode = before.directoryMode;
    unsigned int requestedMode = (restoreDirectoryMode & 0777) ?: 0755;
    BOOL wasUnlocked = (originalMode & S_IWUSR) == 0;
    if (wasUnlocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.temp_unlock_failed", @"无法临时解锁目录：%@"), permissionError ?: @"unknown"], before);
            result.temporaryUnlockFailed = YES;
            return result;
        }
    }

    // If the live link already points at this backup, there's nothing to
    // swap. Still let the caller apply the requested final directory mode.
    if (before.linkKind == CSLinkKindSymbolicLink && [before.linkTarget isEqualToString:originalBackupTarget]) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, requestedMode, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.same_target_chmod_failed", @"当前已指向该配置，但恢复目录权限失败：%@"), permissionError ?: @"unknown"]];
        }
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(YES, CSLocalized(@"engine.success.already_pointing", @"当前已经指向这个备份的配置"), after);
        result.backupName = backupName;
        result.previousTarget = before.linkTarget;
        result.resultingTarget = before.linkTarget;
        result.directoryModeBefore = originalMode;
        result.directoryModeAfter = after.directoryMode;
        result.lockedAfter = after.directoryMode == 0555;
        result.warnings = warnings.copy;
        return result;
    }

    if (before.linkKind != CSLinkKindSymbolicLink && before.linkKind != CSLinkKindMissing) {
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.link_not_symlink", @"当前 %@ 不是符号链接；为保护现有数据，未做修改"), linkName], before);
    }

    NSString *savedName = nil;
    NSDictionary<NSString *, NSNumber *> *currentIdentity = nil;
    if (before.linkKind == CSLinkKindSymbolicLink) {
        struct stat currentStat;
        if (!CSLstat(linkPath, &currentStat)) {
            if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
            return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.check_current_failed", @"无法检查当前链接：%@"), CSErrorText(errno)], before);
        }
        currentIdentity = wq_identity_for_stat(&currentStat);
        savedName = CSUniqueReplacementName(directory, linkName, currentIsOriginal);
        NSString *error = nil;
        if (!wq_rename_expecting(linkPath, savedName, currentIdentity, &error)) {
            if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
            return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.save_current_failed", @"无法保存当前链接：%@"), error ?: CSLocalized(@"common.unknown", @"未知")], before);
        }
    }

    NSString *error = nil;
    if (!wq_rename_expecting(backupPath, linkName, backupIdentity, &error)) {
        if (savedName) {
            BOOL putBack = wq_rename_expecting([directory stringByAppendingPathComponent:savedName],
                                                linkName, currentIdentity, NULL);
            if (!putBack) [warnings addObject:CSLocalized(@"engine.warn.restore_putback_failed", @"恢复失败，且未能把当前链接放回原位")];
        }
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.restore_failed", @"无法恢复备份：%@"), error ?: CSLocalized(@"common.unknown", @"未知")], after);
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:before.linkTarget]);
        result.warnings = warnings.copy;
        return result;
    }

    NSString *readBack = CSReadLink(linkPath);
    if (![readBack isEqualToString:originalBackupTarget]) {
        [warnings addObject:CSLocalized(@"engine.warn.restore_mismatch", @"恢复后指向不符，正在尝试撤销")];
        // The backup was renamed to the live name. Put it back and restore
        // the saved current link if possible.
        BOOL backupBack = wq_rename_expecting(linkPath, backupName, nil, NULL);
        if (savedName) {
            BOOL currentBack = wq_rename_expecting([directory stringByAppendingPathComponent:savedName],
                                                    linkName, currentIdentity, NULL);
            if (!currentBack) [warnings addObject:CSLocalized(@"engine.warn.restore_putback_original_failed", @"恢复失败后未能放回原链接")];
        }
        if (!backupBack) [warnings addObject:CSLocalized(@"engine.warn.restore_putback_backup_failed", @"恢复失败后未能放回备份")];
        if (wasUnlocked) CSSetDirectoryMode(directory, originalMode, NULL);
        CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
        CSOperationResult *result = CSMakeResult(NO, CSLocalized(@"engine.error.restore_verify_failed", @"无法验证恢复后的符号链接"), after);
        result.rollbackAttempted = YES;
        result.rollbackSucceeded = (after.linkKind == CSLinkKindSymbolicLink && [after.linkTarget isEqualToString:before.linkTarget]);
        result.warnings = warnings.copy;
        return result;
    }

    // savedName is nil when there was no live link to set aside. No newer
    // backup exists then, so the remaining ones stay.
    if (savedName) CSPruneAutomaticBackups(directory, linkName, savedName, warnings);

    NSString *permissionError = nil;
    if (!CSSetDirectoryMode(directory, requestedMode, &permissionError)) {
        [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.restore_chmod_failed", @"恢复成功，但设置目录权限失败：%@"), permissionError ?: @"unknown"]];
    }
    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    CSOperationResult *result = CSMakeResult(YES, CSLocalized(@"engine.success.restored", @"已恢复备份的符号链接"), after);
    result.backupName = backupName;
    result.previousTarget = before.linkTarget;
    result.resultingTarget = originalBackupTarget;
    result.savedCurrentAs = savedName;
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = after.directoryMode == 0555;
    result.warnings = warnings.copy;
    return result;
}

CSOperationResult *CSDeleteBackups(NSString *directoryPath,
                                   NSString *linkName,
                                   NSArray<NSString *> *backupNames)
{
    NSString *directory = WQCanonicalVarPath(directoryPath ?: @"");
    if (!CSValidLinkName(linkName)) {
        return CSMakeResult(NO, CSLocalized(@"engine.error.invalid_slot_link", @"不支持的卡槽链接名"), CSInspectWorkspace(directory, CSCarrier1LinkName));
    }
    CSWorkspaceStatus *before = CSInspectWorkspace(directory, linkName);
    if (!before.accessReady) {
        return CSMakeResult(NO, before.accessError ?: CSLocalized(@"engine.error.no_access", @"没有 BundleLinks 的访问权限"), before);
    }
    if (before.linkKind != CSLinkKindSymbolicLink) {
        return CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.delete_requires_live_link", @"当前 %@ 缺失或不是符号链接，请先恢复配置，再删除备份"), linkName], before);
    }

    NSOrderedSet<NSString *> *names = [NSOrderedSet orderedSetWithArray:backupNames ?: @[]];
    if (!names.count) return CSMakeResult(NO, CSLocalized(@"engine.error.delete_none_selected", @"没有选择要删除的备份"), before);
    NSSet<NSString *> *listed = [NSSet setWithArray:[before.backups valueForKey:@"name"]];
    for (NSString *name in names) {
        if (![listed containsObject:name]) {
            return CSMakeResult(NO, CSLocalized(@"engine.error.delete_not_listed", @"找不到这个备份，或它已经不是有效的符号链接；未删除任何备份"), before);
        }
    }

    unsigned int originalMode = before.directoryMode;
    BOOL wasLocked = (originalMode & S_IWUSR) == 0;
    if (wasLocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, (originalMode & 0777) | S_IWUSR, &permissionError)) {
            CSOperationResult *result = CSMakeResult(NO, [NSString stringWithFormat:CSLocalized(@"engine.error.temp_unlock_failed", @"无法临时解锁目录：%@"), permissionError ?: @"unknown"], before);
            result.temporaryUnlockFailed = YES;
            return result;
        }
    }

    NSUInteger deleted = 0;
    NSMutableArray<NSString *> *warnings = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *path = [directory stringByAppendingPathComponent:name];
        NSString *error = nil;
        struct stat st;
        if (!CSLstat(path, &st)) {
            error = CSErrorText(errno);
        } else if (!S_ISLNK(st.st_mode)) {
            error = CSLocalized(@"engine.error.not_symlink_anymore", @"已经不是符号链接");
        } else if (wq_delete_expecting(path, wq_identity_for_stat(&st), &error)) {
            deleted++;
            continue;
        }
        [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.delete_item_failed", @"%@ 未能删除：%@"), name, error ?: @"unknown"]];
    }
    BOOL ok = deleted == names.count;

    if (wasLocked) {
        NSString *permissionError = nil;
        if (!CSSetDirectoryMode(directory, originalMode & 0777, &permissionError)) {
            [warnings addObject:[NSString stringWithFormat:CSLocalized(@"engine.warn.delete_relock_failed", @"恢复目录权限失败，BundleLinks 目前没有锁定：%@"), permissionError ?: @"unknown"]];
        }
    }

    CSWorkspaceStatus *after = CSInspectWorkspace(directory, linkName);
    NSString *message = ok ? [NSString stringWithFormat:CSLocalized(@"engine.success.deleted_all", @"已删除 %lu 份备份"), (unsigned long)deleted]
                           : [NSString stringWithFormat:CSLocalized(@"engine.error.deleted_partial", @"已删除 %lu 份备份，%lu 份未能删除"),
                              (unsigned long)deleted, (unsigned long)(names.count - deleted)];
    CSOperationResult *result = CSMakeResult(ok, message, after);
    result.directoryModeBefore = originalMode;
    result.directoryModeAfter = after.directoryMode;
    result.lockedAfter = (after.directoryMode & 0222) == 0;
    result.warnings = warnings.copy;
    return result;
}

NSArray<NSString *> *CSListCarrierBundles(NSString *bundlesDirectory)
{
    NSMutableArray<NSString *> *named = [NSMutableArray array];
    NSMutableArray<NSString *> *numeric = [NSMutableArray array];
    NSArray<NSString *> *names = wq_list(bundlesDirectory, NULL);
    if (!names) return nil;
    for (NSString *name in [names sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]) {
        if ([name hasSuffix:@".bundle"]) [named addObject:name];
        else if (name.length >= 5 && isdigit([name characterAtIndex:0])) [numeric addObject:name];
    }
    return [named arrayByAddingObjectsFromArray:numeric];
}

NSDictionary<NSString *, NSString *> *CSCarrierBundleIndex(NSString *bundlesDirectory)
{
    NSArray<NSString *> *names = CSListCarrierBundles(bundlesDirectory);
    if (!names) return nil;
    NSMutableDictionary<NSString *, NSString *> *index = [NSMutableDictionary dictionary];
    for (NSString *name in names) {
        if (![name hasSuffix:@".bundle"]) index[name] = [bundlesDirectory stringByAppendingPathComponent:name];
    }
    if (index.count) return index;

    // Without numeric entries, each bundle's carrier.plist names its SIMs.
    for (NSString *name in names) {
        @autoreleasepool {
            NSString *path = [bundlesDirectory stringByAppendingPathComponent:name];
            NSData *data = wq_read([path stringByAppendingPathComponent:@"carrier.plist"], 4 * 1024 * 1024, NULL);
            id plist = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
            id sims = [plist isKindOfClass:NSDictionary.class] ? plist[@"SupportedSIMs"] : nil;
            if (![sims isKindOfClass:NSArray.class]) continue;
            for (id sim in sims) {
                if ([sim isKindOfClass:NSString.class] && !index[sim]) index[sim] = path;
            }
        }
    }
    return index;
}

static CSDefaultCandidate *CSMakeCandidate(NSString *path)
{
    CSDefaultCandidate *candidate = [CSDefaultCandidate new];
    candidate.path = path;
    candidate.bundleName = CSReadLink(path).lastPathComponent;
    return candidate;
}

/// Bundle entries pad GID1 with F, and so do the SIMs themselves.
static NSString *CSTrimmedGID(NSString *gid)
{
    NSString *value = gid.uppercaseString;
    while ([value hasSuffix:@"F"]) value = [value substringToIndex:value.length - 1];
    return value;
}

NSArray<CSDefaultCandidate *> *CSDefaultCandidates(NSString *bundlesDirectory,
                                                   NSString *plmn,
                                                   NSString *gid1,
                                                   BOOL *verified)
{
    if (verified) *verified = NO;
    NSCharacterSet *nonDigits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    if ((plmn.length != 5 && plmn.length != 6) ||
        [plmn rangeOfCharacterFromSet:nonDigits].location != NSNotFound) return @[];

    NSDictionary<NSString *, NSString *> *index = CSCarrierBundleIndex(bundlesDirectory);
    if (!index) {
        // The sandbox can hide /System. Offer the standard path unverified.
        CSDefaultCandidate *candidate = CSMakeCandidate([bundlesDirectory stringByAppendingPathComponent:plmn]);
        struct stat st;
        if (verified) *verified = CSLstat(candidate.path, &st);
        return @[candidate];
    }
    if (verified) *verified = YES;

    NSString *variantPrefix = [plmn stringByAppendingString:@"_"];
    NSString *gidPrefix = [plmn stringByAppendingString:@"_GID1-"];
    NSString *simGID = CSTrimmedGID(gid1 ?: @"");
    NSMutableArray<NSString *> *variants = [NSMutableArray array];
    NSString *best = nil;
    NSUInteger bestLength = 0;
    for (NSString *name in [index.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![name hasPrefix:variantPrefix]) continue;
        [variants addObject:name];
        if (![name hasPrefix:gidPrefix]) continue;
        NSString *entryGID = CSTrimmedGID([name substringFromIndex:gidPrefix.length]);
        if (entryGID.length > bestLength && [simGID hasPrefix:entryGID]) {
            best = name;
            bestLength = entryGID.length;
        }
    }
    if (best) return @[CSMakeCandidate(index[best])];

    NSMutableArray<CSDefaultCandidate *> *result = [NSMutableArray array];
    if (index[plmn]) [result addObject:CSMakeCandidate(index[plmn])];
    for (NSString *name in variants) {
        if (![[result valueForKey:@"path"] containsObject:index[name]]) [result addObject:CSMakeCandidate(index[name])];
    }
    return result;
}

NSString *CSDisplayNameForTarget(NSString *target)
{
    if (!target.length) return CSLocalized(@"carrier.unknown.short", @"未知配置");
    NSString *trimmed = [target hasSuffix:@"/"] ? [target substringToIndex:target.length - 1] : target;
    NSString *name = trimmed.lastPathComponent;
    if ([name isEqualToString:@"46000"] || [name isEqualToString:@"CMCC_cn.bundle"]) return CSLocalized(@"carrier.cmcc.title", @"中国移动 CMCC");
    if ([name isEqualToString:@"45412"] || [name isEqualToString:@"CMCC_hk.bundle"]) return @"CMHK";
    if ([name isEqualToString:@"45501"] || [name isEqualToString:@"CTM_mo.bundle"]) return @"CTM";
    if ([name isEqualToString:@"NonPublicNetwork.bundle"]) return @"NonPublicNetwork";
    return name.length ? name : trimmed;
}
