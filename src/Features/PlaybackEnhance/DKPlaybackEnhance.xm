//
//  DKPlaybackEnhance.xm
//  播放与画质增强（合并自 DYYY 3.0.2，零 Hook 冲突）。
//  包含：默认倍速、长按倍速、上下滑调倍速、自动连播、最高画质、禁自动进直播、悬浮倍速/清屏按钮、定时关闭。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdlib.h>

@interface AWEAwemePlayVideoViewController : UIViewController
@end

@interface AWEDPlayerFeedPlayerViewController : UIViewController
@end

@interface AWEPlayInteractionSpeedController : NSObject
@end

@interface AWEDSpeedCoreContainer : NSObject
@end

static BOOL gDKSpeedGestureActive = NO;
static CGFloat gDKSpeedGestureCurrent = 2.0;
static CGFloat gDKSpeedGestureStartY = 0.0;
static CGFloat gDKSpeedGestureLastX = 0.0;
static CGFloat gDKSpeedGestureLastY = 0.0;
static BOOL gDKSpeedIsLocked = NO;
static BOOL gDKSpeedWasLockedAtBegan = NO;
static BOOL gDKSpeedChangedInThisGesture = NO;
static BOOL gDKSpeedInLockZoneAtEnd = NO;
static BOOL gDKSpeedAdjustedInGesture = NO;
static BOOL gDKIsApplyingCustomSpeed = NO;
static __weak id gDKActiveSpeedController = nil;

static float DKParseFloatSetting(NSString *key, float fallback);
static UIWindow *DKPrimaryKeyWindow(void);
static __weak id gDKActivePlayerVC = nil;

static void DKApplyCustomSpeedNow(id controller, double speed) {
    if (speed < 0.25 || speed > 4.0) return;
    gDKIsApplyingCustomSpeed = YES;
    @try {
        if (controller && [controller respondsToSelector:@selector(changeSpeed:)]) {
            ((void (*)(id, SEL, double))objc_msgSend)(controller, @selector(changeSpeed:), speed);
        }
        id player = gDKActivePlayerVC;
        if (player && [player respondsToSelector:@selector(adjustPlaybackSpeed:)]) {
            ((void (*)(id, SEL, double))objc_msgSend)(player, @selector(adjustPlaybackSpeed:), speed);
        }
    } @catch (__unused NSException *e) {}
    gDKIsApplyingCustomSpeed = NO;
}

static double DKInterceptPlaybackSpeed(double incomingSpeed) {
    if (gDKIsApplyingCustomSpeed || !DKPrefBool(DKKeyLongPressSpeedGesture)) {
        return incomingSpeed;
    }
    // 非长按手势中恢复 1.0x，无论是否左右调过档位，都同步清除锁定态，避免下次下拉状态错乱
    if (!gDKSpeedGestureActive && fabs(incomingSpeed - 1.0) < 0.02) {
        gDKSpeedIsLocked = NO;
        gDKSpeedAdjustedInGesture = NO;
        return incomingSpeed;
    }
    if (!gDKSpeedAdjustedInGesture || gDKSpeedGestureCurrent < 0.5) {
        return incomingSpeed;
    }
    // 抖音原生在下滑锁定瞬间会硬编码写回 2.0x，这里强制改写为用户调好的倍速
    if (incomingSpeed > 1.05) {
        return (double)gDKSpeedGestureCurrent;
    }
    return incomingSpeed;
}

static NSString *DKFormatSpeedNumber(CGFloat speed) {
    NSString *s = [NSString stringWithFormat:@"%.2f", speed];
    while ([s containsString:@"."] && ([s hasSuffix:@"0"] || [s hasSuffix:@"."])) {
        s = [s substringToIndex:s.length - 1];
    }
    return s;
}

static NSRegularExpression *DKFastSpeedRegex(void) {
    static NSRegularExpression *regex = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        regex = [NSRegularExpression regularExpressionWithPattern:@"\\d+(?:\\.\\d+)?(?=\\s*[xX×倍])" options:0 error:nil];
    });
    return regex;
}

static BOOL DKShouldOverrideFastSpeedTip(void) {
    if (!DKPrefBool(DKKeyLongPressSpeedGesture) || !gDKSpeedAdjustedInGesture || gDKSpeedGestureCurrent < 0.5) return NO;
    // 手势进行中，或松手后持续锁定期间（切视频时会重置 gDKSpeedAdjustedInGesture = NO）
    return YES;
}

static BOOL DKIsFastSpeedTipString(NSString *txt) {
    if (!txt.length || txt.length > 32) return NO;
    return [txt containsString:@"松手锁定"] || [txt containsString:@"倍速"] || [txt containsString:@"锁定"];
}

// 供统一 UILabel Hook 在 setText:/setAttributedText: 写入瞬间同步改写（0 帧闪烁，彻底根治跳回 2 倍）
NSString *DKRewriteFastSpeedTextIfNeeded(NSString *text) {
    if (!DKShouldOverrideFastSpeedTip() || !DKIsFastSpeedTipString(text)) return text;
    NSString *numStr = DKFormatSpeedNumber(gDKSpeedGestureCurrent);
    return [DKFastSpeedRegex() stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:numStr];
}

NSAttributedString *DKRewriteFastSpeedAttributedTextIfNeeded(NSAttributedString *attrText) {
    if (!DKShouldOverrideFastSpeedTip() || !attrText.length) return attrText;
    NSString *raw = attrText.string;
    if (!DKIsFastSpeedTipString(raw)) return attrText;
    NSArray<NSTextCheckingResult *> *matches = [DKFastSpeedRegex() matchesInString:raw options:0 range:NSMakeRange(0, raw.length)];
    if (!matches.count) return attrText;
    NSString *numStr = DKFormatSpeedNumber(gDKSpeedGestureCurrent);
    NSMutableAttributedString *mut = [attrText mutableCopy];
    for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
        [mut replaceCharactersInRange:m.range withString:numStr];
    }
    return mut;
}

static void DKSyncFastSpeedTipLabels(CGFloat speed) {
    if (speed <= 0.0) return;
    UIWindow *win = DKPrimaryKeyWindow();
    if (!win) return;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:win];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v.hidden || v.alpha <= 0.01) continue;
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *lbl = (UILabel *)v;
            if (lbl.attributedText.length && DKIsFastSpeedTipString(lbl.attributedText.string)) {
                NSAttributedString *rep = DKRewriteFastSpeedAttributedTextIfNeeded(lbl.attributedText);
                if (![rep.string isEqualToString:lbl.attributedText.string]) {
                    lbl.attributedText = rep;
                    [lbl sizeToFit];
                }
            } else if (lbl.text.length && DKIsFastSpeedTipString(lbl.text)) {
                NSString *rep = DKRewriteFastSpeedTextIfNeeded(lbl.text);
                if (![rep isEqualToString:lbl.text]) {
                    lbl.text = rep;
                    [lbl sizeToFit];
                }
            }
        }
        [queue addObjectsFromArray:v.subviews];
    }
}

static double DKEffectiveLongPressFastSpeed(double origValue) {
    if (DKPrefBool(DKKeyLongPressSpeedGesture) && gDKSpeedAdjustedInGesture && gDKSpeedGestureCurrent >= 0.5) {
        return (double)gDKSpeedGestureCurrent;
    }
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyLongPressSpeedValue];
    if (raw.length) return (double)DKParseFloatSetting(DKKeyLongPressSpeedValue, 2.0f);
    return origValue;
}

static void DKHandleLongPressSpeedGesture(id controller, id gesture) {
    if (!DKPrefBool(DKKeyLongPressSpeedGesture)) return;
    if (![gesture isKindOfClass:UIGestureRecognizer.class]) return;
    UIGestureRecognizer *g = (UIGestureRecognizer *)gesture;
    CGPoint loc = [g locationInView:g.view];
    gDKActiveSpeedController = controller;

    if (g.state == UIGestureRecognizerStateBegan) {
        gDKSpeedGestureStartY = loc.y;
        gDKSpeedGestureLastX = loc.x;
        gDKSpeedGestureLastY = loc.y;
        gDKSpeedGestureActive = YES;
        gDKSpeedWasLockedAtBegan = gDKSpeedIsLocked;
        gDKSpeedChangedInThisGesture = NO;
        gDKSpeedInLockZoneAtEnd = NO;
        if (!gDKSpeedIsLocked) {
            gDKSpeedAdjustedInGesture = NO;
            gDKSpeedGestureCurrent = (CGFloat)DKParseFloatSetting(DKKeyLongPressSpeedValue, 2.0f);
        }
    } else if (g.state == UIGestureRecognizerStateChanged && gDKSpeedGestureActive) {
        // 实时判定当前是否在下拉锁定区（>= 36pt）：在锁定区内暂停左右调档，抬回上方立即恢复左右调档
        BOOL inLockZone = (loc.y - gDKSpeedGestureStartY >= 36.0);
        gDKSpeedInLockZoneAtEnd = inLockZone;
        if (inLockZone) {
            gDKSpeedGestureLastX = loc.x;
            gDKSpeedGestureLastY = loc.y;
            return;
        }

        CGFloat deltaX = loc.x - gDKSpeedGestureLastX;
        CGFloat deltaY = loc.y - gDKSpeedGestureLastY;
        // 水平位移 >= 16pt 且明显偏水平（|dx| > |dy| * 1.5）时调节 0.25x 档位
        if (fabs(deltaX) >= 16.0 && fabs(deltaX) > fabs(deltaY) * 1.5) {
            CGFloat nextSpeed = gDKSpeedGestureCurrent + ((deltaX > 0) ? 0.25 : -0.25);
            nextSpeed = MAX(0.5, MIN(3.0, nextSpeed));
            if (fabs(nextSpeed - gDKSpeedGestureCurrent) > 0.01) {
                gDKSpeedGestureCurrent = nextSpeed;
                gDKSpeedGestureLastX = loc.x;
                gDKSpeedGestureLastY = loc.y;
                gDKSpeedAdjustedInGesture = YES;
                gDKSpeedChangedInThisGesture = YES;
                DKApplyCustomSpeedNow(controller, (double)nextSpeed);
                DKSyncFastSpeedTipLabels(nextSpeed);
                UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [fb impactOccurred];
            }
        }
    } else if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        gDKSpeedGestureActive = NO;
        __weak id weakCtrl = controller;
        if (gDKSpeedWasLockedAtBegan && gDKSpeedInLockZoneAtEnd && !gDKSpeedChangedInThisGesture) {
            // 第二次下拉（未重新调档）→ 解除固定倍速，恢复 1.0x 正常播放
            gDKSpeedIsLocked = NO;
            gDKSpeedAdjustedInGesture = NO;
            DKApplyCustomSpeedNow(weakCtrl, 1.0);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (!gDKSpeedIsLocked && !gDKSpeedGestureActive) {
                    DKApplyCustomSpeedNow(weakCtrl ?: gDKActiveSpeedController, 1.0);
                }
            });
            UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
            [fb impactOccurred];
        } else if (gDKSpeedInLockZoneAtEnd) {
            // 第一次下拉（或已锁定下调新档位后再下拉）→ 固定当前倍速
            gDKSpeedIsLocked = YES;
            if (gDKSpeedAdjustedInGesture) {
                double lockedSpeed = (double)gDKSpeedGestureCurrent;
                DKSyncFastSpeedTipLabels(gDKSpeedGestureCurrent);
                DKApplyCustomSpeedNow(weakCtrl, lockedSpeed);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (gDKSpeedIsLocked && gDKSpeedAdjustedInGesture) {
                        DKApplyCustomSpeedNow(weakCtrl ?: gDKActiveSpeedController, lockedSpeed);
                        DKSyncFastSpeedTipLabels(gDKSpeedGestureCurrent);
                    }
                });
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.20 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (gDKSpeedIsLocked && gDKSpeedAdjustedInGesture) {
                        DKApplyCustomSpeedNow(weakCtrl ?: gDKActiveSpeedController, lockedSpeed);
                        DKSyncFastSpeedTipLabels(gDKSpeedGestureCurrent);
                    }
                });
            }
        } else if (!gDKSpeedWasLockedAtBegan) {
            // 未下拉锁定，松手恢复正常
            gDKSpeedIsLocked = NO;
            gDKSpeedAdjustedInGesture = NO;
        } else if (gDKSpeedChangedInThisGesture) {
            // 原本处于锁定态且上方调了新档位直接松手：保持锁定在新档位
            double lockedSpeed = (double)gDKSpeedGestureCurrent;
            DKApplyCustomSpeedNow(weakCtrl, lockedSpeed);
            DKSyncFastSpeedTipLabels(gDKSpeedGestureCurrent);
        }
    }
}

static NSTimer *gDKTimerClose = nil;
static NSDate *gDKTimerCloseTarget = nil;
static BOOL gDKClearScreenActive = NO;
static float gDKCurrentFloatSpeed = 1.0f;

static float DKParseFloatSetting(NSString *key, float fallback) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:key];
    if (!raw.length) return fallback;
    float v = [raw floatValue];
    return (v >= 0.25f && v <= 4.0f) ? v : fallback;
}

static NSArray<NSNumber *> *DKFloatSpeedOptions(void) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyFloatSpeedValues];
    if (!raw.length) raw = @"1.0,1.25,1.5,2.0";
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    NSMutableArray<NSNumber *> *list = [NSMutableArray array];
    for (NSString *part in [norm componentsSeparatedByString:@","]) {
        float v = [[part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] floatValue];
        if (v >= 0.25f && v <= 4.0f) [list addObject:@(v)];
    }
    return list.count ? list : @[@(1.0f), @(1.25f), @(1.5f), @(2.0f)];
}

#pragma mark - 定时关闭

void DKShowTimerCloseSheet(UIViewController *presenter) {
    if (!presenter) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"定时关闭抖音"
        message:gDKTimerCloseTarget ? [NSString stringWithFormat:@"当前将在 %.0f 分钟后自动退出",
            MAX(1.0, [gDKTimerCloseTarget timeIntervalSinceNow] / 60.0)] : @"选择倒计时结束后自动退出应用"
        preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSNumber *> *mins = @[@15, @30, @45, @60, @90];
    for (NSNumber *m in mins) {
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ 分钟后关闭", m]
            style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [gDKTimerClose invalidate];
            gDKTimerCloseTarget = [NSDate dateWithTimeIntervalSinceNow:m.doubleValue * 60.0];
            gDKTimerClose = [NSTimer scheduledTimerWithTimeInterval:m.doubleValue * 60.0 repeats:NO block:^(__unused NSTimer *t) {
                gDKTimerCloseTarget = nil;
                exit(0);
            }];
        }]];
    }
    if (gDKTimerClose) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消定时关闭" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            [gDKTimerClose invalidate];
            gDKTimerClose = nil;
            gDKTimerCloseTarget = nil;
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

#pragma mark - 轻量悬浮按钮（倍速 / 一键清屏）

@interface DKFloatingToolButton : UIButton
@property (nonatomic, copy) NSString *posKeyX;
@property (nonatomic, copy) NSString *posKeyY;
@end

@implementation DKFloatingToolButton
- (instancetype)initWithTitle:(NSString *)title posKeyX:(NSString *)kx posKeyY:(NSString *)ky defaultY:(CGFloat)dy {
    self = [super initWithFrame:CGRectMake(0, 0, 44, 44)];
    if (self) {
        _posKeyX = [kx copy];
        _posKeyY = [ky copy];
        self.layer.cornerRadius = 22.0;
        self.layer.masksToBounds = YES;
        self.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.55];
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.25].CGColor;
        self.layer.borderWidth = 0.8;
        self.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        [self setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [self setTitle:title forState:UIControlStateNormal];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dk_handlePan:)];
        [self addGestureRecognizer:pan];
        CGRect sb = UIScreen.mainScreen.bounds;
        NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
        CGFloat x = [ud objectForKey:kx] ? [ud doubleForKey:kx] : (sb.size.width - 34.0);
        CGFloat y = [ud objectForKey:ky] ? [ud doubleForKey:ky] : dy;
        self.center = CGPointMake(MAX(26, MIN(sb.size.width - 26, x)), MAX(80, MIN(sb.size.height - 100, y)));
    }
    return self;
}

- (void)dk_handlePan:(UIPanGestureRecognizer *)pan {
    UIView *sv = self.superview;
    if (!sv) return;
    CGPoint delta = [pan translationInView:sv];
    [pan setTranslation:CGPointZero inView:sv];
    CGPoint c = CGPointMake(self.center.x + delta.x, self.center.y + delta.y);
    CGRect b = sv.bounds;
    c.x = MAX(24, MIN(b.size.width - 24, c.x));
    c.y = MAX(60, MIN(b.size.height - 80, c.y));
    self.center = c;
    if (pan.state == UIGestureRecognizerStateEnded) {
        [NSUserDefaults.standardUserDefaults setDouble:c.x forKey:self.posKeyX];
        [NSUserDefaults.standardUserDefaults setDouble:c.y forKey:self.posKeyY];
    }
}
@end

static DKFloatingToolButton *gDKSpeedBtn = nil;
static DKFloatingToolButton *gDKClearBtn = nil;

static UIWindow *DKPrimaryKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) return w;
        }
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

static void DKApplyClearScreenToWindow(UIWindow *window, BOOL clear) {
    if (!window) return;
    Class stackCls = NSClassFromString(@"AWEElementStackView");
    Class topBarCls = NSClassFromString(@"AWEFeedTopBarContainer");
    Class tabBarCls = NSClassFromString(@"AWENormalModeTabBar");
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    while (queue.count) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v == gDKClearBtn || v == gDKSpeedBtn) continue;
        if ((stackCls && [v isKindOfClass:stackCls]) ||
            (topBarCls && [v isKindOfClass:topBarCls]) ||
            (tabBarCls && [v isKindOfClass:tabBarCls])) {
            v.alpha = clear ? 0.0 : 1.0;
            continue;
        }
        [queue addObjectsFromArray:v.subviews];
    }
}

@interface DKFloatingToolController : NSObject
+ (instancetype)shared;
- (void)refreshButtons;
- (void)speedTapped;
- (void)clearTapped;
@end

@implementation DKFloatingToolController
+ (instancetype)shared {
    static DKFloatingToolController *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [DKFloatingToolController new]; });
    return inst;
}

- (void)refreshButtons {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *win = DKPrimaryKeyWindow();
        if (!win) return;
        if (DKPrefBool(DKKeyFloatSpeedButton)) {
            if (!gDKSpeedBtn) {
                gDKCurrentFloatSpeed = DKParseFloatSetting(DKKeyDefaultPlaybackSpeed, 1.0f);
                gDKSpeedBtn = [[DKFloatingToolButton alloc] initWithTitle:[NSString stringWithFormat:@"%.2gx", gDKCurrentFloatSpeed]
                    posKeyX:@"DYKillerFloatSpeedX" posKeyY:@"DYKillerFloatSpeedY" defaultY:UIScreen.mainScreen.bounds.size.height * 0.42];
                [gDKSpeedBtn addTarget:self action:@selector(speedTapped) forControlEvents:UIControlEventTouchUpInside];
            }
            if (gDKSpeedBtn.superview != win) [win addSubview:gDKSpeedBtn];
            gDKSpeedBtn.hidden = NO;
            [win bringSubviewToFront:gDKSpeedBtn];
        } else if (gDKSpeedBtn) {
            gDKSpeedBtn.hidden = YES;
        }

        if (DKPrefBool(DKKeyFloatClearButton)) {
            if (!gDKClearBtn) {
                gDKClearBtn = [[DKFloatingToolButton alloc] initWithTitle:@"清屏"
                    posKeyX:@"DYKillerFloatClearX" posKeyY:@"DYKillerFloatClearY" defaultY:UIScreen.mainScreen.bounds.size.height * 0.50];
                [gDKClearBtn addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
            }
            if (gDKClearBtn.superview != win) [win addSubview:gDKClearBtn];
            gDKClearBtn.hidden = NO;
            [win bringSubviewToFront:gDKClearBtn];
        } else if (gDKClearBtn) {
            if (gDKClearScreenActive) {
                gDKClearScreenActive = NO;
                DKApplyClearScreenToWindow(win, NO);
            }
            gDKClearBtn.hidden = YES;
        }
    });
}

- (void)speedTapped {
    NSArray<NSNumber *> *opts = DKFloatSpeedOptions();
    NSUInteger nextIdx = 0;
    for (NSUInteger i = 0; i < opts.count; i++) {
        if (fabsf(opts[i].floatValue - gDKCurrentFloatSpeed) < 0.05f) {
            nextIdx = (i + 1) % opts.count;
            break;
        }
    }
    gDKCurrentFloatSpeed = opts[nextIdx].floatValue;
    [gDKSpeedBtn setTitle:[NSString stringWithFormat:@"%.2gx", gDKCurrentFloatSpeed] forState:UIControlStateNormal];
    id player = gDKActivePlayerVC;
    if (player && [player respondsToSelector:@selector(adjustPlaybackSpeed:)]) {
        @try { ((void (*)(id, SEL, double))objc_msgSend)(player, @selector(adjustPlaybackSpeed:), (double)gDKCurrentFloatSpeed); }
        @catch (__unused NSException *e) {}
    }
}

- (void)clearTapped {
    gDKClearScreenActive = !gDKClearScreenActive;
    [gDKClearBtn setTitle:(gDKClearScreenActive ? @"恢复" : @"清屏") forState:UIControlStateNormal];
    DKApplyClearScreenToWindow(DKPrimaryKeyWindow(), gDKClearScreenActive);
}
@end

#pragma mark - 倍速 / 自动连播 / 画质 / 禁自动进直播 Hooks（全部零冲突）

%hook AWEAwemePlayVideoViewController
- (void)prepareForDisplay {
    %orig;
    gDKActivePlayerVC = self;
    gDKSpeedAdjustedInGesture = NO;
    gDKSpeedIsLocked = NO;
    float target = DKPrefBool(DKKeyFloatSpeedButton) && !DKPrefBool(DKKeyFloatSpeedAutoRestore)
        ? gDKCurrentFloatSpeed
        : DKParseFloatSetting(DKKeyDefaultPlaybackSpeed, 1.0f);
    if (fabsf(target - 1.0f) > 0.01f && [self respondsToSelector:@selector(adjustPlaybackSpeed:)]) {
        gDKCurrentFloatSpeed = target;
        if (gDKSpeedBtn) [gDKSpeedBtn setTitle:[NSString stringWithFormat:@"%.2gx", target] forState:UIControlStateNormal];
        @try { ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(adjustPlaybackSpeed:), (double)target); }
        @catch (__unused NSException *e) {}
    }
}
- (void)adjustPlaybackSpeed:(double)speed {
    %orig(DKInterceptPlaybackSpeed(speed));
}
%end

%hook AWEDPlayerFeedPlayerViewController
- (void)prepareForDisplay {
    %orig;
    gDKActivePlayerVC = self;
    gDKSpeedAdjustedInGesture = NO;
    gDKSpeedIsLocked = NO;
    float target = DKPrefBool(DKKeyFloatSpeedButton) && !DKPrefBool(DKKeyFloatSpeedAutoRestore)
        ? gDKCurrentFloatSpeed
        : DKParseFloatSetting(DKKeyDefaultPlaybackSpeed, 1.0f);
    if (fabsf(target - 1.0f) > 0.01f && [self respondsToSelector:@selector(adjustPlaybackSpeed:)]) {
        @try { ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(adjustPlaybackSpeed:), (double)target); }
        @catch (__unused NSException *e) {}
    }
}
- (void)adjustPlaybackSpeed:(double)speed {
    %orig(DKInterceptPlaybackSpeed(speed));
}
%end

%hook AWEPlayInteractionSpeedController
- (double)longPressFastSpeedValue {
    return DKEffectiveLongPressFastSpeed(%orig);
}
- (void)changeSpeed:(double)speed {
    %orig(DKInterceptPlaybackSpeed(speed));
}
- (void)handleLongPressFastSpeed:(UILongPressGestureRecognizer *)gesture {
    %orig;
    DKHandleLongPressSpeedGesture(self, gesture);
}
%end

%hook AWEDSpeedCoreContainer
- (double)longPressFastSpeedValue {
    return DKEffectiveLongPressFastSpeed(%orig);
}
- (void)changeSpeed:(double)speed {
    %orig(DKInterceptPlaybackSpeed(speed));
}
- (void)handleFastSpeed:(id)gesture {
    %orig;
    DKHandleLongPressSpeedGesture(self, gesture);
}
%end

%hook AWEDSpeedFeedContainer
- (double)longPressFastSpeedValue {
    return DKEffectiveLongPressFastSpeed(%orig);
}
%end

%hook AFDPureModePageLongPressFastSpeedController
- (double)longPressFastSpeedValue {
    return DKEffectiveLongPressFastSpeed(%orig);
}
%end

%hook AWEFeedIPhoneAutoPlayManager
- (BOOL)isAutoPlayOpen {
    if (DKPrefBool(DKKeyAutoPlayNext)) return YES;
    return %orig;
}
- (NSInteger)getFeedIphoneAutoPlayState {
    if (DKPrefBool(DKKeyAutoPlayNext)) return 1;
    return %orig;
}
%end

%hook AWEAwemeDetailContainerPlayControlConfig
- (BOOL)enableUserProfilePostAutoPlay {
    if (DKPrefBool(DKKeyAutoPlayNext)) return YES;
    return %orig;
}
%end

%hook AWEVideoModel
- (id)playURL {
    if (DKPrefBool(DKKeyHighestVideoQuality) && [self respondsToSelector:@selector(bitrateModels)]) {
        @try {
            NSArray *models = ((id (*)(id, SEL))objc_msgSend)(self, @selector(bitrateModels));
            if ([models isKindOfClass:NSArray.class] && models.count > 1) {
                id best = nil;
                long long maxBitrate = -1;
                for (id bm in models) {
                    id br = [bm valueForKey:@"bitRate"];
                    long long v = [br respondsToSelector:@selector(longLongValue)] ? [br longLongValue] : 0;
                    if (v > maxBitrate) { maxBitrate = v; best = bm; }
                }
                id urlModel = best ? [best valueForKey:@"playAddr"] : nil;
                if (urlModel) return urlModel;
            }
        } @catch (__unused NSException *e) {}
    }
    return %orig;
}
%end

%hook AWELiveGuideElement
- (BOOL)enableAutoEnterRoom {
    if (DKPrefBool(DKKeyDisableAutoEnterLive)) return NO;
    return %orig;
}
- (BOOL)enableNewAutoEnter {
    if (DKPrefBool(DKKeyDisableAutoEnterLive)) return NO;
    return %orig;
}
%end

%ctor {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        [[DKFloatingToolController shared] refreshButtons];
    }];

    DKSettingsRegister(DKKeyDefaultPlaybackSpeed, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyDefaultPlaybackSpeed, @"默认播放倍速", @"1.0", 8,
            @"范围 0.25 ~ 4.0（如 1.25 / 1.5 / 2.0），留空为默认 1.0 倍速。", @"1.0x", @"恢复默认");
    });
    DKSettingsRegister(DKKeyLongPressSpeedValue, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyLongPressSpeedValue, @"长按倍速数值", @"2.0", 8,
            @"长按视频左右两侧时的倍速，范围 0.25 ~ 4.0，留空使用抖音默认。", @"默认", @"恢复默认");
    });
    DKSettingsRegister(DKKeyLongPressSpeedGesture, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLongPressSpeedGesture, @"左右滑动调节倍速",
            @"长按倍速不松手时，左右每滑动 16pt 调节 0.25x（左滑减速、右滑加速，0.5x~3.0x），实时更新「下滑松手锁定 X 倍」文案且下滑松手锁定为当前倍速");
    });
    DKSettingsRegister(DKKeyFloatSpeedButton, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatSpeedButton, @"悬浮快捷倍速按钮", @"在屏幕显示可拖动的悬浮倍速切换按钮"), ^{
            [[DKFloatingToolController shared] refreshButtons];
        });
    });
    DKSettingsRegister(DKKeyFloatSpeedValues, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyFloatSpeedValues, @"快捷倍速档位", @"1.0,1.25,1.5,2.0", 40,
            @"点击悬浮倍速按钮循环切换的档位，用逗号分隔。", @"1.0,1.25,1.5,2.0", @"恢复默认");
    });
    DKSettingsRegister(DKKeyFloatSpeedAutoRestore, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyFloatSpeedAutoRestore, @"切视频自动恢复默认倍速", @"开启悬浮倍速后，滑动切换视频自动回到默认倍速");
    });
    DKSettingsRegister(DKKeyFloatClearButton, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyFloatClearButton, @"悬浮一键清屏按钮", @"在屏幕显示可拖动的一键隐藏/恢复播放页 UI 按钮"), ^{
            [[DKFloatingToolController shared] refreshButtons];
        });
    });
    DKSettingsRegister(DKKeyAutoPlayNext, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyAutoPlayNext, @"启用自动连播", @"当前视频播放完毕自动下滑至下一条作品");
    });
    DKSettingsRegister(DKKeyHighestVideoQuality, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyHighestVideoQuality, @"提高视频画质", @"优先选择码率最高的视频流播放");
    });
    DKSettingsRegister(DKKeyDisableAutoEnterLive, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDisableAutoEnterLive, @"禁用自动进入直播", @"禁止在推荐流预览直播时倒计时自动进入直播间");
    });
    DKSettingsRegister(DKKeyLongPressTimerClose, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLongPressTimerClose, @"长按面板显示定时关闭", @"在作品长按面板中添加「定时关闭」入口");
    });
}
