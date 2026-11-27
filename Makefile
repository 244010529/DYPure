#
#  DYPure —— 非越狱 P12 自签单文件 arm64 抖音增强插件
#  仅供 Feather 等自签工具直接注入单个 DYPure.dylib（无外部 .bundle / 无越狱路径）
#

TARGET = iphone:clang:latest:14.0
ARCHS = arm64
DEBUG = 0
FINALPACKAGE = 1

INSTALL_TARGET_PROCESSES = Aweme

DK_VERSION := $(shell awk -F': *' '$$1 == "Version" { print $$2; exit }' control)
ifeq ($(strip $(DK_VERSION)),)
$(error Missing Version in control)
endif

unexport THEOS_PACKAGE_SCHEME

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DYPure
DYPure_FILES = $(shell find src -type f \( -name '*.m' -o -name '*.mm' -o -name '*.x' -o -name '*.xm' -o -name '*.c' -o -name '*.cc' -o -name '*.cpp' \) | sort)
DYPure_INCLUDE_DIRS = $(shell find src -type d | sort)
DYPure_CFLAGS = -fobjc-arc -w $(addprefix -I,$(DYPure_INCLUDE_DIRS)) -DDK_VERSION=@\"$(DK_VERSION)\"
DYPure_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics Photos PhotosUI ImageIO UniformTypeIdentifiers AudioToolbox AVFAudio AVFoundation CoreMedia MediaToolbox Accelerate LocalAuthentication
DYPure_LDFLAGS += -lz -Wl,-install_name,@rpath/DYPure.dylib
DYPure_LOGOS_DEFAULT_GENERATOR = internal

export THEOS_STRICT_LOGOS = 0
export ERROR_ON_WARNINGS = 0
export LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk

clean::
	@rm -rf .theos packages

dylib::
	@rm -rf .theos packages
	@mkdir -p packages
	@$(MAKE) all FINALPACKAGE=1 DEBUG=0
	@DYLIB=$$(find .theos/obj -maxdepth 3 -name 'DYPure.dylib' | head -n 1); \
	 if [ -z "$$DYLIB" ]; then echo "error: DYPure.dylib not found"; exit 1; fi; \
	 cp -f "$$DYLIB" packages/DYPure.dylib
	@echo "==> 非越狱独立 arm64 成品: packages/DYPure.dylib"
