CC := gcc
CFLAGS := -std=c11 -Wall -Wextra -O2

TARGET := odc_model
SOURCES := main.c odc_model.c
HEADERS := odc_model.h
DPI_TARGET := libodc_dpi.so
DPI_SOURCES := odc_dpi.c odc_model.c
DPI_HEADERS := odc_dpi.h odc_model.h

.PHONY: all dpi test run clean

all: $(TARGET)

$(TARGET): $(SOURCES) $(HEADERS)
	$(CC) $(CFLAGS) $(SOURCES) -o $(TARGET)

dpi: $(DPI_TARGET)

$(DPI_TARGET): $(DPI_SOURCES) $(DPI_HEADERS)
	$(CC) $(CFLAGS) -fPIC -shared $(DPI_SOURCES) -o $(DPI_TARGET)

test: $(TARGET)
	./$(TARGET) --self-test

run: $(TARGET)
	cd .. && ./c_model/$(TARGET) --ref-sequence 1 ref/golden.ppm

clean:
	rm -f $(TARGET) $(DPI_TARGET)
