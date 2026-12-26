#!/bin/bash
# isaCloud: gera whisper/build/whisper.xcframework (whisper.cpp estático, só CPU) para o app Monal.
#
# Fatias: device arm64 e simulador arm64 + x86_64 (fat). Alvo mínimo iOS 17.0.
# Uso:
#   scripts/build-whisper-ios.sh            pula o trabalho se a xcframework estiver em dia
#   scripts/build-whisper-ios.sh --force    recompila tudo
# Variáveis:
#   WHISPER_IOS_ACCELERATE=0   desliga o Accelerate (GGML_ACCELERATE, ligado por padrão)
#   WHISPER_IOS_JOBS=N         paralelismo do cmake (padrão: núcleos)
#
# REGRA: o iPhone XR (A12) não tem dotprod nem i8mm. A lib do device é compilada com no máximo
# armv8.2-a+fp16, e o script falha se o disassembly tiver sdot/udot/smmla e afins.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/whisper/whisper.cpp"
OUT="$ROOT/whisper/build"
XCF="$OUT/whisper.xcframework"
HEADERS="$OUT/headers"
MIN_IOS="17.0"
ARM_ARCH="armv8.2-a+fp16"
ACCELERATE="${WHISPER_IOS_ACCELERATE:-1}"
JOBS="${WHISPER_IOS_JOBS:-$(sysctl -n hw.ncpu)}"
FORCE=0

usage() {
    sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Opção desconhecida: $arg" >&2; usage >&2; exit 2 ;;
    esac
done

if ! command -v cmake >/dev/null 2>&1; then
    echo "erro: cmake não encontrado no PATH. Instale com 'brew install cmake' ou 'port install cmake' e rode de novo." >&2
    exit 1
fi
if ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo "erro: SDK do iPhoneOS não encontrado (xcode-select aponta para o Xcode certo?)." >&2
    exit 1
fi
if [[ ! -f "$SRC/CMakeLists.txt" ]]; then
    echo "erro: whisper.cpp não está em $SRC" >&2
    exit 1
fi

# Já em dia: a xcframework é mais nova que o script e que as fontes do vendor.
if [[ $FORCE -eq 0 && -f "$XCF/Info.plist" ]]; then
    if [[ -z "$(find "$SRC" "$0" -newer "$XCF/Info.plist" -type f -print -quit)" ]]; then
        echo "whisper.xcframework já está em dia ($XCF). Use --force para recompilar."
        exit 0
    fi
fi

echo "==> Compilando whisper.cpp (min iOS $MIN_IOS, ARM $ARM_ARCH, accelerate=$ACCELERATE)"

# O vendor não é o projeto de topo: um CMakeLists de empacotamento faz add_subdirectory dele.
# Assim o whisper.cpp não roda o passo de projeto raiz (que exige bindings/, fora do vendor).
WRAP="$OUT/cmake-wrapper"
write_wrapper() {
    mkdir -p "$WRAP"
    cat > "$WRAP/CMakeLists.txt" <<WRAPPER
cmake_minimum_required(VERSION 3.14)
project(whisper-ios-wrapper C CXX ASM)
add_subdirectory("$SRC" whisper)
WRAPPER
}

# find_lib <dir> <nome.a>: caminho da biblioteca gerada (falha se não existir)
find_lib() {
    local found
    found="$(find "$1" -name "$2" -type f | head -1)"
    if [[ -z "$found" ]]; then
        echo "erro: biblioteca ausente: $2 em $1" >&2
        exit 1
    fi
    echo "$found"
}

# build_slice <nome> <sysroot> <archs> <arm-arch-or-empty>
build_slice() {
    local name="$1" sysroot="$2" archs="$3" arm_arch="$4"
    local dir="$OUT/slices/$name"
    local libs=() lib
    echo "--> fatia $name"
    rm -rf "$dir"
    cmake -S "$WRAP" -B "$dir" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_FLAGS_RELEASE="-O3 -DNDEBUG" \
        -DCMAKE_CXX_FLAGS_RELEASE="-O3 -DNDEBUG" \
        -DCMAKE_SYSTEM_NAME=iOS \
        -DCMAKE_OSX_SYSROOT="$sysroot" \
        -DCMAKE_OSX_ARCHITECTURES="$archs" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_IOS" \
        -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
        -DBUILD_SHARED_LIBS=OFF \
        -DWHISPER_BUILD_TESTS=OFF \
        -DWHISPER_BUILD_EXAMPLES=OFF \
        -DWHISPER_BUILD_SERVER=OFF \
        -DWHISPER_CURL=OFF \
        -DWHISPER_SDL2=OFF \
        -DWHISPER_COREML=OFF \
        -DGGML_NATIVE=OFF \
        -DGGML_CPU_ARM_ARCH="$arm_arch" \
        -DGGML_ACCELERATE="$([[ "$ACCELERATE" == "1" ]] && echo ON || echo OFF)" \
        -DGGML_OPENMP=OFF \
        -DGGML_METAL=OFF \
        -DGGML_BLAS=OFF \
        -DGGML_CUDA=OFF \
        -DGGML_LLAMAFILE=OFF \
        -DGGML_CCACHE=OFF \
        > "$dir.configure.log" 2>&1 || { echo "erro: configure falhou ($dir.configure.log)" >&2; exit 1; }

    cmake --build "$dir" --config Release --target whisper -j "$JOBS" > "$dir.build.log" 2>&1 \
        || { echo "erro: build falhou ($dir.build.log)" >&2; tail -40 "$dir.build.log" >&2; exit 1; }

    for lib in libwhisper.a libggml.a libggml-base.a libggml-cpu.a; do
        libs+=("$(find_lib "$dir" "$lib")")
    done
    xcrun libtool -static -o "$dir/libwhisper.a" "${libs[@]}"
}

rm -rf "$OUT/slices"
mkdir -p "$OUT/slices"
write_wrapper

build_slice device-arm64 iphoneos arm64 "$ARM_ARCH"
build_slice sim-arm64 iphonesimulator arm64 "$ARM_ARCH"
build_slice sim-x86_64 iphonesimulator x86_64 ""

echo "--> fat do simulador (arm64 + x86_64)"
mkdir -p "$OUT/slices/sim-fat"
xcrun lipo -create \
    "$OUT/slices/sim-arm64/libwhisper.a" \
    "$OUT/slices/sim-x86_64/libwhisper.a" \
    -output "$OUT/slices/sim-fat/libwhisper.a"

echo "==> Headers (sem module map: ver o comentário abaixo)"
rm -rf "$HEADERS"
mkdir -p "$HEADERS"
cp "$SRC/include/whisper.h" "$HEADERS/"
for h in ggml.h ggml-alloc.h ggml-backend.h ggml-cpu.h ggml-opt.h gguf.h; do
    cp "$SRC/ggml/include/$h" "$HEADERS/"
done
# isaCloud: no module.modulemap here. Xcode copies the headers of an xcframework to include/ and the rust xcframework
# already has a module.modulemap there ("Multiple commands produce .../include/module.modulemap"). The app imports
# WhisperEngine.h through its bridging header and the .mm includes "whisper.h" by path.
rm -f "$HEADERS/module.modulemap"

echo "==> Conferindo instruções proibidas na fatia do device (XR/A12: sem dotprod nem i8mm)"
DEVICE_LIB="$OUT/slices/device-arm64/libwhisper.a"
# sdot/udot (dotprod), smmla/ummla/usmmla/sudot/usdot (i8mm), bfdot/bfmmla (bf16)
BAD_RE=$'\t(s|u|us|su)(dot|mmla)[. \t]|\tbf(dot|mmla)[. \t]'
hits="$(xcrun otool -tv "$DEVICE_LIB" | grep -E "$BAD_RE" | head -5 || true)"
if [[ -n "$hits" ]]; then
    echo "erro: a lib do device contém instruções proibidas (dotprod/i8mm/bf16):" >&2
    echo "$hits" >&2
    exit 1
fi
echo "    ok: nenhuma instrução sdot/udot/smmla/bfdot na lib do device"

echo "==> Criando xcframework"
rm -rf "$XCF"
xcodebuild -create-xcframework \
    -library "$OUT/slices/device-arm64/libwhisper.a" -headers "$HEADERS" \
    -library "$OUT/slices/sim-fat/libwhisper.a" -headers "$HEADERS" \
    -output "$XCF" > "$OUT/create-xcframework.log" 2>&1 \
    || { echo "erro: xcodebuild -create-xcframework falhou ($OUT/create-xcframework.log)" >&2; exit 1; }

echo "==> Tamanho por fatia"
du -h "$OUT/slices/device-arm64/libwhisper.a" "$OUT/slices/sim-fat/libwhisper.a" \
    "$OUT/slices/sim-arm64/libwhisper.a" "$OUT/slices/sim-x86_64/libwhisper.a"
echo "==> Pronto: $XCF"
