//
//  DKAntiDetect.xm
//  防检测与弹窗绕过（合并自 DYYY 3.0.2 + 低版本/非官方渠道 UI 层兜底加固）。
//  包含：屏蔽更新检测、UI 层兜底拦截“当前应用版本过低/非官方渠道下载”、去青少年弹窗、
//  隐藏流量提醒、忽略投屏 VPN 检测、禁止 ABTest 远程下发。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>

#pragma mark - 业务层防检测（更新 / 青少年 / 投屏 VPN / ABTest）

%hook AWEVersionUpdateManager
- (void)startVersionUpdateWorkflow:(id)wf completion:(id)comp {
    if (DKPrefBool(DKKeyBlockVersionUpdate)) return;
    %orig;
}
- (id)workflow {
    if (DKPrefBool(DKKeyBlockVersionUpdate)) return nil;
    return %orig;
}
- (id)badgeModule {
    if (DKPrefBool(DKKeyBlockVersionUpdate)) return nil;
    return %orig;
}
%end

%hook AWETeenModeAlertView
- (void)show {
    if (DKPrefBool(DKKeyHideTeenModeAlert)) return;
    %orig;
}
%end

%hook AWETeenModeSimpleAlertView
- (void)show {
    if (DKPrefBool(DKKeyHideTeenModeAlert)) return;
    %orig;
}
%end

%hook BDByteCastEnvInfo
- (BOOL)isVPNActive {
    if (DKPrefBool(DKKeyIgnoreCastVPNCheck)) return NO;
    return %orig;
}
- (void)setIsVPNActive:(BOOL)active {
    %orig(DKPrefBool(DKKeyIgnoreCastVPNCheck) ? NO : active);
}
%end

%hook BDByteCastMonitorManager
- (NSInteger)netVPNStatus {
    if (DKPrefBool(DKKeyIgnoreCastVPNCheck)) return 0;
    return %orig;
}
- (void)setNetVPNStatus:(NSInteger)st {
    %orig(DKPrefBool(DKKeyIgnoreCastVPNCheck) ? 0 : st);
}
%end

%hook BDByteCastNetUtilities
- (NSInteger)getVPNStatus {
    if (DKPrefBool(DKKeyIgnoreCastVPNCheck)) return 0;
    return %orig;
}
%end

%hook BDByteCastUtils
+ (NSInteger)netVPNStatus {
    if (DKPrefBool(DKKeyIgnoreCastVPNCheck)) return 0;
    return %orig;
}
%end

%hook BDByteScreenCastContext
- (BOOL)isVPNActive {
    if (DKPrefBool(DKKeyIgnoreCastVPNCheck)) return NO;
    return %orig;
}
- (void)setIsVPNActive:(BOOL)active {
    %orig(DKPrefBool(DKKeyIgnoreCastVPNCheck) ? NO : active);
}
%end

%hook AWEABTestManager
- (void)fetchConfiguration:(id)arg {
    if (DKPrefBool(DKKeyABTestBlockEnabled)) return;
    %orig;
}
- (void)fetchConfigurationWithRetry:(BOOL)retry completion:(id)comp {
    if (DKPrefBool(DKKeyABTestBlockEnabled)) return;
    %orig;
}
- (void)incrementalUpdateData:(id)data unchangedKeyList:(id)keys {
    if (DKPrefBool(DKKeyABTestBlockEnabled)) return;
    %orig;
}
%end

#pragma mark - UI 层兜底防「版本过低 / 非官方渠道下载」弹窗加固（线程安全，严禁误删主 Window）

static BOOL DKLowVersionUIGuardEnabled(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    if ([ud objectForKey:DKKeyBlockLowVersionAlertUI] == nil) return YES; // 默认开启保护
    return [ud boolForKey:DKKeyBlockLowVersionAlertUI];
}

static BOOL DKTextMatchesBlockedAlert(NSString *text) {
    if (![text isKindOfClass:NSString.class] || text.length < 4) return NO;
    static NSArray<NSString *> *patterns = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        patterns = @[
            @"当前应用版本过低",
            @"应用版本过低",
            @"版本过低",
            @"非官方渠道下载",
            @"非官方渠道",
            @"前往官方渠道下载",
            @"下载官方正版"
        ];
    });
    for (NSString *p in patterns) {
        if ([text rangeOfString:p].location != NSNotFound) return YES;
    }
    return NO;
}

static BOOL DKTextMatchesCellularAlert(NSString *text) {
    if (!DKPrefBool(DKKeyHideCellularAlert) || ![text isKindOfClass:NSString.class]) return NO;
    return ([text rangeOfString:@"移动网络"].location != NSNotFound && [text rangeOfString:@"流量"].location != NSNotFound)
        || [text rangeOfString:@"非Wi-Fi"].location != NSNotFound;
}

static BOOL DKViewTreeContainsBlockedAlertText(UIView *root, NSUInteger depth) {
    if (!root || depth > 14) return NO;
    if ([root isKindOfClass:UILabel.class]) {
        NSString *t = ((UILabel *)root).text;
        if (DKTextMatchesBlockedAlert(t) || DKTextMatchesCellularAlert(t)) return YES;
    } else if ([root isKindOfClass:UITextView.class]) {
        NSString *t = ((UITextView *)root).text;
        if (DKTextMatchesBlockedAlert(t) || DKTextMatchesCellularAlert(t)) return YES;
    } else if ([root isKindOfClass:UIButton.class]) {
        NSString *t = [((UIButton *)root) titleForState:UIControlStateNormal];
        if (DKTextMatchesBlockedAlert(t)) return YES;
    }
    for (UIView *sub in root.subviews) {
        if (DKViewTreeContainsBlockedAlertText(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL DKIsSafeAlertContainerToRemove(UIView *view, UIWindow *window) {
    if (!view || !window) return NO;
    if (view == window || [view isKindOfClass:UIWindow.class]) return NO;
    if (view == window.rootViewController.view) return NO;
    // 绝不移除包含 TabBar 或核心导航栈的主视图
    if ([view.nextResponder isKindOfClass:UITabBarController.class]) return NO;
    if ([view.nextResponder isKindOfClass:UINavigationController.class]) return NO;
    NSString *clsName = NSStringFromClass(view.class);
    if ([clsName containsString:@"Alert"] || [clsName containsString:@"Dialog"] ||
        [clsName containsString:@"Popup"] || [clsName containsString:@"Modal"] ||
        [clsName containsString:@"DUX"] || [clsName containsString:@"Overlay"] ||
        [clsName containsString:@"Mask"]) {
        return YES;
    }
    // 如果是直接挂载在 window 上且不是 rootVC.view 的覆盖层容器，也允许安全移除
    if (view.superview == window) return YES;
    return NO;
}

static void DKSweepBlockedAlertsOnMain(void) {
    if (!DKLowVersionUIGuardEnabled() && !DKPrefBool(DKKeyHideCellularAlert)) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKSweepBlockedAlertsOnMain(); });
        return;
    }
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
            if (win.hidden || win.alpha <= 0.01) continue;
            // 1. 优先检查顶层 presentedViewController（如 UIAlertController / DUXAlertDialog）
            UIViewController *top = win.rootViewController;
            while (top.presentedViewController) top = top.presentedViewController;
            if (top && top != win.rootViewController) {
                BOOL matched = NO;
                if ([top isKindOfClass:UIAlertController.class]) {
                    UIAlertController *ac = (UIAlertController *)top;
                    matched = DKTextMatchesBlockedAlert(ac.title) || DKTextMatchesBlockedAlert(ac.message)
                           || DKTextMatchesCellularAlert(ac.title) || DKTextMatchesCellularAlert(ac.message);
                } else if (top.viewIfLoaded) {
                    matched = DKViewTreeContainsBlockedAlertText(top.viewIfLoaded, 0);
                }
                if (matched) {
                    [top dismissViewControllerAnimated:NO completion:nil];
                    continue;
                }
            }
            // 2. 检查挂载在 window 上层的自定义弹窗容器与蒙层（绝不触碰主 Window 与 rootVC.view）
            NSArray<UIView *> *subs = [win.subviews copy];
            for (UIView *sub in subs) {
                if (!DKIsSafeAlertContainerToRemove(sub, win)) continue;
                if (DKViewTreeContainsBlockedAlertText(sub, 0)) {
                    sub.hidden = YES;
                    sub.userInteractionEnabled = NO;
                    [sub removeFromSuperview];
                }
            }
        }
    }
}

%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)flag completion:(void (^)(void))completion {
    if (DKLowVersionUIGuardEnabled() && vc) {
        if ([vc isKindOfClass:UIAlertController.class]) {
            UIAlertController *ac = (UIAlertController *)vc;
            if (DKTextMatchesBlockedAlert(ac.title) || DKTextMatchesBlockedAlert(ac.message) ||
                DKTextMatchesCellularAlert(ac.title) || DKTextMatchesCellularAlert(ac.message)) {
                if (completion) completion();
                return;
            }
        } else if (vc.viewIfLoaded && DKViewTreeContainsBlockedAlertText(vc.viewIfLoaded, 0)) {
            if (completion) completion();
            return;
        }
    }
    %orig;
    if (DKLowVersionUIGuardEnabled()) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DKSweepBlockedAlertsOnMain();
        });
    }
}
%end

%ctor {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DKSweepBlockedAlertsOnMain();
        });
    }];

    DKSettingsRegister(DKKeyBlockVersionUpdate, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyBlockVersionUpdate, @"屏蔽版本更新检测", @"拦截抖音后台版本更新流程与升级红点");
    });
    DKSettingsRegister(DKKeyBlockLowVersionAlertUI, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyBlockLowVersionAlertUI, @"拦截版本过低/非官方渠道弹窗",
            @"UI 层兜底拦截含「当前应用版本过低」「非官方渠道下载」字样的强制弹窗与蒙层（默认开启，安全不误删主窗口）");
        if ([NSUserDefaults.standardUserDefaults objectForKey:DKKeyBlockLowVersionAlertUI] == nil) {
            item.isSwitchOn = YES;
        }
        return item;
    });
    DKSettingsRegister(DKKeyHideTeenModeAlert, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyHideTeenModeAlert, @"去青少年模式弹窗", @"自动拦截启动时的青少年模式提醒弹窗");
    });
    DKSettingsRegister(DKKeyHideCellularAlert, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyHideCellularAlert, @"隐藏流量提醒弹窗", @"拦截非 Wi-Fi 环境下播放视频的移动流量提示");
    });
    DKSettingsRegister(DKKeyIgnoreCastVPNCheck, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyIgnoreCastVPNCheck, @"忽略投屏 VPN 检测", @"允许在开启 VPN/代理时正常使用局域网投屏功能");
    });
    DKSettingsRegister(DKKeyABTestBlockEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyABTestBlockEnabled, @"禁止 ABTest 远程下发", @"阻断抖音远程拉取 ABTest 实验配置覆盖本地界面");
    });
}
