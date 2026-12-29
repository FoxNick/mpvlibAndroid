APP_ABI :=
ifneq ($(PREFIX32),)
APP_ABI += armeabi-v7a
endif
ifneq ($(PREFIX64),)
APP_ABI += arm64-v8a
endif
ifneq ($(PREFIX_X64),)
APP_ABI += x86_64
endif
ifneq ($(PREFIX_X86),)
APP_ABI += x86
endif

APP_PLATFORM := android-24
# Standalone single-binary packaging: statically link libc++ so no
# libc++_shared.so has to ship alongside the player library.
APP_STL := c++_static
APP_SUPPORT_FLEXIBLE_PAGE_SIZES := true

# This is a library distribution, not the final APK. Ship stripped release
# libraries so consuming APKs do not balloon by ~100 MB of debug symbols;
# the unstripped image stays in obj/local/... for native debugging.
APP_STRIP_MODE := --strip-all
