//
//  DKPrivacyLock.xm
//  隐私锁（使用原生 LocalAuthentication，自动识别机型是否具备 Face ID / Touch ID，
//  无生物识别自动降级为系统锁屏密码，未设锁屏密码时降级为自定义数字密码，永不锁死）。
//

#import "DKPrivacyLock.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <LocalAuthentication/LocalAuthentication.h>

static NSTimeInterval gDKPrivacyLastAuthTS = 0.0;
static BOOL gDKPrivacyAuthenticating = NO;
static const NSTimeInterval kDKPrivacyGraceSeconds = 15.0;

NSString *DKPrivacyLockCapabilityLabel(void) {
    LAContext *ctx = [[LAContext alloc] init];
    NSError *bioErr = nil;
    if ([ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&bioErr]) {
        if (ctx.biometryType == LABiometryTypeFaceID) return @"Face ID";
        if (ctx.biometryType == LABiometryTypeTouchID) return @"Touch ID";
    }
    NSError *passErr = nil;
    if ([ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&passErr]) {
        return @"系统锁屏密码";
    }
    return @"自定义备用密码";
}

static void DKPresentCustomPasscodeAlert(UIViewController *presenter, NSString *expectedCode, dispatch_block_t onSuccess) {
    if (!presenter || !expectedCode.length) {
        gDKPrivacyLastAuthTS = NSDate.date.timeIntervalSince1970;
        if (onSuccess) onSuccess();
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"DYPure 隐私锁"
                                                                message:@"请输入备用密码以进入设置"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.secureTextEntry = YES;
        tf.placeholder = @"输入密码";
        tf.keyboardType = UIKeyboardTypeDefault;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAC = ac;
    __weak UIViewController *weakPresenter = presenter;
    [ac addAction:[UIAlertAction actionWithTitle:@"解锁" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        NSString *input = weakAC.textFields.firstObject.text ?: @"";
        if ([input isEqualToString:expectedCode]) {
            gDKPrivacyLastAuthTS = NSDate.date.timeIntervalSince1970;
            if (onSuccess) onSuccess();
        } else {
            UIViewController *p = weakPresenter;
            if (!p) return;
            UIAlertController *err = [UIAlertController alertControllerWithTitle:@"密码错误"
                                                                         message:@"请输入正确的备用密码。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
            [err addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
            [p presentViewController:err animated:YES completion:nil];
        }
    }]];
    [presenter presentViewController:ac animated:YES completion:nil];
}

void DKPrivacyLockVerifyForSettings(UIViewController *presenter, dispatch_block_t onSuccess) {
    if (!onSuccess) return;
    if (!DKPrefBool(DKKeyPrivacyLockSettings)) {
        onSuccess();
        return;
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (now - gDKPrivacyLastAuthTS < kDKPrivacyGraceSeconds) {
        onSuccess();
        return;
    }
    if (gDKPrivacyAuthenticating) return;

    LAContext *ctx = [[LAContext alloc] init];
    ctx.localizedFallbackTitle = @"使用密码";
    NSError *evalErr = nil;
    // LAPolicyDeviceOwnerAuthentication：有 Face ID/Touch ID 优先面容/指纹，无则自动降级系统锁屏密码
    if ([ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:&evalErr]) {
        gDKPrivacyAuthenticating = YES;
        NSString *reason = [NSString stringWithFormat:@"验证 %@ 以打开 DYPure 设置", DKPrivacyLockCapabilityLabel()];
        [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthentication
            localizedReason:reason
                      reply:^(BOOL success, __unused NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                gDKPrivacyAuthenticating = NO;
                if (success) {
                    gDKPrivacyLastAuthTS = NSDate.date.timeIntervalSince1970;
                    onSuccess();
                }
            });
        }];
        return;
    }

    // 设备既无生物识别也未设置锁屏密码：降级为备用自定义密码（若未设置备用密码则直接放行，绝不锁死）
    NSString *customCode = [[NSUserDefaults.standardUserDefaults stringForKey:DKKeyPrivacyLockPasscode]
                            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    DKPresentCustomPasscodeAlert(presenter, customCode, onSuccess);
}

%ctor {
    DKSettingsRegister(DKKeyPrivacyLockSettings, ^AWESettingItemModel *{
        NSString *cap = DKPrivacyLockCapabilityLabel();
        NSString *desc = [NSString stringWithFormat:@"打开 DYPure 设置页前需通过身份验证（当前设备支持：%@）", cap];
        return DKMakeSwitch(DKKeyPrivacyLockSettings, @"设置页隐私锁", desc);
    });
    DKSettingsRegister(DKKeyPrivacyLockPasscode, ^AWESettingItemModel *{
        return DKMakeTextInputWithPrompt(DKKeyPrivacyLockPasscode, @"隐私锁备用密码", @"未设锁屏密码时生效", 16,
            @"当前机型支持 Face ID / Touch ID 或锁屏密码时优先使用系统验证；仅在设备未设锁屏密码时启用此备用密码。", @"未设置", @"清空");
    });
}
