LOCAL_PATH:= $(call my-dir)

ifeq ($(TARGET_ARCH_ABI),armeabi-v7a)
PREFIX = $(PREFIX32)
endif
ifeq ($(TARGET_ARCH_ABI),arm64-v8a)
PREFIX = $(PREFIX64)
endif
ifeq ($(TARGET_ARCH_ABI),x86_64)
PREFIX = $(PREFIX_X64)
endif
ifeq ($(TARGET_ARCH_ABI),x86)
PREFIX = $(PREFIX_X86)
endif

# Fully self-contained player binary: mpv, FFmpeg and every other third-party
# dependency are linked from the static archives in $(PREFIX)/lib into this one
# shared library. Only Android system libraries stay dynamic -- bionic libc is
# never statically linked, so getaddrinfo keeps resolving DNS through the
# system resolver.
include $(CLEAR_VARS)

LOCAL_MODULE    := player
LOCAL_CFLAGS    := -Werror
LOCAL_CPPFLAGS  += -std=c++11
LOCAL_C_INCLUDES := $(PREFIX)/include
LOCAL_SRC_FILES := \
	main.cpp \
	stream.cpp \
	render.cpp \
	request.cpp \
	log.cpp \
	jni_utils.cpp \
	property.cpp \
	event.cpp \
	audio_pcm.cpp \
	node.cpp \
	thumbnail.cpp

# pkg-config --static expands mpv's Requires transitively (FFmpeg, libass,
# libplacebo, luajit, mbedtls, curl, ...), keeping the archives in the correct
# link order. The .pc files hardcode prefix=/usr/local, so remap it to the
# real prefix instead of using PKG_CONFIG_SYSROOT_DIR (which mangles the
# absolute archive paths meson embedded for iconv). Static c++ comes from
# APP_STL=c++_static, so the pkg-config leftovers referencing a shared or
# host c++ runtime (-lc++_shared, -lc++), the executable-only -Wl,-E export
# flag, and the stale host -L/usr/local/lib are filtered out by exact token.
MPV_STATIC_LIBS := $(shell PKG_CONFIG_LIBDIR="$(PREFIX)/lib/pkgconfig" pkg-config --static --define-variable=prefix=$(PREFIX) --libs mpv | tr ' ' '\n' | grep -vxF -e '-lc++_shared' -e '-lc++' -e '-lc' -e '-lunwind' -e '-Wl,-E' -e '-pthread' -e '-L/usr/local/lib' | tr '\n' ' ')

LOCAL_LDLIBS    := -llog -latomic -ljnigraphics -ldl $(MPV_STATIC_LIBS)

# FFmpeg's ARM64 assembly references cross-object global tables with direct
# adrp+add relocations; binding the shared library's own globals internally
# makes those relocations legal (same approach as FFmpeg's own shared build).
LOCAL_LDFLAGS   := -Wl,-Bsymbolic

include $(BUILD_SHARED_LIBRARY)

# Media stream inventory / subtitle-attachment export (from mpvRx). A tiny
# companion library that carries no FFmpeg code of its own: it declares
# DT_NEEDED on libplayer.so and every FFmpeg entry point resolves against the
# static FFmpeg 9.1-fongmi already linked into libplayer.so at load time.
include $(CLEAR_VARS)

LOCAL_MODULE    := media_info_export
LOCAL_CFLAGS    := -Werror
LOCAL_C_INCLUDES := $(PREFIX)/include
LOCAL_SRC_FILES := media_info_export.c
LOCAL_SHARED_LIBRARIES := player
LOCAL_LDLIBS    := -llog

include $(BUILD_SHARED_LIBRARY)
