//
//  DKInteractionEnhance.xm
//  交互防误触与快捷操作（合并自 DYYY 3.0.2，零 Hook 冲突）。
//  包含：禁首页刷新、关注/收藏二次确认、自动勾选原图、资料页默认进作品、长按复制简介、双指长按呼出设置、
//  以及供 DKDoubleTapComment 统一调度的禁用双击点赞与双击快捷菜单。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKMediaResolver.h"
#import "DKMediaSaveTask.h"
#import "DKMediaSelect.h"
#import "DKRuntimeSafe.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface AWEProfileMentionLabel : UILabel
@end

static UIViewController *DKTopPresentedVC(void) {
    UIWindow *win = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) { win = w; break; }
        }
        if (win) break;
    }
    if (!win) win = UIApplication.sharedApplication.windows.firstObject;
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:UITabBarController.class]) {
        vc = ((UITabBarController *)vc).selectedViewController ?: vc;
    }
    if ([vc isKindOfClass:UINavigationController.class]) {
        vc = ((UINavigationController *)vc).topViewController ?: vc;
    }
    return vc;
}

#pragma mark - 供 DKDoubleTapComment 统一调度的双击菜单

BOOL DKHandleDoubleTapMenuIfEnabled(UIViewController *owner, id model, dispatch_block_t origLikeAction) {
    if (DKPrefBool(DKKeyDoubleTapMenuEnabled)) {
        UIViewController *presenter = owner ?: DKTopPresentedVC();
        if (!presenter) return YES;
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"快捷操作" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        if (model) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"无水印保存视频/图片" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
                NSDictionary *dict = DKResolveAweme(model);
                NSArray *items = DKSelectAwemeIsAlbum(dict) ? DKSelectAlbumItems(dict, NO) : (DKSelectAwemeMain(dict) ? @[DKSelectAwemeMain(dict)] : @[]);
                if (items.count) DKMediaSaveRun(items, @"双击菜单", presenter.view.window.windowScene);
            }]];
            [sheet addAction:[UIAlertAction actionWithTitle:@"复制作品文案" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
                @try {
                    NSString *desc = [model valueForKey:@"descriptionString"];
                    if ([desc isKindOfClass:NSString.class] && desc.length) UIPasteboard.generalPasteboard.string = desc;
                } @catch (__unused NSException *e) {}
            }]];
        }
        if (origLikeAction) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"点赞视频" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
                origLikeAction();
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"打开插件设置" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            DKSettingsOpenMain(presenter);
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        UIPopoverPresentationController *pop = sheet.popoverPresentationController;
        if (pop) {
            pop.sourceView = presenter.view;
            pop.sourceRect = CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1);
        }
        [presenter presentViewController:sheet animated:YES completion:nil];
        return YES;
    }
    if (DKPrefBool(DKKeyDisableDoubleTapLike)) {
        return YES; // 吞掉双击点赞
    }
    return NO;
}

#pragma mark - 双指长按呼出设置（挂在通知上，不 Hook UIWindow）

@interface DKTwoFingerSettingsHandler : NSObject <UIGestureRecognizerDelegate>
+ (instancetype)shared;
- (void)attachToWindow:(UIWindow *)window;
- (void)handleLongPress:(UILongPressGestureRecognizer *)ges;
@end

static char kDKTwoFingerGesKey;

@implementation DKTwoFingerSettingsHandler
+ (instancetype)shared {
    static DKTwoFingerSettingsHandler *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [DKTwoFingerSettingsHandler new]; });
    return inst;
}

- (void)attachToWindow:(UIWindow *)window {
    if (!window || window.windowLevel != UIWindowLevelNormal) return;
    if (objc_getAssociatedObject(window, &kDKTwoFingerGesKey)) return;
    UILongPressGestureRecognizer *ges = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    ges.numberOfTouchesRequired = 2;
    ges.minimumPressDuration = 0.5;
    ges.cancelsTouchesInView = NO;
    ges.delegate = self;
    [window addGestureRecognizer:ges];
    objc_setAssociatedObject(window, &kDKTwoFingerGesKey, ges, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)ges {
    if (ges.state != UIGestureRecognizerStateBegan) return;
    if (!DKPrefBool(DKKeyTwoFingerOpenSettings)) return;
    UIViewController *top = DKTopPresentedVC();
    if (top.navigationController) {
        DKSettingsOpenMain(top);
    }
}
@end

#pragma mark - 独立无冲突 Hooks

%hook AWENormalModeTabBarGeneralButton
- (BOOL)enableRefresh {
    if (DKPrefBool(DKKeyDisableHomeRefresh)) return NO;
    return %orig;
}
%end

%hook AWEPlayInteractionUserAvatarFollowController
- (void)onFollowViewClicked:(id)sender {
    if (!DKPrefBool(DKKeyFollowConfirm)) { %orig; return; }
    UIViewController *vc = DKTopPresentedVC();
    if (!vc) { %orig; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"关注确认" message:@"确定要关注该作者吗？" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        %orig;
    }]];
    [vc presentViewController:alert animated:YES completion:nil];
}
%end

%hook AWEFeedVideoButton
- (id)touchUpInsideBlock {
    id origBlock = %orig;
    if (!origBlock || !DKPrefBool(DKKeyCollectConfirm)) return origBlock;
    NSString *acc = [(UIView *)self accessibilityLabel] ?: @"";
    if ([acc rangeOfString:@"收藏"].location == NSNotFound) return origBlock;
    void (^blockCopy)(void) = [origBlock copy];
    return [^{
        UIViewController *vc = DKTopPresentedVC();
        if (!vc) { blockCopy(); return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"收藏确认" message:@"确定要收藏或取消收藏该作品吗？" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            blockCopy();
        }]];
        [vc presentViewController:alert animated:YES completion:nil];
    } copy];
}
%end

%hook AWEProfileMentionLabel
- (void)handleLongPress:(UILongPressGestureRecognizer *)ges {
    if (DKPrefBool(DKKeyLongPressCopyBio) && ges.state == UIGestureRecognizerStateBegan) {
        NSString *txt = [self respondsToSelector:@selector(text)] ? ((UILabel *)self).text : nil;
        if (txt.length) {
            UIPasteboard.generalPasteboard.string = txt;
            UIImpactFeedbackGenerator *fb = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [fb impactOccurred];
            return;
        }
    }
    %orig;
}
%end

%ctor {
    DKHookSafeBoolGetter(NSClassFromString(@"AWEIMPhotoPickerFunctionModel"), "isSelected", ^NSNumber *(__unused id obj) {
        return DKPrefBool(DKKeyAutoOriginalPhoto) ? @YES : nil;
    });
    DKHookSafeNumberGetter(NSClassFromString(@"AWEUserTabListModel"), "profileLandingTab", ^NSNumber *(__unused id obj) {
        return DKPrefBool(DKKeyProfileDefaultWorks) ? @0 : nil;
    });

    [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if ([note.object isKindOfClass:UIWindow.class]) {
            [[DKTwoFingerSettingsHandler shared] attachToWindow:(UIWindow *)note.object];
        }
    }];

    DKSettingsRegister(DKKeyDisableDoubleTapLike, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDisableDoubleTapLike, @"禁用双击视频点赞", @"防止误触双击点赞，不影响「双击打开评论」和「双击快捷菜单」");
    });
    DKSettingsRegister(DKKeyDoubleTapMenuEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDoubleTapMenuEnabled, @"启用双击快捷菜单", @"双击视频弹出快捷菜单（无水印保存/复制文案/点赞/设置）");
    });
    DKSettingsRegister(DKKeyDisableHomeRefresh, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyDisableHomeRefresh, @"禁用点击首页刷新", @"防止误点底栏「首页」导致当前视频流刷新丢失");
    });
    DKSettingsRegister(DKKeyFollowConfirm, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyFollowConfirm, @"关注二次确认", @"点击头像加号关注前弹出二次确认提示");
    });
    DKSettingsRegister(DKKeyCollectConfirm, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyCollectConfirm, @"收藏二次确认", @"点击收藏按钮前弹出二次确认提示");
    });
    DKSettingsRegister(DKKeyAutoOriginalPhoto, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyAutoOriginalPhoto, @"发图自动勾选原图", @"聊天选图发送时默认勾选「原图」");
    });
    DKSettingsRegister(DKKeyProfileDefaultWorks, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyProfileDefaultWorks, @"资料页默认进入作品", @"进入他人主页时默认定位到「作品」分页");
    });
    DKSettingsRegister(DKKeyLongPressCopyBio, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLongPressCopyBio, @"长按复制个人简介", @"在他人或自己主页长按简介即可复制到剪贴板");
    });
    DKSettingsRegister(DKKeyTwoFingerOpenSettings, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyTwoFingerOpenSettings, @"双指长按呼出插件设置", @"在任意带导航栏的页面双指长按 0.5 秒快速打开插件设置");
    });
}
