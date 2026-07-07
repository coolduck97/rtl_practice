IVERILOG := iverilog
VVP := vvp
BUILD := build
SMOKE_TOP := odc_top_smoke_tb
CONTINUOUS_TOP := odc_top_continuous_tb

.PHONY: all run smoke continuous clean

all: run

run: smoke continuous

smoke:
	mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -s $(SMOKE_TOP) -f filelist.f -o $(BUILD)/$(SMOKE_TOP)
	$(VVP) $(BUILD)/$(SMOKE_TOP)

continuous:
	mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -s $(CONTINUOUS_TOP) -f filelist.f -o $(BUILD)/$(CONTINUOUS_TOP)
	$(VVP) $(BUILD)/$(CONTINUOUS_TOP)

clean:
	rm -rf $(BUILD)
