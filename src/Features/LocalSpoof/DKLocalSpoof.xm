//
//  DKLocalSpoof.xm
//  本地趣味伪装套件（D6 主页数据伪装、D7 MCN/实名标签、D8 作品数据伪装、D9 火花天数伪装、D11 位置卡片伪造）。
//  全量使用 ObjC Runtime 动态返回类型校验，杜绝 NSNumber* 与基本整数类型不匹配导致的 ARC 闪退。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdlib.h>

@interface AWEIMStreakInfoModel : NSObject
@end

@interface AWEIMLocationMessage : NSObject
@end

@interface AWEUserHomeViewControllerV2 : UIViewController
@end

static NSString *gDKCachedCurrentUserID = nil;
static NSString *gDKCachedCurrentSecUID = nil;

// 类型安全的对象 getter 调用（严禁使用 KVC，避免递归或基本类型崩溃）
static id DKSafeObjGetter(id obj, const char *selName) {
    if (!obj || !selName) return nil;
    SEL sel = sel_registerName(selName);
    Class cls = object_getClass(obj);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return nil;
    char *retType = method_copyReturnType(m);
    BOOL isObj = (retType && retType[0] == '@');
    if (retType) free(retType);
    if (!isObj) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static NSString *DKSafeStringProp(id obj, const char *selName) {
    id v = DKSafeObjGetter(obj, selName);
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return (NSString *)v;
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
    return nil;
}

static void DKRefreshCurrentAccountIDsIfNeeded(void) {
    if (gDKCachedCurrentUserID.length || gDKCachedCurrentSecUID.length) return;
    // 方式 1：TIMXCurrentUserManager（抖音 IM 层常驻单例）
    @try {
        Class timxCls = NSClassFromString(@"TIMXCurrentUserManager");
        id mgr = nil;
        if ([timxCls respondsToSelector:@selector(sharedInstance)]) mgr = ((id (*)(id, SEL))objc_msgSend)(timxCls, @selector(sharedInstance));
        else if ([timxCls respondsToSelector:@selector(sharedManager)]) mgr = ((id (*)(id, SEL))objc_msgSend)(timxCls, @selector(sharedManager));
        if (mgr) {
            NSString *aid = DKSafeStringProp(mgr, "currentAccountID");
            NSString *sid = DKSafeStringProp(mgr, "currentAccountSecID");
            if (aid.length) gDKCachedCurrentUserID = [aid copy];
            if (sid.length) gDKCachedCurrentSecUID = [sid copy];
        }
    } @catch (__unused NSException *e) {}
    // 方式 2：AWEAccountManager / AWEUserService
    if (!gDKCachedCurrentUserID.length) {
        for (NSString *clsName in @[@"AWEAccountManager", @"AWEUserService"]) {
            Class cls = NSClassFromString(clsName);
            if (!cls) continue;
            @try {
                id mgr = nil;
                if ([cls respondsToSelector:@selector(sharedInstance)]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance));
                else if ([cls respondsToSelector:@selector(sharedManager)]) mgr = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedManager));
                id curUser = DKSafeObjGetter(mgr, "currentLoginUser") ?: DKSafeObjGetter(mgr, "currentUser");
                if (curUser) {
                    NSString *uid = DKSafeStringProp(curUser, "userID");
                    NSString *sec = DKSafeStringProp(curUser, "secUid");
                    if (uid.length) gDKCachedCurrentUserID = [uid copy];
                    if (sec.length) gDKCachedCurrentSecUID = [sec copy];
                    break;
                }
            } @catch (__unused NSException *e) {}
        }
    }
}

static BOOL DKIsCurrentLoginUser(id userModel) {
    if (!userModel) return NO;
    // 先查直接布尔方法（严格校验返回类型为 B/c 才调用）
    static const char *const kBoolSels[] = {"isMe", "isCurrentUser", "isCurrentLoginUser"};
    Class cls = object_getClass(userModel);
    for (size_t i = 0; i < sizeof(kBoolSels) / sizeof(kBoolSels[0]); i++) {
        SEL sel = sel_registerName(kBoolSels[i]);
        Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
        if (!m) continue;
        char *retType = method_copyReturnType(m);
        BOOL isBool = (retType && (retType[0] == 'B' || retType[0] == 'c'));
        if (retType) free(retType);
        if (!isBool) continue;
        @try {
            if (((BOOL (*)(id, SEL))objc_msgSend)(userModel, sel)) return YES;
        } @catch (__unused NSException *e) {}
    }
    DKRefreshCurrentAccountIDsIfNeeded();
    NSString *uid = DKSafeStringProp(userModel, "userID");
    if (uid.length && gDKCachedCurrentUserID.length && [uid isEqualToString:gDKCachedCurrentUserID]) return YES;
    NSString *sec = DKSafeStringProp(userModel, "secUid");
    if (sec.length && gDKCachedCurrentSecUID.length && [sec isEqualToString:gDKCachedCurrentSecUID]) return YES;
    return NO;
}

static NSString *DKTrimmedPrefString(NSString *key) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (!raw.length) return nil;
    NSString *t = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

static NSArray<NSString *> *DKPipeParts(NSString *key) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (!raw.length) return nil;
    return [raw componentsSeparatedByString:@"|"];
}

static NSString *DKPartAt(NSArray<NSString *> *parts, NSUInteger idx) {
    if (idx >= parts.count) return nil;
    NSString *t = [parts[idx] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

#pragma mark - 类型安全的 Runtime 动态 Hook 安装器

static void DKHookStringGetter(Class cls, const char *selName, NSString *(^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    BOOL isObj = (retType && retType[0] == '@');
    if (retType) free(retType);
    if (!isObj) return;

    __block IMP origIMP = NULL;
    IMP newIMP = imp_implementationWithBlock(^id(id selfObj) {
        NSString *overrideVal = provider(selfObj);
        if (overrideVal.length) return overrideVal;
        return origIMP ? ((id (*)(id, SEL))origIMP)(selfObj, sel) : nil;
    });
    origIMP = method_setImplementation(m, newIMP);
}

static void DKHookNumberGetter(Class cls, const char *selName, NSNumber *(^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    char t = retType ? retType[0] : '\0';
    if (retType) free(retType);

    if (t == '@') {
        __block IMP origIMP = NULL;
        IMP newIMP = imp_implementationWithBlock(^id(id selfObj) {
            NSNumber *overrideVal = provider(selfObj);
            if (overrideVal) return overrideVal;
            return origIMP ? ((id (*)(id, SEL))origIMP)(selfObj, sel) : nil;
        });
        origIMP = method_setImplementation(m, newIMP);
    } else if (t == 'q' || t == 'Q' || t == 'l' || t == 'L' || t == 'i' || t == 'I' || t == 's' || t == 'S') {
        __block IMP origIMP = NULL;
        IMP newIMP = imp_implementationWithBlock(^long long(id selfObj) {
            NSNumber *overrideVal = provider(selfObj);
            if (overrideVal) return [overrideVal longLongValue];
            return origIMP ? ((long long (*)(id, SEL))origIMP)(selfObj, sel) : 0;
        });
        origIMP = method_setImplementation(m, newIMP);
    }
}

static void DKHookBoolGetter(Class cls, const char *selName, BOOL (^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    BOOL isBool = (retType && (retType[0] == 'B' || retType[0] == 'c'));
    if (retType) free(retType);
    if (!isBool) return;

    __block IMP origIMP = NULL;
    IMP newIMP = imp_implementationWithBlock(^BOOL(id selfObj) {
        if (provider(selfObj)) return YES;
        return origIMP ? ((BOOL (*)(id, SEL))origIMP)(selfObj, sel) : NO;
    });
    origIMP = method_setImplementation(m, newIMP);
}

static void DKInstallLocalSpoofRuntimeHooks(void) {
    Class userCls = NSClassFromString(@"AWEUserModel");
    if (userCls) {
        DKHookStringGetter(userCls, "nickname", ^NSString *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                return DKTrimmedPrefString(DKKeySpoofProfileNickname);
            }
            return nil;
        });
        DKHookStringGetter(userCls, "uniqueID", ^NSString *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                return DKTrimmedPrefString(DKKeySpoofProfileUniqueID);
            }
            return nil;
        });
        DKHookStringGetter(userCls, "shortID", ^NSString *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                return DKTrimmedPrefString(DKKeySpoofProfileUniqueID);
            }
            return nil;
        });

        NSNumber *(^likesBlock)(id) = ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileLikes);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        };
        DKHookNumberGetter(userCls, "totalFavorited", likesBlock);
        DKHookNumberGetter(userCls, "favoritedCount", likesBlock);

        NSNumber *(^friendsBlock)(id) = ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFriends);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        };
        DKHookNumberGetter(userCls, "friendsCount", friendsBlock);
        DKHookNumberGetter(userCls, "friendCount", friendsBlock);

        DKHookNumberGetter(userCls, "followingCount", ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFollowing);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookNumberGetter(userCls, "followerCount", ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFollowers);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });

        NSString *(^mcnBlock)(id) = ^NSString *(id obj) {
            if (DKPrefBool(DKKeySpoofMCNEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *mcn = DKTrimmedPrefString(DKKeySpoofMCNName);
                return mcn.length ? mcn : @"DYPure 传媒";
            }
            return nil;
        };
        DKHookStringGetter(userCls, "mcnName", mcnBlock);
        DKHookStringGetter(userCls, "enterpriseVerifyReason", mcnBlock);

        DKHookStringGetter(userCls, "customVerify", ^NSString *(id obj) {
            if (DKPrefBool(DKKeySpoofRealNameTag) && DKIsCurrentLoginUser(obj)) {
                return @"已实名";
            }
            return nil;
        });
        DKHookBoolGetter(userCls, "isVerified", ^BOOL(id obj) {
            return DKPrefBool(DKKeySpoofRealNameTag) && DKIsCurrentLoginUser(obj);
        });
    }

    Class statCls = NSClassFromString(@"AWEAwemeStatisticsModel");
    if (statCls) {
        DKHookNumberGetter(statCls, "diggCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 0);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookNumberGetter(statCls, "commentCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 1);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookNumberGetter(statCls, "shareCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 2);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookNumberGetter(statCls, "collectCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 3);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
    }
}

#pragma mark - 自动捕获自己主页的 userID（兜底保证 100% 识别当前用户）

%hook AWEUserHomeViewControllerV2
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    id user = DKSafeObjGetter(self, "user") ?: DKSafeObjGetter(self, "userModel");
    if (user) {
        NSString *uid = DKSafeStringProp(user, "userID");
        NSString *sec = DKSafeStringProp(user, "secUid");
        if (uid.length) gDKCachedCurrentUserID = [uid copy];
        if (sec.length) gDKCachedCurrentSecUID = [sec copy];
    }
}
%end

#pragma mark - D9 聊天火花天数伪装

%hook AWEIMStreakInfoModel
- (long long)streakDays {
    if (DKPrefBool(DKKeySpoofStreakEnabled)) {
        NSInteger d = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeySpoofStreakDays] integerValue];
        if (d > 0) return d;
    }
    return %orig;
}
%end

#pragma mark - D11 聊天位置卡片伪造

%hook AWEIMLocationMessage
- (NSString *)poiName {
    if (DKPrefBool(DKKeySpoofLocationEnabled)) {
        NSString *t = DKTrimmedPrefString(DKKeySpoofLocationTitle);
        if (t.length) return t;
    }
    return %orig;
}
- (NSString *)poiAddress {
    if (DKPrefBool(DKKeySpoofLocationEnabled)) {
        NSString *sub = DKTrimmedPrefString(DKKeySpoofLocationSubTitle);
        if (sub.length) return sub;
    }
    return %orig;
}
- (NSString *)address {
    if (DKPrefBool(DKKeySpoofLocationEnabled)) {
        NSString *sub = DKTrimmedPrefString(DKKeySpoofLocationSubTitle);
        if (sub.length) return sub;
    }
    return %orig;
}
%end

%ctor {
    DKInstallLocalSpoofRuntimeHooks();

    DKSettingsRegister(DKKeySpoofProfileEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofProfileEnabled, @"个人主页数据伪装", @"仅本地可见，分别自定义自己主页的昵称、抖音号、获赞、互关、关注与粉丝数");
    });
    DKSettingsRegister(DKKeySpoofProfileNickname, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileNickname, @"伪装昵称", @"留空保持原样", 40,
            @"输入要显示的个人主页昵称，留空则显示真实昵称。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofProfileUniqueID, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileUniqueID, @"伪装抖音号", @"留空保持原样", 40,
            @"输入要显示的抖音号，留空则显示真实抖音号。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofProfileLikes, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileLikes, @"伪装获赞数", @"例如 999999", 16,
            @"输入整数，留空则显示真实获赞数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofProfileFriends, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileFriends, @"伪装互关数", @"例如 666", 16,
            @"输入整数，留空则显示真实互关数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofProfileFollowing, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileFollowing, @"伪装关注数", @"例如 100", 16,
            @"输入整数，留空则显示真实关注数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofProfileFollowers, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofProfileFollowers, @"伪装粉丝数", @"例如 88888", 16,
            @"输入整数，留空则显示真实粉丝数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofMCNEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofMCNEnabled, @"显示 MCN 传媒标签", @"在自己个人主页本地显示 MCN 传媒认证标签");
    });
    DKSettingsRegister(DKKeySpoofMCNName, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofMCNName, @"MCN 传媒名称", @"DYPure 传媒", 40,
            @"设置主页展示的 MCN 机构名称。", @"DYPure 传媒", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofRealNameTag, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofRealNameTag, @"显示已实名/认证标签", @"在自己个人主页本地显示已实名认证标识");
    });
    DKSettingsRegister(DKKeySpoofAwemeEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofAwemeEnabled, @"作品数据本地伪装", @"本地覆盖作品显示的点赞、评论、转发、收藏数字");
    });
    DKSettingsRegister(DKKeySpoofAwemeConfig, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofAwemeConfig, @"作品伪装数值", @"点赞|评论|转发|收藏", 80,
            @"用 | 分隔 4 项数字（留空某项保持原样），例：100000|8888|6666|9999", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeySpoofStreakEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofStreakEnabled, @"聊天火花天数伪装", @"仅本地可见，自定义聊天界面的连续火花天数");
    });
    DKSettingsRegister(DKKeySpoofStreakDays, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofStreakDays, @"设置伪装火花天数", @"999", 6,
            @"输入要显示的火花天数（大于 0 的整数）。", @"999 天", @"清空");
    });
    DKSettingsRegister(DKKeySpoofLocationEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySpoofLocationEnabled, @"位置卡片伪造", @"修改聊天位置消息卡片显示的主标题与详细地址");
    });
    DKSettingsRegister(DKKeySpoofLocationTitle, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofLocationTitle, @"位置卡片主标题", @"例如：火星基地", 60,
            @"设置位置消息卡片的主标题文字。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeySpoofLocationSubTitle, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofLocationSubTitle, @"位置卡片副标题", @"例如：太阳系第四轨道", 100,
            @"设置位置消息卡片下方的详细地址文字。", @"未设置", @"清空");
    });
}
