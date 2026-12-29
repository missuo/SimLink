#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString * const CSCarrierBundleLinksPath;
FOUNDATION_EXPORT NSString * const CSCarrier1LinkName;
FOUNDATION_EXPORT NSString * const CSCarrier2LinkName;
FOUNDATION_EXPORT NSString * const CSCMCCBundlePath;
FOUNDATION_EXPORT NSString * const CSCMCCNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCMHKBundlePath;
FOUNDATION_EXPORT NSString * const CSCMHKNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSCTMBundlePath;
FOUNDATION_EXPORT NSString * const CSCTMNamedBundlePath;
FOUNDATION_EXPORT NSString * const CSNonPublicBundlePath;
FOUNDATION_EXPORT NSString * const CSSystemCarrierBundlesPath;

typedef NS_ENUM(NSInteger, CSLinkKind) {
    CSLinkKindMissing = 0,
    CSLinkKindSymbolicLink,
    CSLinkKindDirectory,
    CSLinkKindRegularFile,
    CSLinkKindOther,
};

typedef NS_ENUM(NSInteger, CSAccessMode) {
    CSAccessModeUnavailable = 0,
    CSAccessModeDirect,
    CSAccessModeWorseQuery,
    CSAccessModeHotdog,
};

@interface CSBackupItem : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *target;
/// YES for names this app generates, NO for backups made by hand.
@property (nonatomic, assign) BOOL automatic;
/// YES for the link the system had set before SimLink changed it. Never pruned
/// by later switches; only a newer original replaces it.
@property (nonatomic, assign) BOOL original;
/// When the link got its backup name (the inode change time).
@property (nonatomic, assign) time_t savedAt;
@end

/// A built-in bundle that may be the default for a SIM.
@interface CSDefaultCandidate : NSObject
@property (nonatomic, copy) NSString *path;
/// The named bundle a numeric entry links to, when it can be read.
@property (nonatomic, copy, nullable) NSString *bundleName;
@end

@interface CSWorkspaceStatus : NSObject
@property (nonatomic, copy) NSString *directoryPath;
@property (nonatomic, assign) BOOL directoryExists;
@property (nonatomic, assign) BOOL directoryReadable;
@property (nonatomic, assign) BOOL accessReady;
@property (nonatomic, assign) CSAccessMode accessMode;
@property (nonatomic, copy, nullable) NSString *accessError;
@property (nonatomic, copy) NSString *directoryModeString;
@property (nonatomic, assign) unsigned int directoryMode;
@property (nonatomic, assign) CSLinkKind linkKind;
@property (nonatomic, copy, nullable) NSString *linkTarget;
@property (nonatomic, assign) BOOL linkTargetExists;
@property (nonatomic, assign) BOOL linkTargetIsDirectory;
/// This slot's backup symlinks, newest first.
@property (nonatomic, copy) NSArray<CSBackupItem *> *backups;
@property (nonatomic, copy) NSString *hotdogStatus;
@property (nonatomic, assign) NSInteger hotdogCarrierState;
@property (nonatomic, assign) BOOL worseQueryAvailable;
@property (nonatomic, copy, nullable) NSString *appGroupIdentifier;
@property (nonatomic, copy) NSString *linkName;
@end

@interface CSOperationResult : NSObject
@property (nonatomic, assign) BOOL ok;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, strong, nullable) CSWorkspaceStatus *status;
@property (nonatomic, copy, nullable) NSString *backupName;
@property (nonatomic, copy, nullable) NSString *previousTarget;
@property (nonatomic, copy, nullable) NSString *resultingTarget;
@property (nonatomic, assign) unsigned int directoryModeBefore;
@property (nonatomic, assign) unsigned int directoryModeAfter;
@property (nonatomic, assign) BOOL lockedAfter;
@property (nonatomic, assign) BOOL rollbackAttempted;
@property (nonatomic, assign) BOOL rollbackSucceeded;
@property (nonatomic, assign) BOOL temporaryUnlockFailed;
@property (nonatomic, copy, nullable) NSString *savedCurrentAs;
@property (nonatomic, copy) NSArray<NSString *> *warnings;
@end

/// Reads one slot's live state (Carrier1Bundle.bundle or Carrier2Bundle.bundle)
/// without changing anything.
FOUNDATION_EXPORT CSWorkspaceStatus *CSInspectWorkspace(NSString *directoryPath,
                                                        NSString *linkName);

/// Backs up linkName, creates a symlink to target, verifies it, and optionally
/// removes every write bit from the BundleLinks directory. After a verified
/// switch only the newest automatic backup of this slot is kept.
FOUNDATION_EXPORT CSOperationResult *CSSwitchLink(NSString *directoryPath,
                                                   NSString *linkName,
                                                   NSString *target,
                                                   NSString *backupName,
                                                   BOOL lockDirectory);

/// Resolves the first existing candidate (numeric and named bundle layouts
/// vary between iOS releases) and switches to it.
FOUNDATION_EXPORT NSString *_Nullable CSTargetPathFromCandidates(NSArray<NSString *> *candidates);
FOUNDATION_EXPORT CSOperationResult *CSSwitchLinkToCandidates(NSString *directoryPath,
                                                               NSString *linkName,
                                                               NSArray<NSString *> *targetCandidates,
                                                               NSString *backupName,
                                                               BOOL lockDirectory);

/// Locks/unlocks just the BundleLinks directory (0555 / owner-writable).
FOUNDATION_EXPORT CSOperationResult *CSSetBundleLinksLocked(NSString *directoryPath,
                                                           BOOL locked,
                                                           NSString *linkName);

/// Restores one of the backup symlinks found by CSInspectWorkspace. The
/// currently active link is kept under a generated name and becomes the slot's
/// only automatic backup. Hand-made backups are never removed. The directory mode
/// is restored to restoreDirectoryMode after the operation.
FOUNDATION_EXPORT CSOperationResult *CSRestoreBackup(NSString *directoryPath,
                                                     NSString *linkName,
                                                     NSString *backupName,
                                                     unsigned int restoreDirectoryMode);

/// Same as CSRestoreBackup. With currentIsOriginal the link being replaced is
/// kept as the slot's original backup instead of an automatic one.
FOUNDATION_EXPORT CSOperationResult *CSRestoreBackupKeepingOriginal(NSString *directoryPath,
                                                                    NSString *linkName,
                                                                    NSString *backupName,
                                                                    unsigned int restoreDirectoryMode,
                                                                    BOOL currentIsOriginal);

/// Backup names with this prefix are treated as the slot's original backup.
FOUNDATION_EXPORT NSString *CSOriginalBackupPrefix(NSString *linkName);

/// Finds the built-in bundles for a SIM's home MCC+MNC (5 or 6 digits). MVNOs
/// share the host network's code and are told apart by entries such as
/// "23410_GID1-67FFFF". A matching gid1 gives exactly one result; otherwise every
/// possible entry is returned for the user to choose from. verified is NO when
/// the folder is not readable and the path could not be checked.
FOUNDATION_EXPORT NSArray<CSDefaultCandidate *> *CSDefaultCandidates(NSString *bundlesDirectory,
                                                                    NSString *plmn,
                                                                    NSString *_Nullable gid1,
                                                                    BOOL *_Nullable verified);

/// Names in the built-in bundle folder, named bundles first, then numeric
/// entries. nil when the folder is not readable.
FOUNDATION_EXPORT NSArray<NSString *> *_Nullable CSListCarrierBundles(NSString *bundlesDirectory);

/// Maps SIM entries such as "23410" to bundle paths. Uses the folder's numeric
/// entries, or each bundle's SupportedSIMs on iOS versions without them. nil
/// when the folder is not readable.
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> *_Nullable CSCarrierBundleIndex(NSString *bundlesDirectory);

/// Deletes the named backup symlinks of one slot, automatic or hand-made. The
/// carrier bundles they point to are never touched. Nothing is deleted when a
/// name is not a listed backup, or when the live link is missing or not a
/// symlink, because a backup is then the only way back. A locked directory is
/// unlocked for the deletion and gets its mode back afterwards.
FOUNDATION_EXPORT CSOperationResult *CSDeleteBackups(NSString *directoryPath,
                                                     NSString *linkName,
                                                     NSArray<NSString *> *backupNames);

/// Human-readable description of a carrier path, used by the UI.
FOUNDATION_EXPORT NSString *CSDisplayNameForTarget(NSString *_Nullable target);

/// Asks the private CoreTelephony subscription API for the SIM slot currently
/// providing cellular data. Keys: slot (1/2, or 0 when unknown), source, detail.
FOUNDATION_EXPORT NSDictionary<NSString *, id> *CSDetectActiveDataSlot(void);

/// Home MCC+MNC (key plmn) and, when available, gid1 of the SIM now in the slot.
/// nil when iOS does not let this app read it, which is common when sideloaded.
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> *_Nullable CSReadSIMIdentity(NSInteger slot);

NS_ASSUME_NONNULL_END
