//
//  DKPrivacyLock.h
//  隐私锁（自动检测设备 Face ID / Touch ID / 系统锁屏密码 / 备用自定义密码）。
//

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

NS_ASSUME_NONNULL_BEGIN

/// 返回当前机型支持的验证方式文案（如「Face ID」「Touch ID」「系统锁屏密码」「自定义密码」）。
NSString *DKPrivacyLockCapabilityLabel(void);

/// 若已开启设置页隐私锁，先执行生物识别/密码验证，验证通过后在主线程回调 onSuccess。
void DKPrivacyLockVerifyForSettings(UIViewController * _Nullable presenter, dispatch_block_t onSuccess);

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
