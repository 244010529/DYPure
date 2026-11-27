//
//  DKLocalSpoof.xm
//  本地趣味伪装套件（D6 主页数据伪装、D7 MCN/实名标签、D8 作品数据伪装、D9 火花天数伪装、D11 位置卡片伪造）。
//  全量使用 DKRuntimeSafe 动态返回类型校验，杜绝 NSNumber* 与基本整数类型不匹配导致的 ARC 闪退。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKRuntimeSafe.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface AWEUserHomeViewControllerV2 : UIViewController
@end

static NSString *gDKCachedCurrentUserID = nil;
static NSString *gDKCachedCurrentSecUID = nil;
static NSString *const kDKLegacySpoofAwemeConfigKey = @"DYKillerSpoofAwemeConfig";

static void DKRefreshCurrentAccountIDsIfNeeded(void) {
    if (gDKCachedCurrentUserID.length || gDKCachedCurrentSecUID.length) return;
    @try {
        Class timxCls = NSClassFromString(@"TIMXCurrentUserManager");
        id mgr = nil;
        if ([timxCls respondsToSelector:@selector(sharedInstance)]) mgr = ((id (*)(id, SEL))objc_msgSend)(timxCls, @selector(sharedInstance));
        else if ([timxCls respondsToSelector:@selector(sharedManager)]) mgr = ((id (*)(id, SEL))objc_msgSend)(timxCls, @selector(sharedManager));
        if (mgr) {
            NSString *aid = DKSafeStringGetter(mgr, "currentAccountID");
            NSString *sid = DKSafeStringGetter(mgr, "currentAccountSecID");
            if (aid.length) gDKCachedCurrentUserID = [aid copy];
            if (sid.length) gDKCachedCurrentSecUID = [sid copy];
        }
    } @catch (__unused NSException *e) {}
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
                    NSString *uid = DKSafeStringGetter(curUser, "userID");
                    NSString *sec = DKSafeStringGetter(curUser, "secUid");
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
    if (DKSafeBoolGetter(userModel, "isMe", NO) ||
        DKSafeBoolGetter(userModel, "isCurrentUser", NO) ||
        DKSafeBoolGetter(userModel, "isCurrentLoginUser", NO)) {
        return YES;
    }
    DKRefreshCurrentAccountIDsIfNeeded();
    NSString *uid = DKSafeStringGetter(userModel, "userID");
    if (uid.length && gDKCachedCurrentUserID.length && [uid isEqualToString:gDKCachedCurrentUserID]) return YES;
    NSString *sec = DKSafeStringGetter(userModel, "secUid");
    if (sec.length && gDKCachedCurrentSecUID.length && [sec isEqualToString:gDKCachedCurrentSecUID]) return YES;
    return NO;
}

static NSString *DKTrimmedPrefString(NSString *key) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (!raw.length) return nil;
    NSString *t = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

// 兼容旧版「点赞|评论|转发|收藏」拼接配置
static NSString *DKSpoofAwemeFieldValue(NSString *newKey, NSUInteger legacyIndex) {
    NSString *v = DKTrimmedPrefString(newKey);
    if (v.length) return v;
    NSString *legacy = [NSUserDefaults.standardUserDefaults stringForKey:kDKLegacySpoofAwemeConfigKey];
    if (!legacy.length) return nil;
    NSArray<NSString *> *parts = [legacy componentsSeparatedByString:@"|"];
    if (legacyIndex >= parts.count) return nil;
    NSString *t = [parts[legacyIndex] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

static void DKInstallLocalSpoofRuntimeHooks(void) {
    Class userCls = NSClassFromString(@"AWEUserModel");
    if (userCls) {
        DKHookSafeStringGetter(userCls, "nickname", ^NSString *(id obj) {
            return (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) ? DKTrimmedPrefString(DKKeySpoofProfileNickname) : nil;
        });
        DKHookSafeStringGetter(userCls, "uniqueID", ^NSString *(id obj) {
            return (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) ? DKTrimmedPrefString(DKKeySpoofProfileUniqueID) : nil;
        });
        DKHookSafeStringGetter(userCls, "shortID", ^NSString *(id obj) {
            return (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) ? DKTrimmedPrefString(DKKeySpoofProfileUniqueID) : nil;
        });

        NSNumber *(^likesBlock)(id) = ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileLikes);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        };
        DKHookSafeNumberGetter(userCls, "totalFavorited", likesBlock);
        DKHookSafeNumberGetter(userCls, "favoritedCount", likesBlock);

        NSNumber *(^friendsBlock)(id) = ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFriends);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        };
        DKHookSafeNumberGetter(userCls, "friendsCount", friendsBlock);
        DKHookSafeNumberGetter(userCls, "friendCount", friendsBlock);

        DKHookSafeNumberGetter(userCls, "followingCount", ^NSNumber *(id obj) {
            if (DKPrefBool(DKKeySpoofProfileEnabled) && DKIsCurrentLoginUser(obj)) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFollowing);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookSafeNumberGetter(userCls, "followerCount", ^NSNumber *(id obj) {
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
        DKHookSafeStringGetter(userCls, "mcnName", mcnBlock);
        DKHookSafeStringGetter(userCls, "enterpriseVerifyReason", mcnBlock);

        DKHookSafeStringGetter(userCls, "customVerify", ^NSString *(id obj) {
            return (DKPrefBool(DKKeySpoofRealNameTag) && DKIsCurrentLoginUser(obj)) ? @"已实名" : nil;
        });
        DKHookSafeBoolGetter(userCls, "isVerified", ^NSNumber *(id obj) {
            return (DKPrefBool(DKKeySpoofRealNameTag) && DKIsCurrentLoginUser(obj)) ? @YES : nil;
        });
    }

    Class statCls = NSClassFromString(@"AWEAwemeStatisticsModel");
    if (statCls) {
        DKHookSafeNumberGetter(statCls, "diggCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKSpoofAwemeFieldValue(DKKeySpoofAwemeLikes, 0);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookSafeNumberGetter(statCls, "commentCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKSpoofAwemeFieldValue(DKKeySpoofAwemeComments, 1);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookSafeNumberGetter(statCls, "shareCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKSpoofAwemeFieldValue(DKKeySpoofAwemeShares, 2);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
        DKHookSafeNumberGetter(statCls, "collectCount", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
                NSString *v = DKSpoofAwemeFieldValue(DKKeySpoofAwemeCollects, 3);
                if (v.length) return @([v longLongValue]);
            }
            return nil;
        });
    }

    Class streakCls = NSClassFromString(@"AWEIMStreakInfoModel");
    if (streakCls) {
        DKHookSafeNumberGetter(streakCls, "streakDays", ^NSNumber *(__unused id obj) {
            if (DKPrefBool(DKKeySpoofStreakEnabled)) {
                NSInteger d = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeySpoofStreakDays] integerValue];
                if (d > 0) return @(d);
            }
            return nil;
        });
    }

    Class locCls = NSClassFromString(@"AWEIMLocationMessage");
    if (locCls) {
        DKHookSafeStringGetter(locCls, "poiName", ^NSString *(__unused id obj) {
            return DKPrefBool(DKKeySpoofLocationEnabled) ? DKTrimmedPrefString(DKKeySpoofLocationTitle) : nil;
        });
        NSString *(^subBlock)(id) = ^NSString *(__unused id obj) {
            return DKPrefBool(DKKeySpoofLocationEnabled) ? DKTrimmedPrefString(DKKeySpoofLocationSubTitle) : nil;
        };
        DKHookSafeStringGetter(locCls, "poiAddress", subBlock);
        DKHookSafeStringGetter(locCls, "address", subBlock);
    }
}

#pragma mark - 自动捕获自己主页的 userID（兜底保证 100% 识别当前用户）

%hook AWEUserHomeViewControllerV2
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    id user = DKSafeObjGetter(self, "user") ?: DKSafeObjGetter(self, "userModel");
    if (user) {
        NSString *uid = DKSafeStringGetter(user, "userID");
        NSString *sec = DKSafeStringGetter(user, "secUid");
        if (uid.length) gDKCachedCurrentUserID = [uid copy];
        if (sec.length) gDKCachedCurrentSecUID = [sec copy];
    }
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
        return DKMakeSwitch(DKKeySpoofAwemeEnabled, @"作品数据本地伪装", @"本地分别覆盖作品显示的点赞、评论、转发、收藏数字");
    });
    DKSettingsRegister(DKKeySpoofAwemeLikes, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofAwemeLikes, @"伪装作品点赞数", @"例如 100000", 16,
            @"输入整数，留空则显示真实点赞数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofAwemeComments, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofAwemeComments, @"伪装作品评论数", @"例如 8888", 16,
            @"输入整数，留空则显示真实评论数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofAwemeShares, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofAwemeShares, @"伪装作品转发数", @"例如 6666", 16,
            @"输入整数，留空则显示真实转发数。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeySpoofAwemeCollects, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySpoofAwemeCollects, @"伪装作品收藏数", @"例如 9999", 16,
            @"输入整数，留空则显示真实收藏数。", @"默认", @"恢复默认");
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
