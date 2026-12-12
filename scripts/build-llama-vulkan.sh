#!/data/data/com.termux/files/usr/bin/bash
# Build llama.cpp with the Vulkan (Mali/pre-1.2) + CPU backends.
set -euo pipefail

LLAMA_DIR="${LLAMA_DIR:-$HOME/llama.cpp}"
BUILD_DIR="${BUILD_DIR:-$LLAMA_DIR/build-vulkan}"
JOBS="${JOBS:-3}"
PATCH_FILE="${PATCH_FILE:-$(cd "$(dirname "$0")/.." && pwd)/patches/mali-vulkan-vk11-and-queue-fix.patch}"

cd "$LLAMA_DIR"

if grep -q 'NULL queue from vkGetDeviceQueue2' ggml/src/ggml-vulkan/ggml-vulkan.cpp; then
    echo "patch already applied"
else
    echo "applying $PATCH_FILE"
    git apply "$PATCH_FILE"
fi

cmake -S . -B "$BUILD_DIR" \
    -DCMAKE_BUILD_TYPE=Release \
    -DGGML_VULKAN=ON \
    -DGGML_OPENCL=OFF \
    -DGGML_CPU=ON \
    -DGGML_NATIVE=ON \
    -DGGML_BACKEND_DL=OFF \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DLLAMA_BUILD_SERVER=ON

cmake --build "$BUILD_DIR" \
    --target llama-cli llama-server llama-bench llama-completion llama-quantize \
    -j "$JOBS"

echo
echo "Built: $BUILD_DIR/bin"
echo "Test:  LD_LIBRARY_PATH=$BUILD_DIR/bin $BUILD_DIR/bin/llama-cli --list-devices"
