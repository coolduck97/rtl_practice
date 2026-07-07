# ODC RTL Project Specification

## 1. Project Overview

ODC, Overdrive Compensation, RTL은 현재 입력되는 image와 이전 frame의 압축된 image 정보를 비교하여 보상된 image를 출력하는 image processing block이다.

본 프로젝트는 먼저 C reference model을 구현한 후, 동일한 동작을 RTL로 구현한다.
검증 환경에서는 C model output과 RTL output을 pixel 단위로 비교한다.

본 프로젝트의 목적은 다음과 같다.

1. RGB image stream 입력 처리
2. 현재 frame image compression
3. 이전 frame compressed image memory 저장 및 재사용
4. 이전 frame과 현재 frame의 차이값 계산
5. compensation output 생성
6. C model과 RTL의 bit-exact 비교

---

## 2. Design Scope

초기 버전은 학습용 RTL project를 목표로 하며, 다음 범위를 지원한다.

### Supported

* RGB888 image input
* R/G/B 각 channel 8-bit
* Pixel stream input
* `i_vsync`, `i_hsync`, `i_de` 기반 image timing
* 4x4 block-based compression
* Fixed-size compressed data
* Single-port SRAM 사용
* First frame bypass
* ODC enable / bypass mode
* C model과 RTL output 비교

### Not Supported in Initial Version

* Dynamic image size 변경
* 4의 배수가 아닌 image width/height
* AXI/APB register interface
* Multi-port SRAM
* Advanced ODC LUT
* Runtime programmable coefficient
* Chroma format, YUV format
* Alpha channel

---

## 3. Top RTL Structure

RTL file structure는 다음과 같다.

```text
odc_top.sv
 ├── memory_wrapper.sv
 ├── image_compression.sv
 └── image_compensation.sv
```

### 3.1 odc_top.sv

`odc_top.sv`는 ODC RTL의 top module이다.

역할은 다음과 같다.

* Input/output interface 처리
* Frame counter 관리
* Line counter 관리
* Pixel counter 관리
* 4x4 block counter 관리
* First frame detection
* ODC enable / bypass control
* Memory read/write scheduling
* Compression module 연결
* Compensation module 연결
* Output sync delay 관리

---

### 3.2 memory_wrapper.sv

`memory_wrapper.sv`는 ODC에서 사용하는 memory를 관리한다.

역할은 다음과 같다.

* Single-port SRAM interface
* Previous frame compressed data 저장
* Current frame compressed data overwrite
* 4x4 block buffer 관리
* SRAM read/write conflict 방지

Memory는 previous frame의 compressed block data를 저장한다.
Current frame의 compressed block data는 같은 address에 overwrite된다.

Single-port SRAM이므로 한 cycle에 read 또는 write 중 하나만 수행할 수 있다.

---

### 3.3 image_compression.sv

`image_compression.sv`는 현재 frame의 4x4 RGB block을 압축한다.

Compression unit은 다음과 같다.

```text
4x4 RGB block
```

Compression 방식은 다음과 같다.

```text
4x4 Block Mean + 2-bit Residual Compression
```

입력은 4x4 block에 해당하는 16개의 RGB pixel이고, 출력은 128-bit compressed block data이다.

---

### 3.4 image_compensation.sv

`image_compensation.sv`는 previous frame compressed block data를 이용하여 current pixel을 보상한다.

역할은 다음과 같다.

* Previous frame compressed block decompression
* Previous frame pixel approximation 생성
* Current pixel과 previous reconstructed pixel 차이 계산
* Compensation pixel 생성
* 0~255 saturation 처리

---

## 4. Parameters

ODC RTL은 다음 parameter를 사용한다.

```systemverilog
parameter int IMG_WIDTH        = 32;
parameter int IMG_HEIGHT       = 32;
parameter int PIXEL_WIDTH      = 8;
parameter int COLOR_CHANNELS   = 3;
parameter int BLOCK_SIZE       = 4;
parameter int SRAM_DATA_WIDTH  = 128;
parameter int ODC_GAIN_SHIFT   = 2;
```

Derived parameter는 다음과 같다.

```systemverilog
localparam int BLOCKS_PER_LINE  = IMG_WIDTH  / BLOCK_SIZE;
localparam int BLOCK_LINES      = IMG_HEIGHT / BLOCK_SIZE;
localparam int TOTAL_BLOCKS     = BLOCKS_PER_LINE * BLOCK_LINES;
```

초기 버전에서는 다음 조건을 만족해야 한다.

```text
IMG_WIDTH  % 4 == 0
IMG_HEIGHT % 4 == 0
```

4의 배수가 아닌 image size는 초기 버전에서 지원하지 않는다.

---

## 5. Input Interface

```systemverilog
input  logic        clk;
input  logic        reset_n;

input  logic        i_odc_en;

input  logic        i_vsync;
input  logic        i_hsync;
input  logic        i_de;

input  logic [7:0]  i_rdata;
input  logic [7:0]  i_gdata;
input  logic [7:0]  i_bdata;
```

### 5.1 Input Signal Description

| Signal     | Width | Description              |
| ---------- | ----: | ------------------------ |
| `clk`      |     1 | Main clock               |
| `reset_n`  |     1 | Active-low reset         |
| `i_odc_en` |     1 | ODC enable signal        |
| `i_vsync`  |     1 | Frame sync signal        |
| `i_hsync`  |     1 | Line sync signal         |
| `i_de`     |     1 | Input pixel valid signal |
| `i_rdata`  |     8 | Input red pixel data     |
| `i_gdata`  |     8 | Input green pixel data   |
| `i_bdata`  |     8 | Input blue pixel data    |

---

## 6. Output Interface

```systemverilog
output logic        o_vsync;
output logic        o_hsync;
output logic        o_de;

output logic [7:0]  o_rdata;
output logic [7:0]  o_gdata;
output logic [7:0]  o_bdata;
```

### 6.1 Output Signal Description

| Signal    | Width | Description               |
| --------- | ----: | ------------------------- |
| `o_vsync` |     1 | Output frame sync signal  |
| `o_hsync` |     1 | Output line sync signal   |
| `o_de`    |     1 | Output pixel valid signal |
| `o_rdata` |     8 | Output red pixel data     |
| `o_gdata` |     8 | Output green pixel data   |
| `o_bdata` |     8 | Output blue pixel data    |

`o_vsync`, `o_hsync`, `o_de`는 `o_rdata`, `o_gdata`, `o_bdata`와 timing이 맞도록 delay되어야 한다.

---

## 7. Image and Block Counter Rule

ODC는 input stream을 기준으로 pixel position을 계산한다.

### 7.1 Pixel Counter

`i_de == 1`인 cycle에서 pixel counter를 증가시킨다.

```text
pixel_x = current pixel position inside one line
pixel_y = current line position inside one frame
```

### 7.2 Block Counter

4x4 block 기준의 block position은 다음과 같이 계산한다.

```text
block_x = pixel_x / 4
block_y = pixel_y / 4
```

Block address는 다음과 같다.

```text
block_addr = block_y * BLOCKS_PER_LINE + block_x
```

Block 내부 pixel position은 다음과 같다.

```text
pixel_in_block_x = pixel_x % 4
pixel_in_block_y = pixel_y % 4
```

4x4 block 완료 조건은 다음과 같다.

```text
pixel_in_block_x == 3 && pixel_in_block_y == 3
```

---

## 8. Frame Operation

### 8.1 Reset State

`reset_n == 0`이면 내부 상태를 초기화한다.

초기화 대상은 다음과 같다.

* FSM state
* frame counter
* line counter
* pixel counter
* block counter
* first frame flag
* memory control signal
* output valid pipeline

Reset 이후 첫 번째 frame은 first frame으로 처리한다.

---

### 8.2 First Frame Operation

Reset 이후 첫 번째 frame에서는 previous frame data가 존재하지 않는다.

따라서 첫 번째 frame에서는 다음과 같이 동작한다.

1. Compensation을 수행하지 않는다.
2. Output pixel은 input pixel과 동일하다.
3. Current frame image는 compression한다.
4. Compression된 current frame data를 SRAM에 저장한다.
5. 첫 번째 frame이 끝나면 first frame flag를 clear한다.
6. 두 번째 frame부터 compensation을 수행한다.

First frame output rule은 다음과 같다.

```text
o_pixel = i_pixel
```

---

### 8.3 Normal Frame Operation

두 번째 frame부터는 previous frame compressed data를 사용한다.

Normal frame 동작은 다음과 같다.

1. 현재 4x4 block address를 계산한다.
2. 같은 block address에서 previous frame compressed data를 read한다.
3. Previous compressed data를 decompress한다.
4. Previous reconstructed pixel을 생성한다.
5. Current pixel과 previous reconstructed pixel의 차이를 계산한다.
6. Compensation pixel을 생성한다.
7. Current 4x4 block을 compression한다.
8. Current compressed block을 같은 SRAM address에 overwrite한다.

중요한 memory rule은 다음과 같다.

```text
previous frame data read → current frame block compression → current frame data write
```

---

## 9. Bypass Operation

`i_odc_en == 0`이면 ODC compensation은 수행하지 않는다.

Bypass mode 동작은 다음과 같다.

```text
output pixel = input pixel
```

하지만 current frame compression과 SRAM update는 계속 수행한다.

이유는 `i_odc_en`이 다시 1이 되었을 때 최신 previous frame data를 사용할 수 있어야 하기 때문이다.

### 9.1 Bypass Mode Summary

| Condition                        | Compensation | SRAM Update | Output            |
| -------------------------------- | ------------ | ----------- | ----------------- |
| First frame                      | Disable      | Enable      | Input bypass      |
| `i_odc_en == 0`                  | Disable      | Enable      | Input bypass      |
| Normal frame and `i_odc_en == 1` | Enable       | Enable      | Compensated pixel |

---

## 10. Compression Algorithm

압축 방식은 다음을 사용한다.

```text
4x4 Block Mean + 2-bit Residual Compression
```

### 10.1 Original Block Size

4x4 RGB block의 원본 data 크기는 다음과 같다.

```text
16 pixels x 24 bits = 384 bits
```

### 10.2 Compressed Block Size

Compressed block size는 128 bits로 고정한다.

각 color channel은 다음 정보를 가진다.

```text
mean     : 8 bits
residual : 2 bits x 16 pixels = 32 bits
```

한 channel당 compressed size는 다음과 같다.

```text
8 bits + 32 bits = 40 bits
```

RGB 전체 compressed size는 다음과 같다.

```text
R channel : 40 bits
G channel : 40 bits
B channel : 40 bits
Reserved  : 8 bits
Total     : 128 bits
```

---

### 10.3 Mean Calculation

각 color channel마다 4x4 block의 평균값을 계산한다.

```text
sum = pixel0 + pixel1 + ... + pixel15
mean = round(sum / 16)
```

RTL-friendly 계산식은 다음과 같다.

```text
mean = (sum + 8) >> 4
```

`sum`은 16개의 8-bit pixel 합이므로 최대값은 다음과 같다.

```text
255 x 16 = 4080
```

따라서 `sum`은 최소 12-bit 이상으로 선언해야 한다.

---

### 10.4 Residual Calculation

각 pixel에 대해 mean과의 차이를 계산한다.

```text
diff = pixel - mean
```

`diff`는 signed 값으로 계산한다.

Residual은 2-bit index로 저장한다.

|        diff range | residual index | reconstructed delta |
| ----------------: | -------------: | ------------------: |
|      `diff < -16` |        `2'b00` |               `-24` |
| `-16 <= diff < 0` |        `2'b01` |                `-8` |
|  `0 <= diff < 16` |        `2'b10` |                `+8` |
|      `16 <= diff` |        `2'b11` |               `+24` |

Residual encoding은 C model과 RTL에서 반드시 동일해야 한다.

---

### 10.5 Compressed Block Format

128-bit compressed block format은 다음과 같다.

```text
compressed_block[127:120] : reserved

compressed_block[119:112] : r_mean
compressed_block[111:80]  : r_residual[15:0]

compressed_block[79:72]   : g_mean
compressed_block[71:40]   : g_residual[15:0]

compressed_block[39:32]   : b_mean
compressed_block[31:0]    : b_residual[15:0]
```

각 residual entry는 2-bit이다.

Residual index 순서는 다음과 같이 정의한다.

```text
residual[1:0]    = pixel 0
residual[3:2]    = pixel 1
residual[5:4]    = pixel 2
...
residual[31:30]  = pixel 15
```

4x4 block 내부 pixel index는 다음과 같다.

```text
pixel_index = pixel_in_block_y * 4 + pixel_in_block_x
```

---

## 11. Decompression Algorithm

Previous frame compressed block data를 이용하여 previous pixel approximation을 생성한다.

각 pixel의 reconstructed value는 다음과 같다.

```text
prev_recon_pixel = mean + reconstructed_delta
```

이후 0~255 범위로 saturation한다.

```text
prev_recon_pixel = clamp(prev_recon_pixel, 0, 255)
```

---

## 12. Compensation Algorithm

Normal frame에서 `i_odc_en == 1`이면 compensation을 수행한다.

각 color channel에 대해 다음 계산을 수행한다.

```text
diff = current_pixel - prev_recon_pixel
comp_pixel = current_pixel + (diff >>> ODC_GAIN_SHIFT)
comp_pixel = clamp(comp_pixel, 0, 255)
```

`ODC_GAIN_SHIFT = 2`이면 다음과 같다.

```text
comp_pixel = current_pixel + diff / 4
```

### 12.1 Saturation Rule

Compensation 결과가 0보다 작으면 0으로 saturation한다.

```text
if comp_pixel < 0:
    comp_pixel = 0
```

Compensation 결과가 255보다 크면 255로 saturation한다.

```text
if comp_pixel > 255:
    comp_pixel = 255
```

---

## 13. Memory Architecture

### 13.1 Compressed Frame Memory

Compressed frame memory는 4x4 block 단위로 저장한다.

```text
memory depth = TOTAL_BLOCKS
memory width = 128 bits
```

예를 들어 `IMG_WIDTH = 32`, `IMG_HEIGHT = 32`이면 다음과 같다.

```text
BLOCKS_PER_LINE = 32 / 4 = 8
BLOCK_LINES     = 32 / 4 = 8
TOTAL_BLOCKS    = 8 x 8 = 64
```

따라서 compressed frame memory는 다음 크기를 가진다.

```text
64 entries x 128 bits
```

---

### 13.2 Single-Port SRAM Rule

Single-port SRAM은 한 cycle에 read 또는 write 중 하나만 수행한다.

Memory access priority는 다음과 같다.

```text
1순위: previous frame compressed block read
2순위: current frame compressed block write
```

Memory access rule은 다음과 같다.

1. Previous frame compressed block read는 current block compensation 전에 수행한다.
2. Current frame compressed block write는 해당 block의 previous data read가 끝난 후 수행한다.
3. Read와 write는 같은 cycle에 동시에 발생하지 않는다.
4. Read와 write conflict가 발생하면 read를 우선한다.
5. Current frame compressed data는 previous frame data를 overwrite한다.

---

### 13.3 Current Block Buffer

Compression을 위해 current 4x4 block pixel을 임시 저장해야 한다.

Current block buffer는 다음 정보를 저장한다.

```text
4 x 4 x RGB888
```

즉, block 하나당 필요한 buffer 크기는 다음과 같다.

```text
16 pixels x 24 bits = 384 bits
```

구현 방식은 μArchitecture 단계에서 결정한다.

초기 구현에서는 다음 중 하나를 사용할 수 있다.

1. 4-line buffer
2. block buffer array
3. line memory + block assembly logic

---

## 14. FSM

Top-level FSM은 다음 state를 가진다.

```text
IDLE
WAIT_FRAME
FIRST_FRAME
NORMAL_FRAME
FRAME_END
```

### 14.1 IDLE

`reset_n == 0` 이후 초기 상태이다.

동작:

* Internal counter clear
* Memory control signal clear
* First frame flag set
* Output valid clear

---

### 14.2 WAIT_FRAME

Frame start를 기다리는 상태이다.

동작:

* `i_vsync`를 이용하여 frame start 감지
* Frame start 감지 후 first frame 여부 확인
* First frame이면 `FIRST_FRAME`으로 이동
* First frame이 아니면 `NORMAL_FRAME`으로 이동

---

### 14.3 FIRST_FRAME

첫 번째 frame을 처리하는 상태이다.

동작:

* Compensation disable
* Input pixel bypass
* Current frame compression 수행
* SRAM write 수행
* Frame end 감지 시 first frame flag clear
* `FRAME_END`로 이동

---

### 14.4 NORMAL_FRAME

두 번째 frame 이후를 처리하는 상태이다.

동작:

* Previous frame compressed block read
* Decompression 수행
* Compensation 수행
* Current frame compression 수행
* Current compressed block write
* Frame end 감지 시 `FRAME_END`로 이동

---

### 14.5 FRAME_END

Frame 종료 처리 상태이다.

동작:

* Pixel counter clear
* Line counter clear
* Block counter clear
* 다음 frame 준비
* `WAIT_FRAME`으로 이동

---

## 15. Timing and Latency Rule

ODC 내부에는 다음 pipeline delay가 존재할 수 있다.

* SRAM read latency
* Decompression latency
* Compensation latency
* Compression latency
* Output sync delay

정확한 latency cycle 수는 μArchitecture 단계에서 정의한다.

Spec 단계에서는 다음 rule을 따른다.

```text
o_vsync, o_hsync, o_de는 o_rdata, o_gdata, o_bdata와 동일한 latency로 정렬되어야 한다.
```

Verification에서는 RTL output latency를 고려하여 C model output과 비교한다.

---

## 16. C Reference Model Requirement

C model은 RTL과 동일한 algorithm을 사용해야 한다.

C model에서 구현해야 하는 기능은 다음과 같다.

1. Input image stream parsing
2. First frame detection
3. 4x4 block compression
4. 4x4 block decompression
5. Previous frame compressed memory model
6. Compensation calculation
7. Saturation
8. Bypass mode
9. Golden output image 생성

C model과 RTL은 다음 항목이 반드시 동일해야 한다.

* Mean calculation
* Residual encoding
* Residual decoding
* Compressed block bit format
* Compensation equation
* Saturation rule
* First frame handling
* Bypass handling

---

## 17. Verification Plan

RTL verification은 C model golden output과 RTL output을 비교한다.

### 17.1 Testbench Flow

Testbench flow는 다음과 같다.

1. Input image file을 읽는다.
2. C model을 실행하여 golden output을 생성한다.
3. 동일한 input image stream을 RTL에 입력한다.
4. RTL output stream을 capture한다.
5. RTL output latency를 보정한다.
6. `o_de == 1`인 pixel만 비교한다.
7. Mismatch 발생 시 error log를 출력한다.

---

### 17.2 Compare Rule

비교 기준은 다음과 같다.

```text
compare only when o_de == 1
```

비교 대상은 다음과 같다.

```text
C model golden R/G/B output
RTL o_rdata/o_gdata/o_bdata
```

Mismatch log에는 다음 정보를 포함한다.

```text
frame index
line index
pixel index
color channel
expected value
actual value
```

예시:

```text
MISMATCH frame=2 line=10 pixel=7 channel=R expected=8'h45 actual=8'h46
```

---

## 18. Test Scenario

초기 검증에서는 다음 test를 수행한다.

### Test 1: First Frame Only

목적:

* First frame bypass 확인
* Compression SRAM write 확인

예상 결과:

```text
output pixel == input pixel
```

---

### Test 2: Same Frame Repeated

목적:

* Previous frame과 current frame이 동일할 때 동작 확인

예상 결과:

```text
diff는 작아야 한다.
compensation 결과는 current pixel과 유사해야 한다.
```

---

### Test 3: Brightness Increased Frame

목적:

* Current frame이 previous frame보다 밝아졌을 때 compensation 확인

예상 결과:

```text
comp_pixel >= current_pixel
```

단, saturation으로 인해 255를 넘지 않아야 한다.

---

### Test 4: Brightness Decreased Frame

목적:

* Current frame이 previous frame보다 어두워졌을 때 compensation 확인

예상 결과:

```text
comp_pixel <= current_pixel
```

단, saturation으로 인해 0보다 작아지지 않아야 한다.

---

### Test 5: ODC Bypass

조건:

```text
i_odc_en = 0
```

예상 결과:

```text
output pixel == input pixel
```

SRAM update는 계속 수행되어야 한다.

---

## 19. Implementation Notes

### 19.1 Signed Calculation

다음 계산은 signed로 처리해야 한다.

```text
diff = current_pixel - prev_recon_pixel
```

`current_pixel`과 `prev_recon_pixel`은 8-bit unsigned이지만, diff는 음수가 될 수 있으므로 signed bit width를 사용해야 한다.

권장 bit width:

```text
signed [9:0] diff
signed [10:0] comp_temp
```

---

### 19.2 Saturation Function

RTL에서는 saturation function을 만들어 사용하는 것을 권장한다.

동작은 다음과 같다.

```text
if value < 0:
    result = 0
else if value > 255:
    result = 255
else:
    result = value[7:0]
```

---

### 19.3 Compression Sum Width

4x4 block mean 계산 시 sum width는 최소 12-bit 이상이어야 한다.

```text
max sum = 255 x 16 = 4080
```

따라서 다음과 같이 선언할 수 있다.

```systemverilog
logic [11:0] r_sum;
logic [11:0] g_sum;
logic [11:0] b_sum;
```

---

## 20. Final Design Requirement Summary

ODC RTL은 다음 요구사항을 만족해야 한다.

1. RGB888 pixel stream을 입력받는다.
2. First frame에서는 compensation 없이 bypass한다.
3. First frame도 compression하여 SRAM에 저장한다.
4. Second frame부터 previous compressed data를 read한다.
5. Previous compressed data를 decompress한다.
6. Current pixel과 previous reconstructed pixel의 diff를 계산한다.
7. Compensation pixel을 생성한다.
8. Compensation 결과는 0~255로 saturation한다.
9. Current frame의 4x4 block을 compression한다.
10. Current compressed block을 SRAM에 overwrite한다.
11. Single-port SRAM read/write conflict를 방지한다.
12. `i_odc_en == 0`이면 output은 bypass한다.
13. Bypass 상태에서도 SRAM update는 수행한다.
14. Output sync는 output data latency와 맞춰 delay한다.
15. C model과 RTL output은 pixel 단위로 비교 가능해야 한다.
