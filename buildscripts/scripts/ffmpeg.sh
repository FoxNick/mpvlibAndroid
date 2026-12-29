#!/bin/bash -e

. ../../include/path.sh
. ../../include/depinfo.sh
. ../../include/cmake-android.sh

if [ "$1" == "build" ]; then
	true
elif [ "$1" == "clean" ]; then
	rm -rf _build$ndk_suffix _build_arcdav3a$ndk_suffix
	exit 0
else
	exit 255
fi

if ! git apply --reverse --check ../../patches/ffmpeg_force_mpegts.patch 2>/dev/null; then
	git apply ../../patches/ffmpeg_force_mpegts.patch
fi

mkdir -p _build$ndk_suffix
cd _build$ndk_suffix

cpu=armv7-a
[[ "$ndk_triple" == "aarch64"* ]] && cpu=armv8-a
[[ "$ndk_triple" == "x86_64"* ]] && cpu=generic
[[ "$ndk_triple" == "i686"* ]] && cpu="i686 --disable-asm"

cpuflags=
[[ "$ndk_triple" == "arm"* ]] && cpuflags="$cpuflags -mfpu=neon -mcpu=cortex-a8"

if ! grep -q -- "--enable-libarcdav3a" ../configure; then
	echo "FFmpeg source does not contain libarcdav3a support. Update the pinned FFmpeg branch." >&2
	exit 1
fi

av3a_source="../dependency/avs3a"
if ! grep -q -- "--enable-libuavs3d" ../configure; then
	echo "FFmpeg source does not contain libuavs3d support." >&2
	exit 1
fi

av3a_build="../_build_arcdav3a$ndk_suffix"
if [ ! -f "$av3a_source/CMakeLists.txt" ]; then
	echo "FFmpeg source does not contain dependency/avs3a. Update the pinned FFmpeg branch." >&2
	exit 1
fi
# CMake FetchContent clones Eigen from gitlab.com, which intermittently rejects requests under load.
av3a_cmake_args=(-DBUILD_SHARED_LIBS=OFF)
# FetchContent (boost tarball, libear + submodules) can be very slow through
# some proxies; prefer pre-staged sources under sources/ when present so the
# configure step stays fully offline and deterministic.
[ -d "$DIR/sources/boost_1_87_0-src" ] && \
	av3a_cmake_args+=(-DFETCHCONTENT_SOURCE_DIR_ARCDAV3A_BOOST="$DIR/sources/boost_1_87_0-src")
[ -d "$DIR/sources/libear" ] && \
	av3a_cmake_args+=(-DFETCHCONTENT_SOURCE_DIR_ARCDAV3A_EAR="$DIR/sources/libear")
for attempt in 1 2 3 4 5; do
	if android_cmake_setup "$av3a_source" "$av3a_build" "${av3a_cmake_args[@]}"; then
		break
	fi
	if [ "$attempt" -eq 5 ]; then
		echo "AV3A dependency configure failed after $attempt attempts." >&2
		exit 1
	fi
	echo "AV3A dependency configure failed (attempt $attempt); retrying in $((attempt * 30))s." >&2
	rm -rf "$av3a_build/_deps"
	sleep $((attempt * 30))
done
android_cmake_build "$av3a_build"
android_cmake_install "$av3a_build"

args=(
	--target-os=android --enable-cross-compile
	--cross-prefix=$ndk_triple- --cc=$CC --pkg-config=pkg-config --nm=llvm-nm
	--pkg-config-flags=--static
	--ar=$AR --ranlib=$RANLIB
	--arch=${ndk_triple%%-*} --cpu=$cpu
	--extra-cflags="-I$prefix_dir/include $cpuflags" --extra-ldflags="-L$prefix_dir/lib"

	--enable-{jni,mediacodec,mbedtls,libdav1d,libxml2,libmysofa,libaribcaption,libarcdav3a,libuavs3d} --disable-vulkan
	--enable-{static,pic,gpl,version3} --disable-shared

	# disable unneeded parts
	--disable-{stripping,doc,programs}
	# to keep the build lean we disable some feature quite aggressively:
	# - muxers, encoders: mpv-android does not have any way to use these
	# - devices: no practical use on Android
	--disable-{muxers,encoders,devices}
	# useful to taking screenshots
	--enable-encoder=mjpeg,png
	# useful for the `dump-cache` command and mpv audio passthrough
	--enable-muxer=mov,matroska,mpegts,spdif
	# Codec slimming for the static single-binary packaging: keep only the
	# decoders this build needs -- the FongMi profile's own additions and
	# heavily patched cores (libdav1d, libuavs3d, libarcdav3a, libaribcaption,
	# the mediacodec hardware decoders, the patched vvc) plus the common
	# playback set. Everything else is dead .text in a self-contained .so.
	--disable-decoders
	--enable-decoder=h264,hevc,vvc,mpeg1video,mpeg2video,mpegvideo,mpeg4,h263,h263i,flv,libuavs3d,libarcdav3a \
	--enable-decoder=vp8,vp9,av1,libdav1d,theora,vc1,vc1image,wmv1,wmv2,wmv3,wmv3image,msmpeg4v1,msmpeg4v2,msmpeg4v3 \
	--enable-decoder=mjpeg,mjpegb,png,apng,bmp,wbmp,gif,webp,webp_anim,dpx,dvvideo,prores,prores_raw,mvc1,rawvideo \
	--enable-decoder=h264_mediacodec,hevc_mediacodec,mpeg2_mediacodec,mpeg4_mediacodec,vp8_mediacodec,vp9_mediacodec,av1_mediacodec \
	--enable-decoder=aac,aac_latm,mp1,mp2,mp3,mp3adu,mp3on4,flac,opus,vorbis,ac3,ac3_fixed,eac3,dca,truehd,mlp \
	--enable-decoder=alac,ape,wavpack,tta,amrnb,amrwb,cook,sipr,wmav1,wmav2,wmalossless,wmapro,s302m \
	--enable-decoder=pcm_alaw,pcm_mulaw,pcm_s16le,pcm_s16be,pcm_s16le_planar,pcm_s16be_planar,pcm_s24le,pcm_s24le_planar \
	--enable-decoder=pcm_s32le,pcm_s32le_planar,pcm_f32le,pcm_f32be,pcm_f64le,pcm_u8,pcm_s8,pcm_dvd,pcm_bluray \
	--enable-decoder=adpcm_ima_wav,adpcm_ms,adpcm_ima_qt,adpcm_yamaha,adpcm_swf,adpcm_ima_amv \
	--enable-decoder=dsd_lsbf,dsd_msbf,dsd_lsbf_planar,dsd_msbf_planar \
	--enable-decoder=aac_mediacodec,mp3_mediacodec,amrnb_mediacodec,amrwb_mediacodec \
	--enable-decoder=subrip,ssa,ass,webvtt,movtext,xsub,subviewer,subviewer1,pgssub,dvbsub,libaribcaption,text \
	--enable-decoder=ccaption,microdvd,jacosub,pjs,realtext,stl,vplayer,mpl2
)
../configure "${args[@]}"

make -j$cores
make DESTDIR="$prefix_dir" install
