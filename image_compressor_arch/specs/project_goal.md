# Image Compressor Project Goal

## Project Name
simple_image_compressor

## Purpose
간단한 grayscale image 압축 알고리즘을 조사하고,
architecture 및 μArchitecture 문서를 기반으로 RTL 구현과 검증을 진행한다.

## Scope
현재 단계에서는 architecture 문서를 기반으로 RTL 구현과 검증을 진행한다.

진행 범위:

1. Research
2. Architecture
3. μArchitecture
4. RTL Implementation
5. Testbench and Simulation

## Target Input
- Grayscale image
- 8-bit pixel
- Example size: 16x16 or 32x32
- Stream input format

## Target Output
- Compressed data stream
- 압축 방식은 Research 단계에서 비교 후 결정한다.

## Candidate Compression Methods
- RLE, Run-Length Encoding
- Delta Encoding
- Simple Block Compression
- JPEG-like DCT 방식은 이번 프로젝트에서는 제외 가능

## Final Deliverables
- research_summary.md
- architecture.md
- μArchitecture.md
- block_diagram.md
- interface_definition.md
- RTL implementation
- testbench
- simulation script
