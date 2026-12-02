// Tweak.xm 鈥斺€?zbmenu
// 鐩爣锛氭帴绠?zb-live 鐨?VCamMenuController锛屽疄鐜扮湡姝ｇ殑鈥滈潰鏉挎樉绀?闅愯棌鈥濆垏鎹€?//
// 璁捐瑕佺偣锛?//  1) 涓嶇敤 Logos / 涓嶉摼鎺?CydiaSubstrate 鈥斺€?绾?Objective-C runtime锛坢ethod_setImplementation锛夛紝
//     杩欐牱鍦ㄥ法榄旓紙TrollFools 娉ㄥ叆銆侀潪瓒婄嫳锛夌幆澧冮噷涔熻兘璺戯紝鍙緷璧?UIKit/Foundation銆?//  2) 鎸?-_onHardwareVolumeChanged:锛堟彃浠惰嚜宸辨敞鍐屼簡绯荤粺闊抽噺閫氱煡锛岃繖涓洖璋冧竴瀹氫細琚皟鐢級锛?//     鐩存帴璇?panelWindow.hidden 鍙栧弽 鈥斺€?缁曡繃鍘熺増鎵€鏈?force-hidden 閫昏緫銆?//  3) _isMenuForceHidden 鎭?NO锛屼繚璇佹病鏈変换浣曚唬鐮佽兘鎶婇潰鏉垮己鍒惰棌鎺夈€?//  4) 鎻掍欢 dylib 涓庢垜浠殑鍔犺浇椤哄簭涓嶇‘瀹?=> 鐢ㄩ噸璇曞畨瑁咃紙鏈€楂?10 绉掞級銆?
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <Foundation/Foundation.h>
#include <unistd.h>

static void (*g_origVolume)(id, SEL, id) = NULL;
static BOOL (*g_origForceHidden)(id, SEL) = NULL;
static NSTimeInterval g_lastToggle = 0;

static UIWindow *ZBWindow(id self) {
    SEL s = sel_registerName("panelWindow");
    if (![self respondsToSelector:s]) return nil;
    return ((UIWindow *(*)(id, SEL))objc_msgSend)(self, s);
}

static void ZBShowPanel(id self) {
    SEL s = sel_registerName("show");
    if ([self respondsToSelector:s]) {
        ((void (*)(id, SEL))objc_msgSend)(self, s);
    }
}

// 鎴戜滑鐨勯煶閲忓洖璋冿細璇诲綋鍓?hidden 鍙栧弽
static void ZBVolume(id self, SEL _cmd, id note) {
    @autoreleasepool {
        NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
        if (now - g_lastToggle < 0.25) return;   // 闃叉姈锛氳繛鎸夎涓轰竴娆?        g_lastToggle = now;

        UIWindow *w = ZBWindow(self);
        if (!w) {
            ZBShowPanel(self);                   // 杩樻病寤虹獥鍙?-> 鍏堝缓
            w = ZBWindow(self);
        }
        if (!w) {
            NSLog(@"[zbmenu] no panelWindow, give up");
            return;
        }
        BOOL wasHidden = w.isHidden;
        w.hidden = !wasHidden;
        NSLog(@"[zbmenu] toggle: hidden %d -> %d", (int)wasHidden, (int)(!wasHidden));
    }
}

static BOOL ZBForceHidden(id self, SEL _cmd) {
    return NO;   // 姘歌繙鈥滄病鏈夎寮哄埗闅愯棌鈥?}

static BOOL ZBInstall(void) {
    Class cls = objc_getClass("VCamMenuController");
    if (!cls) return NO;

    BOOL did = NO;

    Method m = class_getInstanceMethod(cls, sel_registerName("_onHardwareVolumeChanged:"));
    if (m) {
        g_origVolume = (void *)method_getImplementation(m);
        method_setImplementation(m, (IMP)ZBVolume);
        NSLog(@"[zbmenu] hooked -_onHardwareVolumeChanged:");
        did = YES;
    }

    Method f = class_getInstanceMethod(cls, sel_registerName("_isMenuForceHidden"));
    if (f) {
        g_origForceHidden = (BOOL (*)(id, SEL))method_getImplementation(f);
        method_setImplementation(f, (IMP)ZBForceHidden);
        NSLog(@"[zbmenu] hooked -_isMenuForceHidden -> NO");
        did = YES;
    }

    return did;
}

static void ZBRetry(int attempt) {
    if (ZBInstall()) return;
    if (attempt >= 20) {
        NSLog(@"[zbmenu] VCamMenuController not found after retries (yimi plugin loaded?)");
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ZBRetry(attempt + 1);
    });
}

__attribute__((constructor))
static void zbmenu_init(void) {
    NSLog(@"[zbmenu] loaded pid=%d", getpid());
    // 绛?App 璧锋潵銆佺瓑 yimi 鎻掍欢鎶婅嚜宸辩殑绫绘敞鍐岃繘鏉?    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        ZBRetry(0);
    });
}
