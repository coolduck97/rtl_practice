#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
WAVE_DIR="${ROOT_DIR}/waves"

mkdir -p "${BUILD_DIR}"
mkdir -p "${WAVE_DIR}"

iverilog -g2012 \
  -s tb_image_compressor_top \
  -o "${BUILD_DIR}/image_compressor_tb.vvp" \
  "${ROOT_DIR}/rtl/image_compressor_top.sv" \
  "${ROOT_DIR}/tb/tb_image_compressor_top.sv"

vvp "${BUILD_DIR}/image_compressor_tb.vvp"

iverilog -g2012 \
  -s tb_image_compressor_16x16 \
  -o "${BUILD_DIR}/image_compressor_16x16_tb.vvp" \
  "${ROOT_DIR}/rtl/image_compressor_top.sv" \
  "${ROOT_DIR}/tb/tb_image_compressor_16x16.sv"

vvp "${BUILD_DIR}/image_compressor_16x16_tb.vvp"
