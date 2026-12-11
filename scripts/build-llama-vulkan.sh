#!/usr/bin/env bash
set -euo pipefail

REF="dd6b0fa"
INSTALL_NAME=""
INSTALL_BASE="${LLAMA_INSTALL_BASE:-$HOME/.local/opt/llama.cpp}"
JOBS="$(nproc 2>/dev/null || echo 8)"

usage() {
  cat <<EOF
Usage: $(basename "$0") [--ref COMMIT_OR_TAG] [--name DIR_NAME] [--jobs N]

Build llama-server, llama-cli, and llama-bench from ggml-org/llama.cpp with Vulkan
enabled and install them alongside their shared libraries under:
  $INSTALL_BASE/<name>/

Options:
  --ref REF     Git branch, tag, or commit in ggml-org/llama.cpp (default: $REF)
  --name NAME   Target directory name under $INSTALL_BASE (default: llama-master-<ref>-vulkan)
  --jobs N      Parallel build jobs (default: $JOBS)
  -h, --help    Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref) REF="$2"; shift 2 ;;
    --name) INSTALL_NAME="$2"; shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

INSTALL_NAME="${INSTALL_NAME:-llama-master-${REF}-vulkan}"
DEST="$INSTALL_BASE/$INSTALL_NAME"

for tool in git cmake ninja; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required build tool: $tool" >&2; exit 1; }
done

TMP_DIR="$(mktemp -d -t llama-vulkan-build-XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Cloning ggml-org/llama.cpp ($REF)..."
git clone https://github.com/ggml-org/llama.cpp.git "$TMP_DIR/src"
git -C "$TMP_DIR/src" checkout "$REF"

echo "Configuring Vulkan release build (with \$ORIGIN RPATH)..."
cmake -S "$TMP_DIR/src" -B "$TMP_DIR/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DGGML_VULKAN=ON \
  -DGGML_NATIVE=ON \
  -DLLAMA_CURL=OFF \
  -DCMAKE_BUILD_RPATH='$ORIGIN' \
  -DCMAKE_INSTALL_RPATH='$ORIGIN'

echo "Compiling llama-server, llama-cli, llama-bench..."
cmake --build "$TMP_DIR/build" --target llama-server llama-cli llama-bench -j "$JOBS"

mkdir -p "$DEST"
cp -a "$TMP_DIR/build/bin/llama-server" "$TMP_DIR/build/bin/llama-cli" "$TMP_DIR/build/bin/llama-bench" "$DEST/"
cp -a "$TMP_DIR/build/bin/"*.so* "$DEST/" 2>/dev/null || true

echo "Installed Vulkan build into $DEST"
ls -lh "$DEST/llama-server"
