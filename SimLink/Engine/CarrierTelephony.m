#import "CarrierEngine.h"

#import <objc/runtime.h>

// CoreTelephonyClient is a private-but-shipped CoreTelephony class. The public
// CTCarrier API has returned placeholder values (-- / 65535) since iOS 16.4,
// so its subscription API is the only way to learn which SIM slot is used for
// cellular data. All selectors are probed at runtime and failures are reported
// as "unknown" rather than crashing.
@interface CSCTClient : NSObject
- (id)getCurrentDataSubscriptionContextSync:(NSError **)error;
- (id)getSubscriptionInfoWithError:(NSError **)error;
- (id)copyMobileSubscriberCountryCode:(id)context error:(NSError **)error NS_RETURNS_RETAINED;
- (id)copyMobileSubscriberNetworkCode:(id)context error:(NSError **)error NS_RETURNS_RETAINED;
- (id)copyGid1:(id)context error:(NSError **)error NS_RETURNS_RETAINED;
@end

static NSInteger CSIntegerValue(id value)
{
    if ([value isKindOfClass:NSNumber.class]) return [value integerValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value integerValue];
    return 0;
}

static NSInteger CSContextSlot(id context)
{
    if (!context) return 0;
    @try {
        return CSIntegerValue([context valueForKey:@"slotID"]);
    } @catch (__unused NSException *exception) {
        return 0;
    }
}

static BOOL CSContextPresent(id context)
{
    if (!context) return NO;
    @try {
        id value = [context valueForKey:@"isSimPresent"];
        if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    } @catch (__unused NSException *exception) {
        return NO;
    }
    return YES;
}

static BOOL CSContextPrefersData(id context)
{
    if (!context) return NO;
    @try {
        id value = [context valueForKey:@"userDataPreferred"];
        if ([value isKindOfClass:NSNumber.class]) return [value boolValue];
    } @catch (__unused NSException *exception) {
        return NO;
    }
    return NO;
}

static NSDictionary<NSString *, id> *CSDetectionResult(NSInteger slot, NSString *source, NSString *detail)
{
    return @{@"slot": @(slot), @"source": source ?: @"", @"detail": detail ?: @""};
}

// Walk descriptors and their container wrappers. The public factory used in
// diagnostics is `CTServiceDescriptorContainer.descriptors`; a container may
// therefore appear in the list instead of the descriptor itself.
static NSInteger CSFindDescriptorSlot(id node, NSString *serviceIdentifier, NSUInteger depth)
{
    if (!node || depth > 6) return 0;
    if ([node isKindOfClass:NSDictionary.class]) {
        for (id key in (NSDictionary *)node) {
            NSInteger slot = CSFindDescriptorSlot(key, serviceIdentifier, depth + 1);
            if (slot) return slot;
            slot = CSFindDescriptorSlot(((NSDictionary *)node)[key], serviceIdentifier, depth + 1);
            if (slot) return slot;
        }
        return 0;
    }
    if ([node isKindOfClass:NSArray.class]) {
        for (id child in (NSArray *)node) {
            NSInteger slot = CSFindDescriptorSlot(child, serviceIdentifier, depth + 1);
            if (slot) return slot;
        }
        return 0;
    }
    if ([node isKindOfClass:NSSet.class]) {
        for (id child in (NSSet *)node) {
            NSInteger slot = CSFindDescriptorSlot(child, serviceIdentifier, depth + 1);
            if (slot) return slot;
        }
        return 0;
    }
    if ([node isKindOfClass:NSString.class] || [node isKindOfClass:NSNumber.class] ||
        [node isKindOfClass:NSData.class]) return 0;

    @try {
        id identifier = [node valueForKey:@"identifier"];
        if ([identifier isKindOfClass:NSString.class] &&
            [(NSString *)identifier isEqualToString:serviceIdentifier]) {
            NSInteger slot = CSIntegerValue([node valueForKey:@"instance"]);
            if (slot == 1 || slot == 2) return slot;
        }
    } @catch (__unused NSException *exception) {
        // A container has no identifier; look inside it below.
    }
    @try {
        id children = [node valueForKey:@"descriptors"];
        if (children && children != node) return CSFindDescriptorSlot(children, serviceIdentifier, depth + 1);
    } @catch (__unused NSException *exception) {
        // Not a container.
    }
    return 0;
}

static NSInteger CSInstanceSlotFromServiceIdentifier(NSString *serviceIdentifier)
{
    if (serviceIdentifier.length != 16) return 0;
    NSCharacterSet *nonHex = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    if ([serviceIdentifier rangeOfCharacterFromSet:nonHex].location != NSNotFound) return 0;
    unsigned int value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:[serviceIdentifier substringFromIndex:8]];
    if (![scanner scanHexInt:&value] || !scanner.isAtEnd) return 0;
    return (value == 1 || value == 2) ? (NSInteger)value : 0;
}

// CTTelephonyNetworkInfo also exposes a private `descriptors` list. A
// descriptor's `instance` is the SIM slot and `identifier` matches the public
// dataServiceIdentifier. Unlike CTCarrier, dataServiceIdentifier is still
// populated on modern iOS. This gives a second route that does not need the
// CoreTelephonyClient XPC call.
static NSInteger CSDescriptorSlotFromCurrentDataService(NSString **outSource)
{
    if (outSource) *outSource = nil;
    Class infoClass = NSClassFromString(@"CTTelephonyNetworkInfo");
    if (!infoClass) return 0;
    id info = nil;
    @try {
        info = [[infoClass alloc] init];
        id serviceIdentifier = [info valueForKey:@"dataServiceIdentifier"];
        if (![serviceIdentifier isKindOfClass:NSString.class] ||
            [(NSString *)serviceIdentifier length] == 0) return 0;

        id descriptors = [info valueForKey:@"descriptors"];
        NSInteger slot = CSFindDescriptorSlot(descriptors, serviceIdentifier, 0);
        if (slot == 1 || slot == 2) {
            if (outSource) *outSource = @"network-info-descriptor";
            return slot;
        }
        slot = CSInstanceSlotFromServiceIdentifier(serviceIdentifier);
        if (slot == 1 || slot == 2) {
            if (outSource) *outSource = @"service-identifier-instance";
            return slot;
        }
    } @catch (__unused NSException *exception) {
        return 0;
    }
    return 0;
}

NSDictionary<NSString *, id> *CSDetectActiveDataSlot(void)
{
    NSMutableArray<NSString *> *failures = [NSMutableArray array];
    Class clientClass = NSClassFromString(@"CoreTelephonyClient");
    id client = nil;
    if (!clientClass) {
        [failures addObject:@"CoreTelephonyClient unavailable"];
    } else {
        @try {
            client = [[clientClass alloc] init];
        } @catch (NSException *exception) {
            [failures addObject:[NSString stringWithFormat:@"client init: %@", exception.reason ?: @"exception"]];
        }
        if (!client) [failures addObject:@"CoreTelephonyClient init returned nil"];
    }

    if (client) {
        NSError *error = nil;
        id currentContext = nil;
        @try {
            currentContext = [(CSCTClient *)client getCurrentDataSubscriptionContextSync:&error];
        } @catch (NSException *exception) {
            [failures addObject:[NSString stringWithFormat:@"current-data: %@", exception.reason ?: @"exception"]];
        }
        NSInteger currentSlot = CSContextSlot(currentContext);
        if ((currentSlot == 1 || currentSlot == 2) && CSContextPresent(currentContext)) {
            return CSDetectionResult(currentSlot, @"current-data-context", @"");
        }
        if (error) [failures addObject:[NSString stringWithFormat:@"current-data: %@", error.localizedDescription ?: @"error"]];

        // Fallback: inspect the subscription list and trust its data-preferred flag.
        error = nil;
        id subscriptionInfo = nil;
        @try {
            subscriptionInfo = [(CSCTClient *)client getSubscriptionInfoWithError:&error];
        } @catch (NSException *exception) {
            [failures addObject:[NSString stringWithFormat:@"subscriptions: %@", exception.reason ?: @"exception"]];
        }
        if (error) [failures addObject:[NSString stringWithFormat:@"subscriptions: %@", error.localizedDescription ?: @"error"]];

        NSArray *subscriptions = nil;
        @try {
            id value = [subscriptionInfo valueForKey:@"subscriptions"];
            if ([value isKindOfClass:NSArray.class]) subscriptions = value;
            else if ([value isKindOfClass:NSSet.class]) subscriptions = [(NSSet *)value allObjects];
            else if ([value isKindOfClass:NSDictionary.class]) subscriptions = [(NSDictionary *)value allValues];
        } @catch (__unused NSException *exception) {
            subscriptions = nil;
        }

        NSInteger presentCount = 0;
        NSInteger onlyPresentSlot = 0;
        for (id context in subscriptions) {
            NSInteger slot = CSContextSlot(context);
            if (slot != 1 && slot != 2) continue;
            if (!CSContextPresent(context)) continue;
            presentCount++;
            onlyPresentSlot = slot;
            if (CSContextPrefersData(context)) {
                return CSDetectionResult(slot, @"data-preferred-subscription", @"");
            }
        }

        if (presentCount == 1) {
            return CSDetectionResult(onlyPresentSlot, @"single-present-subscription", @"");
        }
        if (presentCount > 1) [failures addObject:@"multiple subscriptions, no data-preferred flag"];
    }

    NSString *descriptorSource = nil;
    NSInteger descriptorSlot = CSDescriptorSlotFromCurrentDataService(&descriptorSource);
    if (descriptorSlot == 1 || descriptorSlot == 2) {
        return CSDetectionResult(descriptorSlot, descriptorSource ?: @"network-info-descriptor", @"");
    }

    return CSDetectionResult(0, @"unknown", failures.count ? [failures componentsJoinedByString:@"; "] : @"no data subscription context");
}

static NSString *_Nullable CSHomePLMN(id mccValue, id mncValue)
{
    NSString *mcc = [mccValue isKindOfClass:NSNumber.class] ? [mccValue stringValue] : mccValue;
    NSString *mnc = [mncValue isKindOfClass:NSNumber.class] ? [mncValue stringValue] : mncValue;
    if (![mcc isKindOfClass:NSString.class] || ![mnc isKindOfClass:NSString.class]) return nil;
    if (mnc.length == 1) mnc = [@"0" stringByAppendingString:mnc];
    // 65535 is the placeholder CTCarrier returns since iOS 16.4.
    if (mcc.length != 3 || mnc.length < 2 || mnc.length > 3) return nil;
    NSString *plmn = [mcc stringByAppendingString:mnc];
    NSCharacterSet *nonDigits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    return [plmn rangeOfCharacterFromSet:nonDigits].location == NSNotFound ? plmn : nil;
}

static NSString *_Nullable CSHexGID(id value)
{
    if ([value isKindOfClass:NSString.class]) return value;
    if (![value isKindOfClass:NSData.class]) return nil;
    NSMutableString *hex = [NSMutableString string];
    const unsigned char *bytes = [value bytes];
    for (NSUInteger i = 0; i < [(NSData *)value length]; i++) [hex appendFormat:@"%02X", bytes[i]];
    return hex;
}

NSDictionary<NSString *, NSString *> *CSReadSIMIdentity(NSInteger slot)
{
    @try {
        CSCTClient *client = [[NSClassFromString(@"CoreTelephonyClient") alloc] init];
        id subscriptions = [[client getSubscriptionInfoWithError:NULL] valueForKey:@"subscriptions"];
        if ([subscriptions isKindOfClass:NSArray.class] || [subscriptions isKindOfClass:NSSet.class]) {
            for (id context in subscriptions) {
                if (CSContextSlot(context) != slot) continue;
                NSString *plmn = CSHomePLMN([client copyMobileSubscriberCountryCode:context error:NULL],
                                            [client copyMobileSubscriberNetworkCode:context error:NULL]);
                if (!plmn) continue;
                NSString *gid1 = nil;
                @try {
                    gid1 = CSHexGID([client copyGid1:context error:NULL]);
                } @catch (__unused NSException *exception) {
                    // Older iOS versions may lack copyGid1.
                }
                return gid1.length ? @{@"plmn": plmn, @"gid1": gid1} : @{@"plmn": plmn};
            }
        }
    } @catch (__unused NSException *exception) {
        // Fall through to the public API.
    }

    // CTCarrier still has real values before iOS 16.4.
    @try {
        id info = [[NSClassFromString(@"CTTelephonyNetworkInfo") alloc] init];
        NSDictionary *providers = [info valueForKey:@"serviceSubscriberCellularProviders"];
        for (NSString *service in providers) {
            if (CSInstanceSlotFromServiceIdentifier(service) != slot) continue;
            NSString *plmn = CSHomePLMN([providers[service] valueForKey:@"mobileCountryCode"],
                                        [providers[service] valueForKey:@"mobileNetworkCode"]);
            if (plmn) return @{@"plmn": plmn};
        }
    } @catch (__unused NSException *exception) {
        return nil;
    }
    return nil;
}
