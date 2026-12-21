TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Reflex
Reflex_FILES = main.m RFStore.m RFUI.m zip/RWZip.c zip/miniz/miniz.c zip/miniz/miniz_tdef.c zip/miniz/miniz_tinfl.c zip/miniz/miniz_zip.c
Reflex_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
Reflex_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function -Wno-error
Reflex_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
