//
//  DKRuntimeSafe.m
//  统一 ObjC Runtime 返回类型安全 Hook 与属性读取工具。
//

#import "DKRuntimeSafe.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <stdlib.h>

id DKSafeObjGetter(id obj, const char *selName) {
    if (!obj || !selName) return nil;
    SEL sel = sel_registerName(selName);
    Class cls = object_getClass(obj);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return nil;
    char *retType = method_copyReturnType(m);
    BOOL isObj = (retType && retType[0] == '@');
    if (retType) free(retType);
    if (!isObj) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
    } @catch (__unused NSException *e) {
        return nil;
    }
}

NSString *DKSafeStringGetter(id obj, const char *selName) {
    id v = DKSafeObjGetter(obj, selName);
    if ([v isKindOfClass:NSString.class] && [(NSString *)v length]) return (NSString *)v;
    if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
    return nil;
}

BOOL DKSafeBoolGetter(id obj, const char *selName, BOOL fallback) {
    if (!obj || !selName) return fallback;
    SEL sel = sel_registerName(selName);
    Class cls = object_getClass(obj);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m) return fallback;
    char *retType = method_copyReturnType(m);
    BOOL isBool = (retType && (retType[0] == 'B' || retType[0] == 'c'));
    if (retType) free(retType);
    if (!isBool) return fallback;
    @try {
        return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
    } @catch (__unused NSException *e) {
        return fallback;
    }
}

void DKHookSafeStringGetter(Class cls, const char *selName, NSString *(^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    BOOL isObj = (retType && retType[0] == '@');
    if (retType) free(retType);
    if (!isObj) return;

    NSString *(^copiedProvider)(id) = [provider copy];
    __block IMP origIMP = NULL;
    IMP newIMP = imp_implementationWithBlock(^id(id selfObj) {
        NSString *overrideVal = copiedProvider(selfObj);
        if (overrideVal.length) return overrideVal;
        return origIMP ? ((id (*)(id, SEL))origIMP)(selfObj, sel) : nil;
    });
    origIMP = method_setImplementation(m, newIMP);
}

void DKHookSafeNumberGetter(Class cls, const char *selName, NSNumber *(^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    char t = retType ? retType[0] : '\0';
    if (retType) free(retType);

    NSNumber *(^copiedProvider)(id) = [provider copy];
    if (t == '@') {
        __block IMP origIMP = NULL;
        IMP newIMP = imp_implementationWithBlock(^id(id selfObj) {
            NSNumber *overrideVal = copiedProvider(selfObj);
            if (overrideVal) return overrideVal;
            return origIMP ? ((id (*)(id, SEL))origIMP)(selfObj, sel) : nil;
        });
        origIMP = method_setImplementation(m, newIMP);
    } else if (t == 'q' || t == 'Q' || t == 'l' || t == 'L' || t == 'i' || t == 'I' || t == 's' || t == 'S') {
        __block IMP origIMP = NULL;
        IMP newIMP = imp_implementationWithBlock(^long long(id selfObj) {
            NSNumber *overrideVal = copiedProvider(selfObj);
            if (overrideVal) return [overrideVal longLongValue];
            return origIMP ? ((long long (*)(id, SEL))origIMP)(selfObj, sel) : 0;
        });
        origIMP = method_setImplementation(m, newIMP);
    }
}

void DKHookSafeBoolGetter(Class cls, const char *selName, NSNumber *(^provider)(id obj)) {
    if (!cls || !selName || !provider) return;
    SEL sel = sel_registerName(selName);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    char *retType = method_copyReturnType(m);
    BOOL isBool = (retType && (retType[0] == 'B' || retType[0] == 'c'));
    if (retType) free(retType);
    if (!isBool) return;

    NSNumber *(^copiedProvider)(id) = [provider copy];
    __block IMP origIMP = NULL;
    IMP newIMP = imp_implementationWithBlock(^BOOL(id selfObj) {
        NSNumber *overrideVal = copiedProvider(selfObj);
        if (overrideVal) return [overrideVal boolValue];
        return origIMP ? ((BOOL (*)(id, SEL))origIMP)(selfObj, sel) : NO;
    });
    origIMP = method_setImplementation(m, newIMP);
}
