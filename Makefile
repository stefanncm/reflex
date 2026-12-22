TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard
# rootless or roothide (the workflow builds both)
THEOS_PACKAGE_SCHEME ?= roothide

include $(THEOS)/makefiles/common.mk

RF_VERSION := $(shell grep '^Version:' control | cut -d' ' -f2)

TWEAK_NAME = Reflex
Reflex_FILES = tweak/Tweak.m tweak/RFMatch.c
Reflex_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function -Wno-error -DRF_VERSION=\"$(RF_VERSION)\"
Reflex_FRAMEWORKS = UIKit Foundation CoreGraphics IOSurface

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += app ccmodule
include $(THEOS_MAKE_PATH)/aggregate.mk
