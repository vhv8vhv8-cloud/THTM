TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = THTMTranslate

THTMTranslate_FILES = Tweak.x
THTMTranslate_FRAMEWORKS = UIKit Foundation
THTMTranslate_CFLAGS = -fobjc-arc
THTMTranslate_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
