#!/data/data/com.termux/files/usr/bin/bash
# Install the self-contained llama.cpp Vulkan+CPU bundle to ~/llama-gpu and
# expose wrappers in ~/bin. All shared libs stay next to the binaries so an
# older /usr/lib llama-cpp package or a stale ~/llama-bin cannot be mixed in.
set -euo pipefail

SRC="${SRC:-$HOME/llama.cpp/build-vulkan/bin}"
DEST="${DEST:-$HOME/llama-gpu}"
PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
BIN_DIR="$DEST/bin"

if [ ! -x "$SRC/llama-cli" ]; then
    echo "error: $SRC/llama-cli not found; build first" >&2
    exit 1
fi

mkdir -p "$BIN_DIR" "$HOME/bin"

# Bundle executables and their shared libraries together.
cp -a "$SRC"/llama "$BIN_DIR"/ 2>/dev/null || true
for exe in llama-cli llama-server llama-bench llama-completion llama-quantize \
           llama-embedding llama-mtmd-cli llama-batched-bench llama-perplexity; do
    [ -e "$SRC/$exe" ] && cp -a "$SRC/$exe" "$BIN_DIR"/
done
cp -a "$SRC"/lib*.so* "$BIN_DIR"/

# Make the bundle relocatable and independent of /usr/lib and LD_LIBRARY_PATH.
if command -v patchelf >/dev/null 2>&1; then
    for f in "$BIN_DIR"/*; do
        [ -f "$f" ] || continue
        case "$(basename "$f")" in
            *.so*|llama|llama-*) patchelf --set-rpath "\$ORIGIN:$PREFIX/lib" "$f" 2>/dev/null || true ;;
        esac
    done
else
    echo "warning: patchelf not installed; wrappers will set LD_LIBRARY_PATH instead" >&2
fi

# Wrappers take precedence ( ~/bin is first on PATH ).
for exe in llama llama-cli llama-server llama-bench llama-completion llama-quantize \
           llama-embedding llama-mtmd-cli; do
    [ -x "$BIN_DIR/$exe" ] || continue
    cat > "$HOME/bin/$exe" <<EOF
#!/data/data/com.termux/files/usr/bin/sh
export LD_LIBRARY_PATH="$BIN_DIR:\${LD_LIBRARY_PATH:-}"
exec "$BIN_DIR/$exe" "\$@"
EOF
    chmod +x "$HOME/bin/$exe"
done

echo "Installed to $DEST"
echo "Wrappers: $HOME/bin/{llama,llama-cli,llama-server,llama-bench,...}"
echo
echo "Check:  llama-cli --list-devices"
echo "GPU:    llama-cli -m model.gguf"
echo "CPU:    llama-cli -m model.gguf -ngl 0"
