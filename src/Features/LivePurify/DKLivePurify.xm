//
//  DKLivePurify.xm
//  直播间深度净化与画质控制（合并自 DYYY 3.0.2，纯 IESLive/HTSLive 独立类，零冲突）。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>

static void DKHideLiveView(id view) {
    if (![view isKindOfClass:UIView.class]) return;
    ((UIView *)view).hidden = YES;
    ((UIView *)view).alpha = 0.0;
}

#pragma mark - 画质 / PCDN / 真实人数

%hook HTSLiveStreamQualityFragment
- (void)setupStreamQuality:(id)quality {
    NSInteger mode = DKPrefInteger(DKKeyLiveDefaultQuality);
    if (mode > 0) {
        NSArray<NSString *> *keys = @[@"", @"origin", @"uhd", @"hd", @"sd"];
        if (mode < (NSInteger)keys.count) {
            %orig(keys[mode]);
            return;
        }
    }
    %orig;
}
%end

%hook HTSLiveStreamPcdnManager
+ (void)configAndStartLiveIO {
    if (DKPrefBool(DKKeyLiveDisablePCDN)) return;
    %orig;
}
+ (void)start {
    if (DKPrefBool(DKKeyLiveDisablePCDN)) return;
    %orig;
}
%end

%hook IESLiveLaunchTaskPcdn
- (void)excute {
    if (DKPrefBool(DKKeyLiveDisablePCDN)) return;
    %orig;
}
%end

%hook IESLiveUserSeqlistFragment
- (void)refreshVerticalUserCount:(long long)v horizontalUserCount:(long long)h trueValue:(BOOL)trueVal {
    if (DKPrefBool(DKKeyLiveRealUserCount)) {
        %orig(v, h, YES);
        return;
    }
    %orig;
}
%end

#pragma mark - 直播间界面元素净化

%hook IESLiveDynamicUserEnterView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideEnterEffect)) DKHideLiveView(self); }
%end

%hook _TtC18IESLiveRevenueImpl32IESLiveSwiftDynamicUserEnterView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideEnterEffect)) DKHideLiveView(self); }
%end

%hook _TtC18IESLiveRevenueImpl35IESLiveSwiftVideoLayerUserEnterView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideEnterEffect)) DKHideLiveView(self); }
%end

%hook IESLiveActivityBannnerView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGiftAndBanner)) DKHideLiveView(self); }
%end

%hook IESLiveRedEnvelopeAniLynxView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGiftAndBanner)) DKHideLiveView(self); }
%end

%hook IESLiveLotteryAnimationViewNew
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGiftAndBanner)) DKHideLiveView(self); }
%end

%hook IESLiveDanmakuSupremeView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideDanmaku)) DKHideLiveView(self); }
%end

%hook IESLiveDanmakuVariousView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideDanmaku)) DKHideLiveView(self); }
%end

%hook IESECLiveGoodsCardView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGoodsCard)) DKHideLiveView(self); }
%end

%hook IESECLiveCardSizeComponent
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGoodsCard)) DKHideLiveView(self); }
%end

%hook AWEPOILivePurchaseAtmosphereView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideGoodsCard)) DKHideLiveView(self); }
%end

%hook HTSLiveDiggView
- (void)setIconImageView:(id)iv {
    if (DKPrefBool(DKKeyLiveHideLikeAnimation)) return;
    %orig;
}
%end

%hook IESLiveFeedDrawerEntranceView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideDiscovery)) DKHideLiveView(self); }
%end

%hook IESLiveDynamicRankListEntranceView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideDiscovery)) DKHideLiveView(self); }
%end

%hook _TtC18IESLiveRevenueImpl34IESLiveDynamicRankListEntranceView
- (void)layoutSubviews { %orig; if (DKPrefBool(DKKeyLiveHideDiscovery)) DKHideLiveView(self); }
%end

%ctor {
    DKSettingsRegister(DKKeyLiveDefaultQuality, ^AWESettingItemModel *{
        return DKMakeChoice(DKKeyLiveDefaultQuality, @"默认直播画质", @[@"默认", @"原画", @"蓝光", @"超清", @"高清"]);
    });
    DKSettingsRegister(DKKeyLiveDisablePCDN, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveDisablePCDN, @"禁用直播 PCDN", @"禁止直播间后台 PCDN 节点上传，降低发热与流量消耗");
    });
    DKSettingsRegister(DKKeyLiveRealUserCount, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveRealUserCount, @"显示直播间真实人数", @"强制展示直播间真实在线人数");
    });
    DKSettingsRegister(DKKeyLiveHideEnterEffect, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideEnterEffect, @"隐藏直播进场特效", @"隐藏直播间观众进场横幅与动态飘屏");
    });
    DKSettingsRegister(DKKeyLiveHideGiftAndBanner, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideGiftAndBanner, @"隐藏直播活动与红包", @"隐藏直播间活动横幅、福袋抽奖与红包挂件");
    });
    DKSettingsRegister(DKKeyLiveHideDanmaku, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideDanmaku, @"隐藏直播间弹幕", @"屏蔽直播间滚动弹幕视图");
    });
    DKSettingsRegister(DKKeyLiveHideGoodsCard, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideGoodsCard, @"隐藏直播商品讲解卡", @"隐藏直播间小黄车商品弹窗与团购氛围条");
    });
    DKSettingsRegister(DKKeyLiveHideLikeAnimation, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideLikeAnimation, @"隐藏直播点赞动画", @"屏蔽直播间右下角连续飘心动画");
    });
    DKSettingsRegister(DKKeyLiveHideDiscovery, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyLiveHideDiscovery, @"隐藏直播榜单与发现入口", @"隐藏直播间右上角榜单、更多直播发现抽屉入口");
    });
}
