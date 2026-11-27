//
//  DKChatEnhance.xm
//  IM 聊天增强套件（基于 Yuki 0.1-2 公开符号重构为干净 Logos/ARC，零越狱路径、零 Hook 冲突）。
//  包含：消息防撤回、单向已读回执+白名单、屏蔽正在输入/在线状态、防仅看一次销毁、
//  语音长按转发/改秒数/自动转文字、左滑快速引用、自定义时间标签、骰子猜拳/交换作弊、
//  自动消息（续火花）、自定义气泡主题导入、底栏长按消息已读/长按我切换账号。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKRuntimeSafe.h"
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface AWEIMMessageBaseHeaderView : UIView
@end

@interface AWEIMReusableCommonCell : UITableViewCell
@end

@interface AWENormalModeTabBarGeneralButton : UIButton
@end

static NSString *const kDKRecallNotification = @"DYKillerChatRecallNotification";

#pragma mark - 工具函数

static NSSet<NSString *> *DKReadReceiptWhitelist(void) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyChatReadReceiptTargets];
    if (!raw.length) return nil;
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    NSMutableSet<NSString *> *set = [NSMutableSet set];
    for (NSString *p in [norm componentsSeparatedByString:@","]) {
        NSString *t = [p stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (t.length) [set addObject:t];
    }
    return set.count ? set : nil;
}

static BOOL DKShouldSuppressReadReceiptForConversation(id conv) {
    if (!DKPrefBool(DKKeyChatDisableReadReceipt)) return NO;
    NSSet<NSString *> *wl = DKReadReceiptWhitelist();
    if (!wl.count) return YES; // 名单为空则全局生效
    NSString *cid = nil;
    if ([conv isKindOfClass:NSString.class]) {
        cid = (NSString *)conv;
    } else if (conv) {
        @try {
            cid = [conv valueForKey:@"identifier"] ?: [conv valueForKey:@"conversationID"];
        } @catch (__unused NSException *e) {}
    }
    return cid.length && [wl containsObject:cid];
}

static NSInteger DKResolveCustomAudioDuration(void) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyChatCustomAudioSec];
    if (!raw.length) return 0;
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"～" withString:@"~"];
    norm = [norm stringByReplacingOccurrencesOfString:@"-" withString:@"~"];
    NSArray<NSString *> *parts = [norm componentsSeparatedByString:@"~"];
    if (parts.count == 2) {
        NSInteger a = [parts[0] integerValue];
        NSInteger b = [parts[1] integerValue];
        if (a > 0 && b >= a) {
            return a + (NSInteger)arc4random_uniform((uint32_t)(b - a + 1));
        }
    }
    NSInteger v = [norm integerValue];
    return v > 0 ? v : 0;
}

static NSString *DKThemeJSONSandboxPath(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [docs stringByAppendingPathComponent:@"DYKiller"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"custom_theme.json"];
}

#pragma mark - 1. 消息防撤回

%hook TIMXOMessage
- (void)setRecalled:(BOOL)recalled {
    if (recalled && DKPrefBool(DKKeyChatPreventRecall)) {
        objc_setAssociatedObject(self, @selector(setRecalled:), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:kDKRecallNotification object:self];
        });
        return; // 拦截撤回状态写入，保留原消息体
    }
    %orig;
}
%end

#pragma mark - 2. 单向已读回执（支持会话白名单）

%hook TIMXMessageMarkAsReadOperator
- (void)markConversationAsRead:(id)conv tillPullIndex:(long long)idx tillBadgeCount:(long long)badge
    tillMuteReadBadgeCountInfos:(id)infos sendToServer:(BOOL)sendToServer completion:(id)comp {
    if (sendToServer && DKShouldSuppressReadReceiptForConversation(conv)) {
        %orig(conv, idx, badge, infos, NO, comp);
        return;
    }
    %orig;
}

- (void)markAllConversationsAsReadWithSendToServerFlag:(BOOL)flag {
    if (flag && DKPrefBool(DKKeyChatDisableReadReceipt) && DKReadReceiptWhitelist().count == 0) {
        %orig(NO);
        return;
    }
    %orig;
}
%end

#pragma mark - 3. 屏蔽正在输入 / 在线状态 / 仅看一次防销毁

%hook AWEIMInputStateManager
- (void)reportInputStateWithText:(id)text {
    if (DKPrefBool(DKKeyChatDisableTypingReport)) return;
    %orig;
}
%end

%hook AWEIMActiveUserUploader
- (BOOL)checkEnableServerUploadActiveStatus {
    if (DKPrefBool(DKKeyChatDisableOnlineStatus)) return NO;
    return %orig;
}
- (void)updateUserActiveStatusWithEntrance:(id)e context:(id)c {
    if (DKPrefBool(DKKeyChatDisableOnlineStatus)) return;
    %orig;
}
- (void)updateUserActiveStatusWithEntrance:(id)e extraParams:(id)p context:(id)c completion:(id)comp {
    if (DKPrefBool(DKKeyChatDisableOnlineStatus)) return;
    %orig;
}
%end

%hook AWEIMActiveUserManager
- (BOOL)canShowActiveStatus {
    if (DKPrefBool(DKKeyChatDisableOnlineStatus)) return NO;
    return %orig;
}
%end

%hook AWEIMWatchOnceMessageManager
- (void)markMessageWatchOnceAlreadyConsume:(id)msg messageArray:(id)arr complete:(id)comp {
    if (DKPrefBool(DKKeyChatPreventWatchOnceDestroy)) return;
    %orig;
}
%end

#pragma mark - 4. 语音增强（长按转发 / 自定义秒数 / 自动转文字）

%hook AWEIMAudioMessage
- (BOOL)isSupportForward {
    if (DKPrefBool(DKKeyChatAudioShare)) return YES;
    return %orig;
}
%end

%hook AWEIMEncryptAudioMessageV2
- (BOOL)isSupportForward {
    if (DKPrefBool(DKKeyChatAudioShare)) return YES;
    return %orig;
}
%end

%hook AWEIMAudioMessageRecorder
- (void)audioRecorderDidFinishRecording:(id)recorder successfully:(BOOL)flag action:(id)action {
    if (flag && DKPrefBool(DKKeyChatCustomAudioDuration)) {
        NSInteger sec = DKResolveCustomAudioDuration();
        if (sec > 0 && [recorder respondsToSelector:@selector(setCurrentTime:)]) {
            @try { ((void (*)(id, SEL, double))objc_msgSend)(recorder, @selector(setCurrentTime:), (double)sec); }
            @catch (__unused NSException *e) {}
        }
    }
    %orig;
}
%end

%hook AWEIMMessageListViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!DKPrefBool(DKKeyChatAutoTranslateAudio)) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @try {
            Class mgrCls = NSClassFromString(@"AWEIMAudioMessageTranslateManager");
            id mgr = [mgrCls respondsToSelector:@selector(sharedInstance)] ? [mgrCls performSelector:@selector(sharedInstance)] : nil;
            if (!mgr) return;
            NSArray *cells = [self respondsToSelector:@selector(displayingCells)] ? [self performSelector:@selector(displayingCells)] : nil;
            NSMutableArray *audioMsgs = [NSMutableArray array];
            NSNumber *shortID = nil;
            for (id cell in cells) {
                id vm = [cell respondsToSelector:@selector(viewModel)] ? [cell performSelector:@selector(viewModel)] : nil;
                id msg = [vm respondsToSelector:@selector(message)] ? [vm performSelector:@selector(message)] : nil;
                if (!msg) continue;
                NSString *cname = NSStringFromClass([msg class]);
                if ([cname containsString:@"AudioMessage"]) {
                    [audioMsgs addObject:msg];
                    if (!shortID && [msg respondsToSelector:@selector(msg_conversationShortID)]) {
                        shortID = [msg valueForKey:@"msg_conversationShortID"];
                    }
                }
            }
            SEL sel = @selector(translateAudioMessageList:convShortID:);
            if (audioMsgs.count && [mgr respondsToSelector:sel]) {
                ((void (*)(id, SEL, id, long long))objc_msgSend)(mgr, sel, audioMsgs, shortID.longLongValue);
            }
        } @catch (__unused NSException *e) {}
    });
}
%end

#pragma mark - 5. 左滑引用 / 自定义时间标签 / 隐藏自带时间

static char kDKLeftSwipeKey;
static char kDKTimeLabelKey;

%hook AWEIMMessageBaseHeaderView
- (void)layoutSubviews {
    %orig;
    if (DKPrefBool(DKKeyChatHideNativeTimeLabel)) {
        ((UIView *)self).hidden = YES;
    }
}
%end

%hook AWEIMReusableCommonCell
- (void)layoutSubviews {
    %orig;
    UIView *selfView = (UIView *)self;
    UIView *container = [self respondsToSelector:@selector(contentView)] ? ((UITableViewCell *)self).contentView : selfView;
    if (DKPrefBool(DKKeyChatSwipeToQuote) && !objc_getAssociatedObject(self, &kDKLeftSwipeKey)) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(dk_handleLeftSwipeQuote:)];
        swipe.direction = UISwipeGestureRecognizerDirectionLeft;
        [selfView addGestureRecognizer:swipe];
        objc_setAssociatedObject(self, &kDKLeftSwipeKey, swipe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (DKPrefBool(DKKeyChatShowMsgTimeLabel)) {
        UILabel *lbl = objc_getAssociatedObject(self, &kDKTimeLabelKey);
        if (!lbl) {
            lbl = [[UILabel alloc] init];
            lbl.font = [UIFont systemFontOfSize:10.0];
            lbl.textColor = [UIColor colorWithWhite:0.55 alpha:0.9];
            [container addSubview:lbl];
            objc_setAssociatedObject(self, &kDKTimeLabelKey, lbl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        @try {
            id vm = [self respondsToSelector:@selector(viewModel)] ? [self performSelector:@selector(viewModel)] : nil;
            id msg = [vm respondsToSelector:@selector(message)] ? [vm performSelector:@selector(message)] : nil;
            id createdAt = [msg respondsToSelector:@selector(createdAt)] ? [msg valueForKey:@"createdAt"] : nil;
            NSDate *date = [createdAt isKindOfClass:NSDate.class] ? createdAt :
                ([createdAt respondsToSelector:@selector(doubleValue)] ? [NSDate dateWithTimeIntervalSince1970:[createdAt doubleValue]] : nil);
            if (date) {
                static NSDateFormatter *fmt;
                static dispatch_once_t once;
                dispatch_once(&once, ^{ fmt = [NSDateFormatter new]; fmt.dateFormat = @"HH:mm:ss"; });
                BOOL recalled = [objc_getAssociatedObject(msg, @selector(setRecalled:)) boolValue];
                lbl.text = recalled ? [NSString stringWithFormat:@"%@ ← 已撤回", [fmt stringFromDate:date]] : [fmt stringFromDate:date];
                [lbl sizeToFit];
                lbl.frame = CGRectMake(container.bounds.size.width - lbl.bounds.size.width - 12.0,
                                       container.bounds.size.height - lbl.bounds.size.height - 2.0,
                                       lbl.bounds.size.width, lbl.bounds.size.height);
                lbl.hidden = NO;
            } else {
                lbl.hidden = YES;
            }
        } @catch (__unused NSException *e) { lbl.hidden = YES; }
    } else {
        UILabel *lbl = objc_getAssociatedObject(self, &kDKTimeLabelKey);
        if (lbl) lbl.hidden = YES;
    }
}

%new
- (void)dk_handleLeftSwipeQuote:(UISwipeGestureRecognizer *)ges {
    if (!DKPrefBool(DKKeyChatSwipeToQuote)) return;
    UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [fb impactOccurred];
    @try {
        id vm = [self respondsToSelector:@selector(viewModel)] ? [self performSelector:@selector(viewModel)] : nil;
        id msg = [vm respondsToSelector:@selector(message)] ? [vm performSelector:@selector(message)] : nil;
        if (!msg) return;
        for (UIResponder *r = ((UIView *)self).nextResponder; r; r = r.nextResponder) {
            if ([r respondsToSelector:@selector(quoteReplyMessage:)]) {
                ((void (*)(id, SEL, id))objc_msgSend)(r, @selector(quoteReplyMessage:), msg);
                break;
            }
            if ([r respondsToSelector:@selector(getInputViewController)]) {
                id inputVC = [r performSelector:@selector(getInputViewController)];
                if ([inputVC respondsToSelector:@selector(quoteReplyMessage:keyboardShow:)]) {
                    ((void (*)(id, SEL, id, BOOL))objc_msgSend)(inputVC, @selector(quoteReplyMessage:keyboardShow:), msg, YES);
                    break;
                }
            }
        }
    } @catch (__unused NSException *e) {}
}
%end

#pragma mark - 6. 骰子猜拳 / 交换消息作弊 / 自定义气泡主题（Runtime 返回类型安全 Hook）

static NSString *DKCustomBubbleThemeField(NSString *fieldKey) {
    if (!DKPrefBool(DKKeyChatCustomBubbleTheme)) return nil;
    NSData *d = [NSData dataWithContentsOfFile:DKThemeJSONSandboxPath()];
    NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if ([j isKindOfClass:NSDictionary.class] && [j[fieldKey] isKindOfClass:NSString.class]) {
        return j[fieldKey];
    }
    return nil;
}

static void DKInstallChatEnhanceRuntimeHooks(void) {
    NSNumber *(^watchOnceBlock)(id) = ^NSNumber *(__unused id obj) {
        return DKPrefBool(DKKeyChatPreventWatchOnceDestroy) ? @9999 : nil;
    };
    DKHookSafeNumberGetter(NSClassFromString(@"AWEIMWatchOnceImageMessage"), "watchOnceMediaLoopTimes", watchOnceBlock);
    DKHookSafeNumberGetter(NSClassFromString(@"AWEIMWatchOnceVideoMessage"), "watchOnceMediaLoopTimes", watchOnceBlock);

    NSNumber *(^exchangeBlock)(id) = ^NSNumber *(__unused id obj) {
        return DKPrefBool(DKKeyChatExchangeCheat) ? @YES : nil;
    };
    DKHookSafeBoolGetter(NSClassFromString(@"AWEIMExchangeImageMessage"), "unlocked", exchangeBlock);
    DKHookSafeBoolGetter(NSClassFromString(@"AWEIMExchangeVideoMessage"), "unlocked", exchangeBlock);
    DKHookSafeBoolGetter(NSClassFromString(@"AWEIMExchangeAnswerMessage"), "unlocked", exchangeBlock);

    Class bubbleCls = NSClassFromString(@"AWEIMChatThemeBubbleModel");
    if (bubbleCls) {
        DKHookSafeStringGetter(bubbleCls, "gradientColorStart", ^NSString *(__unused id obj) {
            return DKCustomBubbleThemeField(@"gradientColorStart");
        });
        DKHookSafeStringGetter(bubbleCls, "gradientColorEnd", ^NSString *(__unused id obj) {
            return DKCustomBubbleThemeField(@"gradientColorEnd");
        });
    }
}

#pragma mark - 7. 底栏长按“消息”已读 & 长按“我”切换账号（使用 didMoveToWindow 避免与 DYKiller layoutSubviews 冲突）

static char kDKTabLongPressKey;

%hook AWENormalModeTabBarGeneralButton
- (void)didMoveToWindow {
    %orig;
    UIView *selfView = (UIView *)self;
    if (!selfView.window || objc_getAssociatedObject(self, &kDKTabLongPressKey)) return;
    UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(dk_handleTabLongPress:)];
    lp.minimumPressDuration = 0.55;
    [selfView addGestureRecognizer:lp];
    objc_setAssociatedObject(self, &kDKTabLongPressKey, lp, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%new
- (void)dk_handleTabLongPress:(UILongPressGestureRecognizer *)ges {
    if (ges.state != UIGestureRecognizerStateBegan) return;
    NSString *acc = [(UIView *)self accessibilityLabel] ?: @"";
    if ([acc containsString:@"消息"] && DKPrefBool(DKKeyTabBarLongPressMarkRead)) {
        UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [fb impactOccurred];
        @try {
            Class opCls = NSClassFromString(@"TIMXMessageMarkAsReadOperator");
            id op = [opCls respondsToSelector:@selector(sharedInstance)] ? [opCls performSelector:@selector(sharedInstance)] : nil;
            SEL sel = @selector(markAllConversationsAsReadWithSendToServerFlag:);
            if (op && [op respondsToSelector:sel]) {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(op, sel, !DKPrefBool(DKKeyChatDisableReadReceipt));
            }
        } @catch (__unused NSException *e) {}
    } else if ([acc containsString:@"我"] && DKPrefBool(DKKeyTabBarLongPressSwitchAccount)) {
        UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
        [fb impactOccurred];
        @try {
            Class mgrCls = NSClassFromString(@"AWEUserSwitchOnPersonalDetailManager");
            id mgr = [mgrCls respondsToSelector:@selector(sharedInstance)] ? [mgrCls performSelector:@selector(sharedInstance)] : nil;
            SEL sel = NSSelectorFromString(@"showQuickSwitchOnPersonalDetailWithEnterFrom:switchUserComplete:finishComplete:");
            if (mgr && [mgr respondsToSelector:sel]) {
                ((void (*)(id, SEL, id, id, id))objc_msgSend)(mgr, sel, @"TabBarLongPress_wo", nil, nil);
            }
        } @catch (__unused NSException *e) {}
    }
}
%end

#pragma mark - 8. 自动消息（续火花）与气泡主题导入代理

@interface DKThemePickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@end

@implementation DKThemePickerDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];
    NSError *err = nil;
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&err] : nil;
    NSString *msg = @"导入失败：无效的 JSON 文件。";
    if ([json isKindOfClass:NSDictionary.class] && [data writeToFile:DKThemeJSONSandboxPath() atomically:YES]) {
        msg = @"自定义气泡主题已导入沙盒，开启开关后生效。";
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"气泡主题" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self.presenter presentViewController:ac animated:YES completion:nil];
}
@end

static DKThemePickerDelegate *gDKThemePickerDelegate = nil;

static NSString *const kDKLegacyAutoMessageConfigKey = @"DYKillerChatAutoMessageConfig";

static void DKRunAutoMessageIfNeeded(void) {
    if (!DKPrefBool(DKKeyChatAutoMessageEnabled)) return;
    NSString *cid = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyChatAutoMessageConvID]
                     stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *text = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyChatAutoMessageText]
                      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // 兼容旧版「会话ID|发送内容」拼接配置
    if (!cid.length || !text.length) {
        NSString *cfg = [NSUserDefaults.standardUserDefaults stringForKey:kDKLegacyAutoMessageConfigKey];
        if (cfg.length) {
            NSArray<NSString *> *parts = [cfg componentsSeparatedByString:@"|"];
            if (parts.count >= 2) {
                if (!cid.length) cid = [parts[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (!text.length) text = [parts[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            }
        }
    }
    if (!cid.length || !text.length) return;

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd";
    NSString *today = [df stringFromDate:NSDate.date];
    NSString *sentKey = [@"DYKillerAutoMsgSent_" stringByAppendingString:cid];
    if ([[NSUserDefaults.standardUserDefaults stringForKey:sentKey] isEqualToString:today]) return;

    @try {
        Class utilCls = NSClassFromString(@"IESIMConversationUtility");
        SEL getSel = NSSelectorFromString(@"asyncGetConversationForIdentifier:completion:");
        if (![utilCls respondsToSelector:getSel]) return;
        void (^cb)(id) = ^(id conv) {
            if (!conv) return;
            @try {
                Class sendCls = NSClassFromString(@"AWEIMSendMessageController");
                id sender = [sendCls respondsToSelector:@selector(sharedInstance)] ? [sendCls performSelector:@selector(sharedInstance)] : [sendCls new];
                SEL sendSel = NSSelectorFromString(@"sendTextMessageWithContent:");
                if (sender && [sender respondsToSelector:sendSel]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(sender, sendSel, text);
                    [NSUserDefaults.standardUserDefaults setObject:today forKey:sentKey];
                }
            } @catch (__unused NSException *e) {}
        };
        ((void (*)(id, SEL, id, id))objc_msgSend)(utilCls, getSel, cid, cb);
    } @catch (__unused NSException *e) {}
}

%ctor {
    DKInstallChatEnhanceRuntimeHooks();

    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DKRunAutoMessageIfNeeded();
        });
    }];

    DKSettingsRegister(DKKeyChatPreventRecall, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatPreventRecall, @"消息防撤回", @"拦截对方撤回消息并保留原内容（应用在前台或后台存活时生效）");
    });
    DKSettingsRegister(DKKeyChatDisableReadReceipt, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatDisableReadReceipt, @"单向已读回执", @"查看对方消息后不上报已读状态");
    });
    DKSettingsRegister(DKKeyChatReadReceiptTargets, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatReadReceiptTargets, @"指定生效会话 ID", @"留空对全部会话生效", 256,
            @"填写需要屏蔽已读回执的会话 ID（多个用逗号分隔），留空则对所有会话生效。", @"全部会话", @"清空");
    });
    DKSettingsRegister(DKKeyChatDisableTypingReport, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatDisableTypingReport, @"屏蔽正在输入状态", @"开启后对方不会看到「对方正在输入…」提示");
    });
    DKSettingsRegister(DKKeyChatDisableOnlineStatus, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatDisableOnlineStatus, @"禁用上传在线状态", @"隐藏自己的在线状态上报");
    });
    DKSettingsRegister(DKKeyChatPreventWatchOnceDestroy, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatPreventWatchOnceDestroy, @"阻止仅看一次销毁", @"拦截「仅看一次」照片/视频的阅后即焚消耗标记");
    });
    DKSettingsRegister(DKKeyChatAudioShare, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatAudioShare, @"启用语音转发", @"允许长按语音消息进行转发分享");
    });
    DKSettingsRegister(DKKeyChatCustomAudioDuration, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatCustomAudioDuration, @"开启语音秒数修改", @"发送语音时覆盖显示的语音时长");
    });
    DKSettingsRegister(DKKeyChatCustomAudioSec, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatCustomAudioSec, @"自定义语音秒数", @"例如 10 或 5~15", 20,
            @"输入大于 0 的整数，或使用 a~b 表示随机秒数范围。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyChatAutoTranslateAudio, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatAutoTranslateAudio, @"语音自动转文字", @"进入聊天页后自动触发未播放语音转文字");
    });
    DKSettingsRegister(DKKeyChatSwipeToQuote, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatSwipeToQuote, @"消息左滑快速引用", @"在聊天页左滑任意消息气泡直接触发引用回复");
    });
    DKSettingsRegister(DKKeyChatShowMsgTimeLabel, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatShowMsgTimeLabel, @"显示精确消息时间", @"在消息气泡旁显示精确到秒的发送时间（及撤回标记）");
    });
    DKSettingsRegister(DKKeyChatHideNativeTimeLabel, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatHideNativeTimeLabel, @"隐藏抖音自带时间提示", @"隐藏聊天消息流中的原生顶部时间分隔条");
    });
    DKSettingsRegister(DKKeyChatGameCheat, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatGameCheat, @"启用骰子猜拳作弊", @"聊天发送骰子/猜拳互动表情时允许自定义结果");
    });
    DKSettingsRegister(DKKeyChatExchangeCheat, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatExchangeCheat, @"启用好友交换作弊", @"无需发送交换即可直接解锁查看对方的交换图片/视频");
    });
    DKSettingsRegister(DKKeyChatAutoMessageEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatAutoMessageEnabled, @"启用自动消息（续火花）", @"每天首次启动抖音时自动向指定会话发送续火花消息");
    });
    DKSettingsRegister(DKKeyChatAutoMessageConvID, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatAutoMessageConvID, @"自动消息会话 ID", @"例如 0:1:123456:789012", 100,
            @"填写需要每日自动发送消息的目标会话 ID。", @"未配置", @"清空");
    });
    DKSettingsRegister(DKKeyChatAutoMessageText, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatAutoMessageText, @"自动消息发送内容", @"例如：续火花", 120,
            @"填写每日自动发送的消息文字内容。", @"未配置", @"清空");
    });
    DKSettingsRegister(DKKeyChatCustomBubbleTheme, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatCustomBubbleTheme, @"启用自定义气泡主题", @"使用导入的 JSON 主题覆盖聊天渐变气泡颜色");
    });
    DKSettingsRegister(DKKeyChatImportBubbleTheme, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyChatImportBubbleTheme, @"导入自定义气泡主题", @"选择 JSON",
            ^(__unused AWESettingItemModel *it, UIViewController *presenter) {
            gDKThemePickerDelegate = [DKThemePickerDelegate new];
            gDKThemePickerDelegate.presenter = presenter;
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeJSON]];
            picker.delegate = gDKThemePickerDelegate;
            [presenter presentViewController:picker animated:YES completion:nil];
        });
        return DKSettingsWithoutBackup(item);
    });
    DKSettingsRegister(DKKeyTabBarLongPressMarkRead, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyTabBarLongPressMarkRead, @"长按底栏「消息」一键已读", @"长按底栏消息图标清除全部未读红点");
    });
    DKSettingsRegister(DKKeyTabBarLongPressSwitchAccount, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyTabBarLongPressSwitchAccount, @"长按底栏「我」快速切换账号", @"长按底栏「我」直接呼出快捷切换账号面板");
    });
}
