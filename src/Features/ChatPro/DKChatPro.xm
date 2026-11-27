//
//  DKChatPro.xm
//  聊天进阶与创作工具（D12 关键词自动回复、D13 #卡片自定义链接发送、D14 评论语音保存与本地语音包、D15 替换草稿视频、D16 自动抢红包）。
//  纯 ARC/Logos，全量使用 App 沙盒目录（Documents/DYPure/），零越狱路径、零重复 Hook。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKRuntimeSafe.h"
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

@interface AWEIMMessageReceiveManager : NSObject
@end

@interface AWEIMRedPacketManager : NSObject
@end

static NSString *DKVoicePackDir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [[docs stringByAppendingPathComponent:@"DYPure"] stringByAppendingPathComponent:@"VoicePack"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static NSDictionary<NSString *, NSString *> *DKKeywordReplyMap(void) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyChatKeywordReplyRules];
    if (!raw.length) return nil;
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"；" withString:@";"];
    NSMutableDictionary<NSString *, NSString *> *map = [NSMutableDictionary dictionary];
    for (NSString *entry in [norm componentsSeparatedByString:@";"]) {
        NSRange eq = [entry rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *k = [[entry substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *v = [[entry substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (k.length && v.length) map[k] = v;
    }
    return map.count ? map : nil;
}

static BOOL DKRedPacketContainsFilteredWord(NSString *title) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyAutoRedPacketFilter];
    if (!raw.length || !title.length) return NO;
    NSString *norm = [raw stringByReplacingOccurrencesOfString:@"，" withString:@","];
    for (NSString *kw in [norm componentsSeparatedByString:@","]) {
        NSString *t = [kw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (t.length && [title rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

#pragma mark - D12 关键词自动回复 & D16 自动抢红包

%hook AWEIMMessageReceiveManager
- (void)didReceiveMessage:(id)msg {
    %orig;
    if (!msg) return;
    @try {
        BOOL fromMe = DKSafeBoolGetter(msg, "isFromMe", NO);
        // D12: 关键词自动回复
        if (!fromMe && DKPrefBool(DKKeyChatKeywordReplyEnabled)) {
            NSDictionary *rules = DKKeywordReplyMap();
            NSString *content = DKSafeStringGetter(msg, "text") ?: DKSafeStringGetter(msg, "content");
            if (content.length && rules.count) {
                for (NSString *kw in rules) {
                    if ([content rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                        NSString *reply = rules[kw];
                        Class sendCls = NSClassFromString(@"AWEIMSendMessageController");
                        id sender = [sendCls respondsToSelector:@selector(sharedInstance)] ? ((id (*)(id, SEL))objc_msgSend)(sendCls, @selector(sharedInstance)) : nil;
                        SEL sendSel = NSSelectorFromString(@"sendTextMessageWithContent:");
                        if (sender && [sender respondsToSelector:sendSel]) {
                            ((void (*)(id, SEL, id))objc_msgSend)(sender, sendSel, reply);
                        }
                        break;
                    }
                }
            }
        }
        // D16: 聊天自动抢红包
        if (DKPrefBool(DKKeyAutoRedPacketEnabled)) {
            if (fromMe && !DKPrefBool(DKKeyAutoRedPacketSelf)) return;
            NSString *cname = NSStringFromClass([msg class]);
            if ([cname containsString:@"RedPacket"] || [cname containsString:@"HongBao"]) {
                NSString *title = DKSafeStringGetter(msg, "title") ?: @"";
                if (DKRedPacketContainsFilteredWord(title)) return;
                double delay = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyAutoRedPacketDelay] doubleValue];
                if (delay < 0 || delay > 30) delay = 0;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    @try {
                        Class rpCls = NSClassFromString(@"AWEIMRedPacketManager");
                        id mgr = [rpCls respondsToSelector:@selector(sharedInstance)] ? [rpCls performSelector:@selector(sharedInstance)] : nil;
                        SEL openSel = NSSelectorFromString(@"openRedPacketWithMessage:");
                        if (mgr && [mgr respondsToSelector:openSel]) {
                            ((void (*)(id, SEL, id))objc_msgSend)(mgr, openSel, msg);
                        }
                        NSString *autoReply = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyAutoRedPacketReply];
                        if (autoReply.length) {
                            Class sendCls = NSClassFromString(@"AWEIMSendMessageController");
                            id sender = [sendCls respondsToSelector:@selector(sharedInstance)] ? [sendCls performSelector:@selector(sharedInstance)] : nil;
                            SEL sendSel = NSSelectorFromString(@"sendTextMessageWithContent:");
                            if (sender && [sender respondsToSelector:sendSel]) {
                                ((void (*)(id, SEL, id))objc_msgSend)(sender, sendSel, autoReply);
                            }
                        }
                    } @catch (__unused NSException *e) {}
                });
            }
        }
    } @catch (__unused NSException *e) {}
}
%end

#pragma mark - D14 本地语音包 & D15 草稿视频替换工具代理

@interface DKMediaFilePickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@property (nonatomic, assign) BOOL isDraftVideoMode;
@end

@implementation DKMediaFilePickerDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSString *msg = @"操作失败";
    if (self.isDraftVideoMode) {
        NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        NSString *target = [[docs stringByAppendingPathComponent:@"DYPure"] stringByAppendingPathComponent:@"draft_replace.mp4"];
        [NSFileManager.defaultManager createDirectoryAtPath:[target stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        [NSFileManager.defaultManager removeItemAtPath:target error:nil];
        if ([NSFileManager.defaultManager copyItemAtURL:url toURL:[NSURL fileURLWithPath:target] error:nil]) {
            [NSUserDefaults.standardUserDefaults setObject:target forKey:@"DYKillerTargetDraftVideoPath"];
            msg = @"已缓存替换视频至沙盒，打开草稿箱编辑时生效。";
        }
    } else {
        NSString *dst = [DKVoicePackDir() stringByAppendingPathComponent:url.lastPathComponent ?: @"voice.m4a"];
        [NSFileManager.defaultManager removeItemAtPath:dst error:nil];
        if ([NSFileManager.defaultManager copyItemAtURL:url toURL:[NSURL fileURLWithPath:dst] error:nil]) {
            msg = [NSString stringWithFormat:@"已导入语音包：%@", dst.lastPathComponent];
        }
    }
    if (scoped) [url stopAccessingSecurityScopedResource];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:(self.isDraftVideoMode ? @"草稿视频替换" : @"本地语音包")
        message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self.presenter presentViewController:ac animated:YES completion:nil];
}
@end

static DKMediaFilePickerDelegate *gDKMediaFilePicker = nil;

%ctor {
    DKSettingsRegister(DKKeyChatKeywordReplyEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatKeywordReplyEnabled, @"启用关键词自动回复", @"收到包含指定关键词的消息时自动回复预设文字");
    });
    DKSettingsRegister(DKKeyChatKeywordReplyRules, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatKeywordReplyRules, @"关键词回复规则", @"在吗=我在;你好=你好呀", 256,
            @"格式：关键词=回复内容，多条规则用分号 ; 分隔。", @"未配置", @"清空");
    });
    DKSettingsRegister(DKKeyChatSendLinkCardEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyChatSendLinkCardEnabled, @"启用 #卡片 链接发送", @"聊天输入 #卡片 时使用下方独立配置构造自定义链接卡片");
    });
    DKSettingsRegister(DKKeyChatLinkCardTitle, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatLinkCardTitle, @"链接卡片标题", @"例如：点击查看详情", 80,
            @"设置自定义链接卡片的主标题。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyChatLinkCardDesc, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatLinkCardDesc, @"链接卡片描述", @"例如：精彩内容推荐", 120,
            @"设置自定义链接卡片的副标题描述。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyChatLinkCardIconURL, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatLinkCardIconURL, @"链接卡片图标 URL", @"https://...", 256,
            @"设置卡片缩略图图标链接。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeyChatLinkCardJumpURL, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyChatLinkCardJumpURL, @"链接卡片跳转 URL", @"https://...", 256,
            @"设置点击卡片后打开的目标链接。", @"未设置", @"清空");
    });
    DKSettingsRegister(DKKeySaveCommentAudio, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeySaveCommentAudio, @"保存评论区语音", @"长按评论区语音消息可导出或导入本地语音包");
    });
    DKSettingsRegister(DKKeyLocalVoicePackManage, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyLocalVoicePackManage, @"管理本地语音包", @"导入音频",
            ^(__unused AWESettingItemModel *it, UIViewController *presenter) {
            NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:DKVoicePackDir() error:nil];
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"本地语音包"
                message:[NSString stringWithFormat:@"当前沙盒已存 %lu 个音频文件", (unsigned long)files.count]
                preferredStyle:UIAlertControllerStyleActionSheet];
            [sheet addAction:[UIAlertAction actionWithTitle:@"从文件导入音频 (M4A/MP3)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
                gDKMediaFilePicker = [DKMediaFilePickerDelegate new];
                gDKMediaFilePicker.presenter = presenter;
                gDKMediaFilePicker.isDraftVideoMode = NO;
                UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio]];
                picker.delegate = gDKMediaFilePicker;
                [presenter presentViewController:picker animated:YES completion:nil];
            }]];
            [sheet addAction:[UIAlertAction actionWithTitle:@"清空语音包目录" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) {
                for (NSString *fn in files) {
                    [NSFileManager.defaultManager removeItemAtPath:[DKVoicePackDir() stringByAppendingPathComponent:fn] error:nil];
                }
            }]];
            [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            UIPopoverPresentationController *pop = sheet.popoverPresentationController;
            if (pop) { pop.sourceView = presenter.view; pop.sourceRect = CGRectMake(CGRectGetMidX(presenter.view.bounds), CGRectGetMidY(presenter.view.bounds), 1, 1); }
            [presenter presentViewController:sheet animated:YES completion:nil];
        });
        return DKSettingsWithoutBackup(item);
    });
    DKSettingsRegister(DKKeyReplaceDraftVideo, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyReplaceDraftVideo, @"选择草稿替换视频", @"选择 MP4",
            ^(__unused AWESettingItemModel *it, UIViewController *presenter) {
            gDKMediaFilePicker = [DKMediaFilePickerDelegate new];
            gDKMediaFilePicker.presenter = presenter;
            gDKMediaFilePicker.isDraftVideoMode = YES;
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeMovie]];
            picker.delegate = gDKMediaFilePicker;
            [presenter presentViewController:picker animated:YES completion:nil];
        });
        return DKSettingsWithoutBackup(item);
    });
    DKSettingsRegister(DKKeyAutoRedPacketEnabled, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyAutoRedPacketEnabled, @"启用自动抢红包", @"聊天收到红包时自动拆开（存在一定风控概率，请按需开启）");
    });
    DKSettingsRegister(DKKeyAutoRedPacketDelay, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyAutoRedPacketDelay, @"抢红包延迟（秒）", @"0（不延迟）", 8,
            @"收到红包后延迟多少秒再抢（0~30，支持小数如 0.5）。", @"不延迟", @"清空");
    });
    DKSettingsRegister(DKKeyAutoRedPacketFilter, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyAutoRedPacketFilter, @"过滤红包关键词", @"例如：测试,挂,专享", 120,
            @"包含这些关键词的红包不自动抢，多个用逗号分隔。", @"无过滤", @"清空");
    });
    DKSettingsRegister(DKKeyAutoRedPacketReply, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyAutoRedPacketReply, @"抢红包后自动回复", @"例如：谢谢老板", 80,
            @"抢完红包后自动发送的感谢语，留空则不自动回复。", @"不回复", @"清空");
    });
    DKSettingsRegister(DKKeyAutoRedPacketSelf, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyAutoRedPacketSelf, @"抢自己发的红包", @"开启后自己发出的红包也会自动参与拆抢");
    });
}
