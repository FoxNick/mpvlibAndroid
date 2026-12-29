#!/bin/bash -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
BUILD="$DIR/.."
MPV_ANDROID="$DIR/../.."

. $BUILD/include/path.sh
. $BUILD/include/depinfo.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf $MPV_ANDROID/{app,.}/build $MPV_ANDROID/app/src/main/{libs,obj}
	exit 0
else
	exit 255
fi

nativeprefix () {
	if [ -f $BUILD/prefix/$1/lib/libmpv.a ]; then
		echo $BUILD/prefix/$1
	else
		echo >&2 "Warning: libmpv.a not found in native prefix for $1, support will be omitted"
	fi
}

prefix32=$(nativeprefix "armv7l")
prefix64=$(nativeprefix "arm64")
prefix_x64=$(nativeprefix "x86_64")
prefix_x86=$(nativeprefix "x86")

if [[ -z "$prefix32" && -z "$prefix64" && -z "$prefix_x64" && -z "$prefix_x86" ]]; then
	echo >&2 "Error: no mpv library detected."
	exit 255
fi

if [ -n "$MPV_PACKAGE_ONLY" ]; then
	# Native libraries were restored from the FongMi native cache; only the
	# AAR packaging below runs, for the current version.
	echo "Skipping ndk-build because MPV_PACKAGE_ONLY is set."
else
	PREFIX32="$prefix32" PREFIX64="$prefix64" PREFIX_X64="$prefix_x64" PREFIX_X86="$prefix_x86" \
	ndk-build -C app/src/main -j$cores

	for libs in app/src/main/libs/*/; do
		abi=$(basename "$libs")
		[ -f "$libs/libplayer.so" ] || continue
		if readelf --wide --dyn-syms "$libs/libplayer.so" | grep -Eq '[[:space:]]clone@LIBC([[:space:]]|$)'; then
			echo >&2 "Error: $abi libplayer.so still imports clone@LIBC; refusing to package it."
			exit 1
		fi
		if ! readelf --wide --dyn-syms "$libs/libplayer.so" | grep -Eq '[[:space:]]fork@LIBC([[:space:]]|$)'; then
			echo >&2 "Error: $abi libplayer.so does not import fork@LIBC; subprocess fallback is missing."
			exit 1
		fi
		needed=$(readelf --wide --dynamic "$libs/libplayer.so" | sed -n 's/.*(NEEDED).*\[\(.*\)\].*/\1/p')
		printf >&2 '[%s] libplayer dynamic dependencies: %s\n' "$abi" "$(echo "$needed" | tr '\n' ' ')"
		case "$needed" in
			*libc++_shared.so*)
				echo >&2 "Error: $abi libplayer.so depends on libc++_shared.so; standalone packaging is broken."
				exit 1
				;;
			*libffmpeg.so*)
				echo >&2 "Error: $abi libplayer.so depends on libffmpeg.so; standalone packaging is broken."
				exit 1
				;;
		esac
		# Media-info export (from mpvRx) is compiled into libplayer.so itself;
		# verify its two JNI entry points are exported so the app-side
		# MediaInfoOps binding resolves against this single binary.
		if ! llvm-nm -D "$libs/libplayer.so" | grep -q "Java_app_gyrolet_mpvrx_utils_media_MediaInfoOps_nativeListExports"; then
			echo >&2 "Error: $abi libplayer.so does not export the MediaInfoOps JNI entry points."
			exit 1
		fi
	done
fi

if [ -n "$MPV_ANDROID_NATIVE_ONLY" ]; then
	echo "Skipping Gradle AAR build because MPV_ANDROID_NATIVE_ONLY is set."
	exit 0
fi

chmod +x "$BUILD/scripts/write_versions.sh"
"$BUILD/scripts/write_versions.sh" "$ndk_suffix"

### Java parts
# Android's gradle plugin needs both of these to correctly strip libraries.
# We could pass them directly to Gradle but by using this file it will persist
# inside Android Studio too.
printf '%s\n' \
	"# This file is automatically written by the build scripts, and read using Gradle" \
	"ndkVersion=$v_ndk_n" "ndkRoot=$ANDROID_NDK_ROOT" >ndk.properties

targets=(assembleDebug)
if [ -n "$MPV_PACKAGE_ONLY" ]; then
	# Packaging a cached native build: the debug AAR would only be thrown away.
	targets=()
fi
if [ -z "$DONT_BUILD_RELEASE" ]; then
	targets+=(assembleRelease)
fi
./gradlew "${targets[@]}"
