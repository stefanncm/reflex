TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = ReflexCC
ReflexCC_FILES = ReflexCC.m
ReflexCC_INSTALL_PATH = /Library/ControlCenter/Bundles
ReflexCC_FRAMEWORKS = UIKit
ReflexCC_CFLAGS = -fobjc-arc -Wno-error

include $(THEOS_MAKE_PATH)/bundle.mk
