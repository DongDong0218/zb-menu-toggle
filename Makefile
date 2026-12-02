ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:14.0

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = zbmenu
zbmenu_FILES = Tweak.xm
zbmenu_FRAMEWORKS = UIKit Foundation
zbmenu_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
# 允许动态查找，避免强制链接 substrate
zbmenu_LDFLAGS = -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/library.mk
