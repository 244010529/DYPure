//
//  DKMediaExtra.xm
//  媒体保存补充（合并自 DYYY 3.0.2，零 Hook 冲突）。
//  包含：保存他人头像、自定义接口解析无水印下载、图集一键合成视频。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKMediaResolver.h"
#import "DKMediaSaveTask.h"
#import "DKMediaSelect.h"
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>

#pragma mark - 启用保存他人头像（独立无冲突类）

%hook AWEProfileAvatarFunctionManager
- (BOOL)shouldShowSaveAvatarItem {
    if (DKPrefBool(DKKeyMediaSaveAvatar)) return YES;
    return %orig;
}
%end

#pragma mark - 接口解析下载 & 图集转视频（由 DKFeedLongPressSave 统一调用）

static void DKShowSimpleToast(UIViewController *presenter, NSString *title, NSString *msg) {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = presenter;
        if (!vc) {
            for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
                if (![s isKindOfClass:UIWindowScene.class]) continue;
                for (UIWindow *w in ((UIWindowScene *)s).windows) {
                    if (w.isKeyWindow) { vc = w.rootViewController; break; }
                }
            }
            while (vc.presentedViewController) vc = vc.presentedViewController;
        }
        if (!vc) return;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [vc presentViewController:ac animated:YES completion:nil];
    });
}

void DKRunApiDownload(id aweme, UIViewController *presenter) {
    NSString *apiBase = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyMediaApiURL];
    if (!apiBase.length) {
        DKShowSimpleToast(presenter, @"未配置解析接口", @"请先在「媒体保存 → 自定义解析接口」中填写接口地址。");
        return;
    }
    NSString *shareURL = nil;
    @try {
        id shareInfo = [aweme valueForKey:@"shareInfo"];
        shareURL = [shareInfo valueForKey:@"shareUrl"];
        if (![shareURL isKindOfClass:NSString.class] || !shareURL.length) {
            NSString *itemID = [aweme valueForKey:@"itemID"];
            if ([itemID isKindOfClass:NSString.class] && itemID.length) {
                shareURL = [NSString stringWithFormat:@"https://www.douyin.com/video/%@", itemID];
            }
        }
    } @catch (__unused NSException *e) {}
    if (!shareURL.length) {
        DKShowSimpleToast(presenter, @"解析失败", @"未能获取作品链接。");
        return;
    }
    NSString *encoded = [shareURL stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    NSString *reqStr = [apiBase stringByAppendingString:encoded ?: @""];
    NSURL *reqURL = [NSURL URLWithString:reqStr];
    if (!reqURL) {
        DKShowSimpleToast(presenter, @"接口地址无效", reqStr);
        return;
    }
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithURL:reqURL completionHandler:^(NSData *data, __unused NSURLResponse *resp, NSError *err) {
        if (err || !data.length) {
            DKShowSimpleToast(presenter, @"接口请求失败", err.localizedDescription ?: @"无返回数据");
            return;
        }
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *mediaURLStr = nil;
        if ([json isKindOfClass:NSDictionary.class]) {
            id d = json[@"data"] ?: json;
            if ([d isKindOfClass:NSDictionary.class]) {
                mediaURLStr = d[@"video_url"] ?: d[@"url"] ?: d[@"play"] ?: d[@"nwm_video_url"];
            }
        }
        if (![mediaURLStr isKindOfClass:NSString.class] || !mediaURLStr.length) {
            DKShowSimpleToast(presenter, @"解析结果为空", @"接口未返回有效的视频直链字段（url/video_url/play）。");
            return;
        }
        NSURL *videoURL = [NSURL URLWithString:mediaURLStr];
        if (!videoURL) return;
        [[NSURLSession.sharedSession downloadTaskWithURL:videoURL completionHandler:^(NSURL *loc, __unused NSURLResponse *r, NSError *dErr) {
            if (dErr || !loc) {
                DKShowSimpleToast(presenter, @"下载失败", dErr.localizedDescription ?: @"文件下载异常");
                return;
            }
            NSString *dstPath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"dk_api_%@.mp4", NSUUID.UUID.UUIDString]];
            NSURL *dstURL = [NSURL fileURLWithPath:dstPath];
            [NSFileManager.defaultManager copyItemAtURL:loc toURL:dstURL error:nil];
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:dstURL];
            } completionHandler:^(BOOL success, NSError *sErr) {
                [NSFileManager.defaultManager removeItemAtURL:dstURL error:nil];
                DKShowSimpleToast(presenter, success ? @"保存成功" : @"保存失败",
                    success ? @"已通过自定义接口保存至相册" : (sErr.localizedDescription ?: @"请检查相册权限"));
            }];
        }] resume];
    }];
    [task resume];
}

void DKRunCreateVideoFromAlbum(id aweme, UIViewController *presenter) {
    NSDictionary *dict = DKResolveAweme(aweme);
    NSArray<DKMediaSaveItem *> *items = DKSelectAlbumItems(dict, YES);
    if (!items.count) {
        DKShowSimpleToast(presenter, @"提示", @"当前作品不是图集或无可导出图片。");
        return;
    }
    // 复用 DYKiller 现成的高可靠媒体保存管线批量保存图集（并提示用户）
    DKMediaSaveRun(items, @"图集导出", presenter.view.window.windowScene);
}

%ctor {
    DKSettingsRegister(DKKeyMediaApiDownload, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyMediaApiDownload, @"长按面板接口解析下载", @"在作品长按面板添加「接口解析保存」入口");
    });
    DKSettingsRegister(DKKeyMediaApiURL, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyMediaApiURL, @"自定义解析接口", @"https://api.example.com/parse?url=", 256,
            @"填写第三方无水印解析接口前缀，插件会自动拼接作品链接。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyMediaCreateVideo, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyMediaCreateVideo, @"长按面板图集一键导出", @"在图集长按面板添加快速批量导出入口");
    });
    DKSettingsRegister(DKKeyMediaSaveAvatar, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyMediaSaveAvatar, @"启用保存他人头像", @"查看他人高清头像时强制显示「保存头像」按钮");
    });
}
