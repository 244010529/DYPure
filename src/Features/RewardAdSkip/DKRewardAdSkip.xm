//
//  DKRewardAdSkip.xm
//  跳过激励视频广告（基于 Yuki 0.1-2 公开符号重构为干净 Logos/ARC，独立广告类，零冲突）。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>

static void DKTriggerRewardAndClose(id controller) {
    if (!controller) return;
    @try {
        if ([controller respondsToSelector:@selector(setValue:forKey:)]) {
            @try { [controller setValue:@YES forKey:@"becomeEffective"]; } @catch (__unused NSException *e) {}
        }
        SEL sendSel = NSSelectorFromString(@"sendReward");
        if ([controller respondsToSelector:sendSel]) {
            ((void (*)(id, SEL))objc_msgSend)(controller, sendSel);
        }
        id delegate = [controller respondsToSelector:@selector(delegate)] ? [controller valueForKey:@"delegate"] : nil;
        SEL effSel = NSSelectorFromString(@"videoAdBecomeEffective:");
        if (delegate && [delegate respondsToSelector:effSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(delegate, effSel, controller);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @try {
                SEL closeSel = NSSelectorFromString(@"closeBtnClick:");
                SEL skipSel = NSSelectorFromString(@"handleSkip");
                if ([controller respondsToSelector:closeSel]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(controller, closeSel, nil);
                } else if ([controller respondsToSelector:skipSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(controller, skipSel);
                } else if ([controller isKindOfClass:UIViewController.class]) {
                    [(UIViewController *)controller dismissViewControllerAnimated:YES completion:nil];
                }
            } @catch (__unused NSException *e) {}
        });
    } @catch (__unused NSException *e) {}
}

%hook BDARewardedVideoAdBaseController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKPrefBool(DKKeySkipRewardVideoAd)) DKTriggerRewardAndClose(self);
}
%end

%hook BDARewardedVideoAdController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKPrefBool(DKKeySkipRewardVideoAd)) DKTriggerRewardAndClose(self);
}
%end

%hook CSJRewardedVideoDisplayViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKPrefBool(DKKeySkipRewardVideoAd)) DKTriggerRewardAndClose(self);
}
%end

%hook CSJNativeExpressRewardedVideoAdDisplayViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKPrefBool(DKKeySkipRewardVideoAd)) DKTriggerRewardAndClose(self);
}
%end

%hook CSJRewardFullScreenBaseVM
- (long long)rewardSkipDelaySecond {
    if (DKPrefBool(DKKeySkipRewardVideoAd)) return 0;
    return %orig;
}
- (long long)fullScreenSkipDelaySecond {
    if (DKPrefBool(DKKeySkipRewardVideoAd)) return 0;
    return %orig;
}
%end

%hook CSJExpressRewardFullScreenVM
- (long long)rewardSkipDelaySecond {
    if (DKPrefBool(DKKeySkipRewardVideoAd)) return 0;
    return %orig;
}
%end

%ctor {
    DKSettingsRegister(DKKeySkipRewardVideoAd, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySkipRewardVideoAd, @"跳过激励视频广告", @"打开激励视频后自动触发领奖回调并快速关闭广告页");
    });
}
