#!/usr/bin/env bash
# Compila um ffmpeg/ffprobe mínimo, LGPL (sem --enable-gpl, sem bibliotecas externas), para embutir no app.
# Só o que o Second Take usa: MOV/MP4, H.264/HEVC (demux, parse, decode), PCM, MP4 com -c copy,
# PNG para a prévia, ffprobe -count_frames, arquivo e pipe.
#
# Uso: scripts/build_ffmpeg.sh <pasta-de-saída> [macos|linux|win64]
#   macos  nativo (no Mac Apple Silicon sai arm64)
#   linux  nativo (testes no CI)
#   win64  cruzado no Linux com mingw-w64 (apt install mingw-w64 nasm)
# Saída: ffmpeg[.exe], ffprobe[.exe], LICENSE.md, COPYING.LGPLv2.1, BUILD.txt e
#        ffmpeg-<versão>-src.tar.gz (o código-fonte exato, publicado junto da release: exigência da LGPL).
set -euo pipefail

FFMPEG_TAG="n9.0.3"
FFMPEG_COMMIT="76c070aa057b590b75343e848f8b98b03c496572"   # commit da tag, conferido no clone
FFMPEG_REPO="https://github.com/FFmpeg/FFmpeg.git"

OUT="${1:?uso: build_ffmpeg.sh <pasta-de-saída> [macos|linux|win64]}"
TARGET="${2:-}"
if [ -z "$TARGET" ]; then
  case "$(uname -s)" in Darwin) TARGET=macos ;; *) TARGET=linux ;; esac
fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd -P)"

WORK=$(mktemp -d /tmp/secondtake-ffmpeg.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

git -c advice.detachedHead=false clone -q --depth 1 --branch "$FFMPEG_TAG" "$FFMPEG_REPO" "$WORK/src"
GOT=$(git -C "$WORK/src" rev-parse HEAD)
if [ "$GOT" != "$FFMPEG_COMMIT" ]; then
  echo "Erro: a tag $FFMPEG_TAG aponta para $GOT, esperado $FFMPEG_COMMIT." >&2; exit 1
fi
git -C "$WORK/src" archive --format=tar.gz --prefix="ffmpeg-$FFMPEG_TAG/" -o "$OUT/ffmpeg-$FFMPEG_TAG-src.tar.gz" HEAD

CONF=(
  --disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug
  --disable-ffplay --disable-avdevice --enable-static --disable-shared
  --enable-protocol=file,pipe,fd
  --enable-demuxer=mov,h264,hevc
  --enable-muxer=mp4,image2pipe
  --enable-parser=h264,hevc
  --enable-decoder=h264,hevc,pcm_s16be,pcm_s16le,pcm_s24be,pcm_s24le
  --enable-encoder=png
  --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb,extract_extradata
  --enable-filter=scale,format,null,anull,aformat,aresample,copy
  --enable-zlib
)
EXE=""
case "$TARGET" in
  macos) CONF+=(--extra-cflags=-mmacosx-version-min=11.0 --extra-ldflags=-mmacosx-version-min=11.0) ;;
  linux) ;;
  win64) CONF+=(--target-os=mingw32 --arch=x86_64 --cross-prefix=x86_64-w64-mingw32- --extra-ldflags=-static)
         EXE=".exe" ;;
  *) echo "Alvo desconhecido: $TARGET" >&2; exit 2 ;;
esac
# zlib (encoder PNG): no Mac e no Linux vem do sistema; no win64 cruzado, compilamos a zlib estática
if [ "$TARGET" = "win64" ]; then
  ZLIB_VER="1.3.1"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "v$ZLIB_VER" https://github.com/madler/zlib.git "$WORK/zlib"
  (cd "$WORK/zlib" && make -s -f win32/Makefile.gcc PREFIX=x86_64-w64-mingw32- libz.a >/dev/null)
  CONF+=(--extra-cflags="-I$WORK/zlib" --extra-ldflags="-L$WORK/zlib")
fi

(cd "$WORK/src" && ./configure "${CONF[@]}" >"$WORK/configure.log" 2>&1) \
  || { tail -40 "$WORK/configure.log" "$WORK/src/ffbuild/config.log" >&2; exit 1; }
if grep -q '^#define CONFIG_GPL 1' "$WORK/src/config.h"; then
  echo "Erro: o build ficou GPL." >&2; exit 1
fi
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
make -C "$WORK/src" -s -j"$JOBS" "ffmpeg$EXE" "ffprobe$EXE" >/dev/null

for b in ffmpeg ffprobe; do
  cp "$WORK/src/$b$EXE" "$OUT/$b$EXE"
  case "$TARGET" in win64) x86_64-w64-mingw32-strip "$OUT/$b$EXE" ;; *) strip "$OUT/$b$EXE" 2>/dev/null || true ;; esac
done
cp "$WORK/src/LICENSE.md" "$WORK/src/COPYING.LGPLv2.1" "$OUT/"
{
  echo "FFmpeg $FFMPEG_TAG (commit $FFMPEG_COMMIT), LGPL v2.1 ou posterior"
  echo "Fonte: $FFMPEG_REPO (tag $FFMPEG_TAG) e ffmpeg-$FFMPEG_TAG-src.tar.gz na release do Second Take"
  echo "Alvo: $TARGET"
  echo "configure ${CONF[*]}"
} > "$OUT/BUILD.txt"
ls -l "$OUT"
