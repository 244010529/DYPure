//
//  DKLocalSpoof.xm
//  本地趣味伪装套件（D6 主页数据伪装、D7 MCN/实名标签、D8 作品数据伪装、D9 火花天数伪装、D11 位置卡片伪造）。
//  仅修改本地显示，不影响服务端数据，零重复 Hook。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>

@interface AWEAwemeStatisticsModel : NSObject
@end

@interface AWEIMStreakInfoModel : NSObject
@end

@interface AWEIMLocationMessage : NSObject
@end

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

static NSString *DKTrimmedPrefString(NSString *key) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (!raw.length) return nil;
    NSString *t = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return t.length ? t : nil;
}

#pragma mark - D6 主页数据伪装 & D7 MCN/实名标签

%hook AWEUserModel
- (NSString *)nickname {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileNickname);
                if (v.length) return v;
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSString *)uniqueID {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileUniqueID);
                if (v.length) return v;
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSNumber *)totalFavorited {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileLikes);
                if (v.length) return @([v longLongValue]);
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSNumber *)friendsCount {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFriends);
                if (v.length) return @([v longLongValue]);
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSNumber *)followingCount {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFollowing);
                if (v.length) return @([v longLongValue]);
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSNumber *)followerCount {
    if (DKPrefBool(DKKeySpoofProfileEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *v = DKTrimmedPrefString(DKKeySpoofProfileFollowers);
                if (v.length) return @([v longLongValue]);
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (NSString *)enterpriseVerifyReason {
    if (DKPrefBool(DKKeySpoofMCNEnabled)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) {
                NSString *mcn = [NSUserDefaults.standardUserDefaults stringForKey:DKKeySpoofMCNName];
                if (mcn.length) return mcn;
                return @"DYPure 传媒";
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}

- (BOOL)isVerified {
    if (DKPrefBool(DKKeySpoofRealNameTag)) {
        @try {
            if ([[self valueForKey:@"isCurrentLoginUser"] boolValue]) return YES;
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}
%end

#pragma mark - D8 作品数据本地伪装

%hook AWEAwemeStatisticsModel
- (NSNumber *)diggCount {
    if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
        NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 0);
        if (v.length) return @([v longLongValue]);
    }
    return %orig;
}
- (NSNumber *)commentCount {
    if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
        NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 1);
        if (v.length) return @([v longLongValue]);
    }
    return %orig;
}
- (NSNumber *)shareCount {
    if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
        NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 2);
        if (v.length) return @([v longLongValue]);
    }
    return %orig;
}
- (NSNumber *)collectCount {
    if (DKPrefBool(DKKeySpoofAwemeEnabled)) {
        NSString *v = DKPartAt(DKPipeParts(DKKeySpoofAwemeConfig), 3);
        if (v.length) return @([v longLongValue]);
    }
    return %orig;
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
        NSString *t = [NSUserDefaults.standardUserDefaults stringForKey:DKKeySpoofLocationTitle];
        if (t.length) return t;
    }
    return %orig;
}
- (NSString *)poiAddress {
    if (DKPrefBool(DKKeySpoofLocationEnabled)) {
        NSString *sub = [NSUserDefaults.standardUserDefaults stringForKey:DKKeySpoofLocationSubTitle];
        if (sub.length) return sub;
    }
    return %orig;
}
%end

%ctor {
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
