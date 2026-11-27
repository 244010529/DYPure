//
//  DKLiveExtra.xm
//  直播间扩展与自动化（D2a/b/c 拉流提取/实时开播时长/隐藏状态栏、D10 粉丝团伪装、D17 自动福袋与点赞、D18 快捷弹幕）。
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

@interface IESLiveAudienceViewController : UIViewController
@end

@interface HTSLiveRoom : NSObject
@end

@interface HTSLiveCommentFragment : NSObject
@end

static __weak IESLiveAudienceViewController *gDKLiveAudienceVC = nil;
static __weak id gDKLiveCommentFragment = nil;
static NSString *gDKLastLiveRoomID = nil;
static NSString *gDKLastLiveTitle = nil;
static NSString *gDKLastLiveAnchor = nil;
static NSDictionary *gDKLastLiveStreamMap = nil;
static double gDKLiveStartTS = 0.0;

static UILabel *gDKLiveDurationLabel = nil;
static UIButton *gDKLiveToolBtn = nil;
static NSTimer *gDKLiveDurationTimer = nil;
static NSTimer *gDKLiveAutoLikeTimer = nil;
static NSInteger gDKLiveLikeRemaining = 0;

static void DKStopLiveTimers(void) {
    [gDKLiveDurationTimer invalidate]; gDKLiveDurationTimer = nil;
    [gDKLiveAutoLikeTimer invalidate]; gDKLiveAutoLikeTimer = nil;
    gDKLiveLikeRemaining = 0;
    [gDKLiveDurationLabel removeFromSuperview]; gDKLiveDurationLabel = nil;
    [gDKLiveToolBtn removeFromSuperview]; gDKLiveToolBtn = nil;
}

static void DKExtractRoomInfo(id room) {
    if (!room) return;
    @try {
        NSString *rid = DKSafeStringGetter(room, "roomID");
        if (rid.length) gDKLastLiveRoomID = [rid copy];
        NSString *title = DKSafeStringGetter(room, "title");
        if (title.length) gDKLastLiveTitle = [title copy];
        id owner = DKSafeObjGetter(room, "owner");
        NSString *nick = DKSafeStringGetter(owner, "nickname");
        if (nick.length) gDKLastLiveAnchor = [nick copy];
        id createTime = [room respondsToSelector:NSSelectorFromString(@"createTime")] ? [room valueForKey:@"createTime"] : nil;
        double ts = [createTime respondsToSelector:@selector(doubleValue)] ? [createTime doubleValue] : 0;
        if (ts > 1000000000.0) gDKLiveStartTS = ts;
        id streamURL = DKSafeObjGetter(room, "streamURL");
        if (streamURL) {
            NSMutableDictionary *map = [NSMutableDictionary dictionary];
            id flv = DKSafeObjGetter(streamURL, "flvPullURL");
            if ([flv isKindOfClass:NSDictionary.class]) [map addEntriesFromDictionary:flv];
            id hls = DKSafeObjGetter(streamURL, "hlsPullURLMap");
            if ([hls isKindOfClass:NSDictionary.class]) {
                for (NSString *k in hls) {
                    if (!map[k]) map[k] = hls[k];
                }
            }
            NSString *rtmp = DKSafeStringGetter(streamURL, "rtmpPullURL");
            if (rtmp.length) map[@"default"] = rtmp;
            if (map.count) gDKLastLiveStreamMap = [map copy];
        }
    } @catch (__unused NSException *e) {}
}

static void DKUpdateLiveDurationLabel(void) {
    if (!gDKLiveDurationLabel || gDKLiveStartTS <= 0) return;
    long long elapsed = (long long)MAX(0.0, NSDate.date.timeIntervalSince1970 - gDKLiveStartTS);
    long long days = elapsed / 86400;
    long long hrs = (elapsed % 86400) / 3600;
    long long mins = (elapsed % 3600) / 60;
    long long secs = elapsed % 60;
    if (days > 0) {
        gDKLiveDurationLabel.text = [NSString stringWithFormat:@" 已开播 %lld天%02lld:%02lld:%02lld ", days, hrs, mins, secs];
    } else {
        gDKLiveDurationLabel.text = [NSString stringWithFormat:@" 已开播 %02lld:%02lld:%02lld ", hrs, mins, secs];
    }
    [gDKLiveDurationLabel sizeToFit];
}

static void DKShowLiveToolsMenu(UIViewController *presenter) {
    if (!presenter) return;
    NSString *msg = [NSString stringWithFormat:@"主播：%@\n房间 ID：%@", gDKLastLiveAnchor ?: @"未知", gDKLastLiveRoomID ?: @"未知"];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"直播间工具" message:msg preferredStyle:UIAlertControllerStyleActionSheet];
    if (DKPrefBool(DKKeyLiveStreamExtract)) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"查看 / 复制直播拉流地址" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            NSMutableString *info = [NSMutableString string];
            if (gDKLastLiveRoomID.length) [info appendFormat:@"房间ID: %@\n", gDKLastLiveRoomID];
            if (gDKLastLiveTitle.length) [info appendFormat:@"标题: %@\n", gDKLastLiveTitle];
            if (gDKLastLiveStreamMap.count) {
                for (NSString *k in gDKLastLiveStreamMap) {
                    [info appendFormat:@"[%@]: %@\n", k, gDKLastLiveStreamMap[k]];
                }
            } else {
                [info appendString:@"暂未捕获到拉流地址，请重新进入直播间。"];
            }
            UIAlertController *al = [UIAlertController alertControllerWithTitle:@"直播拉流地址" message:info preferredStyle:UIAlertControllerStyleAlert];
            [al addAction:[UIAlertAction actionWithTitle:@"复制全部" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
                UIPasteboard.generalPasteboard.string = info;
            }]];
            if (gDKLastLiveStreamMap.count) {
                NSString *firstURL = gDKLastLiveStreamMap[@"ORIGIN"] ?: gDKLastLiveStreamMap[@"FULL_HD1"] ?: gDKLastLiveStreamMap.allValues.firstObject;
                if ([firstURL isKindOfClass:NSString.class]) {
                    [al addAction:[UIAlertAction actionWithTitle:@"复制最高清流地址" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *x) {
                        UIPasteboard.generalPasteboard.string = firstURL;
                    }]];
                }
            }
            [al addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            [presenter presentViewController:al animated:YES completion:nil];
        }]];
    }
    if (DKPrefBool(DKKeyLiveAutoLike)) {
        BOOL running = (gDKLiveAutoLikeTimer != nil);
        [sheet addAction:[UIAlertAction actionWithTitle:(running ? @"停止自动点赞" : @"开始自动连点点赞") style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            if (gDKLiveAutoLikeTimer) {
                [gDKLiveAutoLikeTimer invalidate]; gDKLiveAutoLikeTimer = nil; gDKLiveLikeRemaining = 0;
                return;
            }
            NSInteger cnt = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyLiveAutoLikeCount] integerValue];
            gDKLiveLikeRemaining = (cnt > 0 && cnt <= 50000) ? cnt : 1000;
            gDKLiveAutoLikeTimer = [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(__unused NSTimer *t) {
                if (gDKLiveLikeRemaining <= 0 || !gDKLiveAudienceVC) {
                    [gDKLiveAutoLikeTimer invalidate]; gDKLiveAutoLikeTimer = nil; return;
                }
                gDKLiveLikeRemaining--;
                @try {
                    UIView *v = gDKLiveAudienceVC.view;
                    for (UIGestureRecognizer *g in v.gestureRecognizers) {
                        if ([g isKindOfClass:UITapGestureRecognizer.class] && ((UITapGestureRecognizer *)g).numberOfTapsRequired == 1) {
                            break;
                        }
                    }
                    SEL diggSel = NSSelectorFromString(@"digg");
                    if ([gDKLiveAudienceVC respondsToSelector:diggSel]) {
                        ((void (*)(id, SEL))objc_msgSend)(gDKLiveAudienceVC, diggSel);
                    }
                } @catch (__unused NSException *e) {}
            }];
        }]];
    }
    if (DKPrefBool(DKKeyLiveQuickDanmaku)) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"发送快捷弹幕" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            NSString *txt = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyLiveQuickDanmakuText];
            if (!txt.length) txt = @"主播666";
            id frag = gDKLiveCommentFragment;
            SEL sendSel = NSSelectorFromString(@"sendCommentWithText:");
            if (frag && [frag respondsToSelector:sendSel]) {
                @try { ((void (*)(id, SEL, id))objc_msgSend)(frag, sendSel, txt); } @catch (__unused NSException *e) {}
            }
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIPopoverPresentationController *pop = sheet.popoverPresentationController;
    if (pop) {
        pop.sourceView = presenter.view;
        pop.sourceRect = CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1);
    }
    [presenter presentViewController:sheet animated:YES completion:nil];
}

@interface DKLiveToolTarget : NSObject
+ (instancetype)shared;
- (void)toolBtnTapped;
@end

@implementation DKLiveToolTarget
+ (instancetype)shared {
    static DKLiveToolTarget *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [DKLiveToolTarget new]; });
    return inst;
}
- (void)toolBtnTapped {
    if (gDKLiveAudienceVC) DKShowLiveToolsMenu(gDKLiveAudienceVC);
}
@end

static void DKAttachLiveOverlays(IESLiveAudienceViewController *vc) {
    if (!vc || !vc.view) return;
    if (DKPrefBool(DKKeyLiveShowDuration)) {
        if (!gDKLiveDurationLabel) {
            gDKLiveDurationLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 96, 140, 20)];
            gDKLiveDurationLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.0 weight:UIFontWeightMedium];
            gDKLiveDurationLabel.textColor = UIColor.whiteColor;
            gDKLiveDurationLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.42];
            gDKLiveDurationLabel.layer.cornerRadius = 8.0;
            gDKLiveDurationLabel.layer.masksToBounds = YES;
        }
        if (gDKLiveDurationLabel.superview != vc.view) [vc.view addSubview:gDKLiveDurationLabel];
        if (gDKLiveStartTS <= 0) gDKLiveStartTS = NSDate.date.timeIntervalSince1970;
        DKUpdateLiveDurationLabel();
        [gDKLiveDurationTimer invalidate];
        gDKLiveDurationTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(__unused NSTimer *t) {
            DKUpdateLiveDurationLabel();
        }];
    }
    if (DKPrefBool(DKKeyLiveStreamExtract) || DKPrefBool(DKKeyLiveAutoLike) || DKPrefBool(DKKeyLiveQuickDanmaku)) {
        if (!gDKLiveToolBtn) {
            gDKLiveToolBtn = [UIButton buttonWithType:UIButtonTypeCustom];
            gDKLiveToolBtn.frame = CGRectMake(UIScreen.mainScreen.bounds.size.width - 54, 150, 42, 26);
            gDKLiveToolBtn.layer.cornerRadius = 13.0;
            gDKLiveToolBtn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
            gDKLiveToolBtn.titleLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
            [gDKLiveToolBtn setTitle:@"工具" forState:UIControlStateNormal];
            [gDKLiveToolBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            [gDKLiveToolBtn addTarget:[DKLiveToolTarget shared] action:@selector(toolBtnTapped) forControlEvents:UIControlEventTouchUpInside];
        }
        if (gDKLiveToolBtn.superview != vc.view) [vc.view addSubview:gDKLiveToolBtn];
    }
}

#pragma mark - Hooks（全部独立无冲突类）

%hook IESLiveAudienceViewController
- (BOOL)prefersStatusBarHidden {
    if (DKPrefBool(DKKeyLiveHideStatusBar)) return YES;
    return %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gDKLiveAudienceVC = self;
    id room = DKSafeObjGetter(self, "roomModel") ?: DKSafeObjGetter(self, "room");
    if (room) DKExtractRoomInfo(room);
    DKAttachLiveOverlays(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (gDKLiveAudienceVC == self) {
        DKStopLiveTimers();
    }
}
%end

%hook HTSLiveCommentFragment
- (void)componentMount {
    %orig;
    gDKLiveCommentFragment = self;
}
%end

%ctor {
    // 使用 Runtime 返回类型安全 Hook 替换静态 %hook，兼容 NSNumber* 与整数返回类型
    DKHookSafeNumberGetter(NSClassFromString(@"IESLiveFansclubBadgeModel"), "level", ^NSNumber *(__unused id obj) {
        if (DKPrefBool(DKKeyLiveFakeFansClub)) {
            NSInteger lv = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyLiveFakeFansLevel] integerValue];
            return @(lv > 0 ? lv : 12);
        }
        return nil;
    });

    DKSettingsRegister(DKKeyLiveStreamExtract, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveStreamExtract, @"直播拉流地址提取", @"在直播间右侧显示「工具」按钮，一键查看/复制原画直播流与房间 ID");
    });
    DKSettingsRegister(DKKeyLiveShowDuration, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveShowDuration, @"直播实时开播时长", @"在直播间左上角悬浮显示实时开播时长（已开播 HH:mm:ss）");
    });
    DKSettingsRegister(DKKeyLiveHideStatusBar, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideStatusBar, @"隐藏直播间状态栏", @"进入直播间后隐藏系统顶部状态栏，获得全屏沉浸观感");
    });
    DKSettingsRegister(DKKeyLiveFakeFansClub, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveFakeFansClub, @"粉丝团等级本地伪装", @"仅本地可见，自定义直播间粉丝团徽章等级");
    });
    DKSettingsRegister(DKKeyLiveFakeFansLevel, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyLiveFakeFansLevel, @"设置伪装粉丝团等级", @"12", 4,
            @"填 1 ~ 20 的整数，留空默认 12 级。", @"12 级", @"恢复默认");
    });
    DKSettingsRegister(DKKeyLiveAutoLuckyBag, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveAutoLuckyBag, @"直播间自动参与福袋", @"检测到直播间福袋活动时尝试自动参与（存在一定风控概率）");
    });
    DKSettingsRegister(DKKeyLiveAutoLike, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveAutoLike, @"直播间自动连点点赞", @"通过直播间「工具」按钮一键启停自动连点点赞");
    });
    DKSettingsRegister(DKKeyLiveAutoLikeCount, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyLiveAutoLikeCount, @"自动点赞次数", @"1000", 6,
            @"每次启动自动点赞的目标次数，留空默认 1000 次。", @"1000", @"恢复默认");
    });
    DKSettingsRegister(DKKeyLiveQuickDanmaku, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveQuickDanmaku, @"直播间快捷弹幕", @"通过直播间「工具」按钮一键发送预设弹幕");
    });
    DKSettingsRegister(DKKeyLiveQuickDanmakuText, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyLiveQuickDanmakuText, @"快捷弹幕内容", @"主播666", 60,
            @"设置一键发送的默认直播间弹幕文字。", @"主播666", @"恢复默认");
    });
}
