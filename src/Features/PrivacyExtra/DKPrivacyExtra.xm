//
//  DKPrivacyExtra.xm
//  隐私与隐藏补充（D3a/b/c/d）、顶栏自定义标题/同城映射（D4）、界面与交互工具（D5a/b/c/d）。
//  纯 ARC/Logos，零重复 Hook、零越狱路径。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKRuntimeSafe.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdlib.h>

@interface AWEProfileVisitReportManager : NSObject
@end

#pragma mark - D5c 作者详细信息弹窗 & D5d 复制分享链接（供 DKFeedLongPressSave 统一挂载）

void DKShowAuthorInfoAlert(id aweme, UIViewController *presenter) {
    if (!aweme || !presenter) return;
    @try {
        id author = [aweme valueForKey:@"author"];
        if (!author) return;
        NSString *nick = [author valueForKey:@"nickname"] ?: @"未知";
        NSString *uid = [author valueForKey:@"uniqueID"];
        if (![uid isKindOfClass:NSString.class] || !uid.length) uid = [author valueForKey:@"shortID"] ?: @"未知";
        NSString *secUid = [author valueForKey:@"secUid"] ?: @"";
        NSString *sig = [author valueForKey:@"signature"] ?: @"暂无简介";
        NSString *ip = [author valueForKey:@"ipLocation"] ?: @"未知";
        NSString *school = [author valueForKey:@"schoolName"] ?: @"未填写";
        id fans = [author valueForKey:@"followerCount"] ?: @0;
        id likes = [author valueForKey:@"totalFavorited"] ?: @0;
        NSString *profileURL = secUid.length ? [NSString stringWithFormat:@"https://www.douyin.com/user/%@", secUid] : @"未知";
        NSString *body = [NSString stringWithFormat:
            @"昵称：%@\n抖音号：%@\nIP属地：%@\n粉丝：%@  |  获赞：%@\n学校：%@\n简介：%@\n主页：%@",
            nick, uid, ip, fans, likes, school, sig, profileURL];
        UIAlertController *al = [UIAlertController alertControllerWithTitle:@"作者详细信息" message:body preferredStyle:UIAlertControllerStyleAlert];
        [al addAction:[UIAlertAction actionWithTitle:@"复制全部信息" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            UIPasteboard.generalPasteboard.string = body;
        }]];
        [al addAction:[UIAlertAction actionWithTitle:@"复制抖音号" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            UIPasteboard.generalPasteboard.string = uid;
        }]];
        [al addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
        [presenter presentViewController:al animated:YES completion:nil];
    } @catch (__unused NSException *e) {}
}

void DKCopyAwemeShareLink(id aweme) {
    if (!aweme) return;
    @try {
        NSString *url = nil;
        id shareInfo = [aweme valueForKey:@"shareInfo"];
        url = [shareInfo valueForKey:@"shareUrl"];
        if (![url isKindOfClass:NSString.class] || !url.length) {
            NSString *itemID = [aweme valueForKey:@"itemID"];
            if ([itemID isKindOfClass:NSString.class] && itemID.length) {
                url = [NSString stringWithFormat:@"https://www.douyin.com/video/%@", itemID];
            }
        }
        if (url.length) {
            UIPasteboard.generalPasteboard.string = url;
            UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [fb impactOccurred];
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - 工具函数

static NSDictionary<NSString *, NSString *> *DKParseTitleMap(NSString *raw) {
    if (!raw.length) return nil;
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    for (NSString *pair in [norm componentsSeparatedByString:@","]) {
        NSArray *kv = [pair componentsSeparatedByString:@"="];
        if (kv.count != 2) kv = [pair componentsSeparatedByString:@"&"];
        if (kv.count == 2) {
            NSString *k = [kv[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            NSString *v = [kv[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (k.length && v.length) map[k] = v;
        }
    }
    return map.count ? map : nil;
}

#pragma mark - D3a 屏蔽主页访客记录上报

%hook AWEProfileVisitReportManager
- (void)reportProfileVisitWithUser:(id)user completion:(id)comp {
    if (DKPrefBool(DKKeyBlockProfileVisitUpload)) return;
    %orig;
}
- (void)reportVisitProfile:(id)arg {
    if (DKPrefBool(DKKeyBlockProfileVisitUpload)) return;
    %orig;
}
%end

#pragma mark - D4 顶栏自定义标题 & 同城地区映射（Runtime 安全 Hook）

static NSString *const kDKLegacyNearbyCityMappingKey = @"DYKillerNearbyCityMapping";

static NSString *DKMapTopTabTitle(NSString *orig) {
    if (![orig isKindOfClass:NSString.class] || !orig.length) return nil;
    NSString *customRaw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyTopChannelCustomTitles];
    NSDictionary *map = DKParseTitleMap(customRaw);
    if (map[orig]) return map[orig];

    // 优先使用拆分后的「原城市名」与「替换新名称」独立框
    NSString *origCity = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyNearbyCityOrigName]
                          stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *newCity = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyNearbyCityNewName]
                         stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (origCity.length && newCity.length && [orig isEqualToString:origCity]) {
        return newCity;
    }
    // 兼容旧版「原城市&新名称」拼接配置
    NSString *cityMapRaw = [NSUserDefaults.standardUserDefaults stringForKey:kDKLegacyNearbyCityMappingKey];
    NSDictionary *cityMap = DKParseTitleMap(cityMapRaw);
    if (cityMap[orig]) return cityMap[orig];
    return nil;
}

static void DKInstallPrivacyExtraRuntimeHooks(void) {
    Class tabItemCls = NSClassFromString(@"AWEHPTopTabItemModel");
    if (tabItemCls) {
        SEL sel = @selector(title);
        Method m = class_getInstanceMethod(tabItemCls, sel);
        if (m) {
            char *retType = method_copyReturnType(m);
            BOOL isObj = (retType && retType[0] == '@');
            if (retType) free(retType);
            if (isObj) {
                __block IMP origIMP = NULL;
                IMP newIMP = imp_implementationWithBlock(^id(id selfObj) {
                    id orig = origIMP ? ((id (*)(id, SEL))origIMP)(selfObj, sel) : nil;
                    NSString *mapped = DKMapTopTabTitle(orig);
                    return mapped.length ? mapped : orig;
                });
                origIMP = method_setImplementation(m, newIMP);
            }
        }
    }
}

#pragma mark - D5a 全局强制深色键盘 & D5b 自定义输入框占位文字

%hook UITextField
- (UIKeyboardAppearance)keyboardAppearance {
    if (DKPrefBool(DKKeyForceDarkKeyboard)) return UIKeyboardAppearanceDark;
    return %orig;
}
- (void)setPlaceholder:(NSString *)placeholder {
    NSString *custom = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyCustomInputPlaceholder];
    if (custom.length && placeholder.length &&
        ([placeholder containsString:@"善语"] || [placeholder containsString:@"评论"] || [placeholder containsString:@"发消息"])) {
        %orig(custom);
        return;
    }
    %orig;
}
%end

%hook UITextView
- (UIKeyboardAppearance)keyboardAppearance {
    if (DKPrefBool(DKKeyForceDarkKeyboard)) return UIKeyboardAppearanceDark;
    return %orig;
}
%end

%ctor {
    DKInstallPrivacyExtraRuntimeHooks();

    DKSettingsRegister(DKKeyBlockProfileVisitUpload, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyBlockProfileVisitUpload, @"屏蔽主页访客记录", @"浏览他人个人主页时不上报访客记录");
    });
    DKSettingsRegister(DKKeyHidePrivateWorksTab, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyHidePrivateWorksTab, @"隐藏自己主页私密作品入口", @"隐藏个人主页中的「私密」分页标签");
    });
    DKSettingsRegister(DKKeyBlockAutoEnterShowcase, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyBlockAutoEnterShowcase, @"禁止自动进入商品橱窗", @"访问带货达人主页时不自动跳转到商品橱窗分页");
    });
    DKSettingsRegister(DKKeySecretFriendsEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySecretFriendsEnabled, @"启用密友会话隐藏", @"在消息列表中隐藏指定密友会话，需密码解锁查看");
    });
    DKSettingsRegister(DKKeySecretFriendsList, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySecretFriendsList, @"密友昵称/会话ID列表", @"多个用逗号分隔", 200,
            @"填写需要隐藏的好友昵称或会话 ID，多个用逗号分隔。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeySecretFriendsPasscode, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeySecretFriendsPasscode, @"密友解锁密码", @"例如 1234", 16,
            @"在消息搜索框输入该密码可临时解锁显示已隐藏的密友会话。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyTopChannelCustomTitles, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyTopChannelCustomTitles, @"自定义顶栏频道文字", @"推荐=首页,关注=动态", 200,
            @"格式：原名=新名，多个用逗号分隔（例如 推荐=首页,热点=热榜）。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeyNearbyCityOrigName, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyNearbyCityOrigName, @"同城原城市名", @"例如：北京", 40,
            @"填写顶栏当前显示的同城城市名，配合下方「同城替换新名称」一起生效。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeyNearbyCityNewName, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyNearbyCityNewName, @"同城替换新名称", @"例如：火星", 40,
            @"将上方匹配到的同城城市名替换为该自定义名称。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeyForceDarkKeyboard, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyForceDarkKeyboard, @"全局强制深色键盘", @"在聊天、评论、搜索等所有输入框中强制使用深色键盘");
    });
    DKSettingsRegister(DKKeyCustomInputPlaceholder, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyCustomInputPlaceholder, @"自定义输入框占位文字", @"留空使用默认", 40,
            @"替换评论区和聊天输入框的默认提示语（如「善语结善缘」）。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeyLongPressAuthorInfo, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLongPressAuthorInfo, @"长按面板查看作者信息", @"在作品长按面板添加「作者信息」入口，一键查看并复制详细资料");
    });
    DKSettingsRegister(DKKeyLongPressCopyShareLink, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLongPressCopyShareLink, @"长按面板复制分享链接", @"在作品长按面板添加「复制链接」入口");
    });
}
