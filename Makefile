# Project Variables
TEST_MODULE ?= unet_ip
ifdef TOP
TOP_MODULE  = tb_$(TOP)
else
TOP_MODULE  = tb_$(TEST_MODULE)
endif
RTL_HOME    = ./$(TEST_MODULE)
TB_FILES    = $(RTL_HOME)/tb/$(TOP_MODULE).sv

RTL_FILES = $(RTL_HOME)/hdl/*.sv

# QuestaSim commands
VSIM            = vsim
VSIM_FLAGS      = -64 -voptargs="+acc"
ifdef GUI
VSIM_FLAGS		+=
else
VSIM_FLAGS		+= -c
endif

ifdef USE_DSP
VLOG_FLAGS      = +define+USE_DSP
else
VLOG_FLAGS      =
endif

VLOG            = vlog $(VLOG_FLAGS) \
					-timescale "1ns/1ps" \
					-suppress 8303 \
					-reportprogress 300 \
					-64 \
					-incr \
					-mfcu \
					-sv 

VOPT            = vopt
VOPT_FLAGS      = +acc

VLIB            = vlib work

## Compile RTL with Questasim
all:build run

.PHONY: run
run: build
	$(VSIM) $(MODE) $(VSIM_FLAGS) vopt_tb \
	-suppress 8303 \
	-do "set TB_NAME $(TOP_MODULE); do sim.do"

.PHONY: build
build: compile opt

.PHONY: opt
opt: compile
	$(VOPT) $(VOPT_FLAGS) -o vopt_tb $(TOP_MODULE) -work work 

.PHONY: vlib
vlib: 
	$(VLIB)

.PHONY: compile
compile: vlib
		$(VLOG) \
		$(RTL_FILES) \
		$(TB_FILES)
		
	
.PHONY: clean
## Remove all compiled RTL
clean:
	$(RM) -r work 
	$(RM) vsim_stacktrace.vstf
	$(RM) vsim.wlf
	$(RM) transcript

