//
//  DKRuntimeSafe.h
//  统一 ObjC Runtime 返回类型安全 Hook 与属性读取工具，杜绝静态 %hook 类型不匹配导致的 ARC 崩溃。
//

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

NS_ASSUME_NONNULL_BEGIN

/// 类型安全的对象 getter 调用（严格校验返回类型为 '@' 后再 objc_msgSend，不使用 KVC）。
id _Nullable DKSafeObjGetter(id _Nullable obj, const char *selName);

/// 类型安全的字符串属性读取（支持 NSString / NSNumber 转字符串）。
NSString * _Nullable DKSafeStringGetter(id _Nullable obj, const char *selName);

/// 类型安全的布尔属性读取（严格校验返回类型为 B/c）。
BOOL DKSafeBoolGetter(id _Nullable obj, const char *selName, BOOL fallback);

/// 动态替换返回 NSString* 的实例方法（仅当方法存在且返回类型为 '@' 时安装）。
void DKHookSafeStringGetter(Class _Nullable cls, const char *selName, NSString * _Nullable (^provider)(id obj));

/// 动态替换返回数值的实例方法（自动适配 '@' -> NSNumber* 与 q/Q/l/L/i/I/s/S -> long long）。
void DKHookSafeNumberGetter(Class _Nullable cls, const char *selName, NSNumber * _Nullable (^provider)(id obj));

/// 动态替换返回 BOOL 的实例方法（仅当方法存在且返回类型为 B/c 时安装；provider 返回 nil 时走原实现）。
void DKHookSafeBoolGetter(Class _Nullable cls, const char *selName, NSNumber * _Nullable (^provider)(id obj));

NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
