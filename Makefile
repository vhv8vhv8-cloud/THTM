TARGET := iphone:clang:latest:14.0

ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = THTM

THTM_FILES = Tweak.xm

THTM_CFLAGS = -fobjc-arc

THTM_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk