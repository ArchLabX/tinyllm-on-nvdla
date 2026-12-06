# Compile run.c for the ARM64 Buildroot guest in the NVDLA virtual platform.
#
# Targets:
#   make             Compile build/run
#   make submodules  Get or update the NVDLA submodules
#   make models      Download the model and the tokenizer into models/
#   make clean       Remove the build folder
#
# On an ARM64 computer, use: make CC=gcc
# If the compiler cannot find drm.h, use: make EXTRA_CFLAGS=-I/usr/include/libdrm

# Compiler for the ARM64 guest
CC := aarch64-linux-gnu-gcc

# Submodule paths
NVDLA_SW := external/nvdla-sw
NVDLA_VP := external/nvdla-vp

# NVDLA header folders in the nvdla-sw submodule
KMD_INC := $(NVDLA_SW)/kmd/port/linux/include
FW_INC  := $(NVDLA_SW)/kmd/firmware/include
NV_INC := $(NVDLA_SW)/kmd/include

# -static is necessary: the guest has a different C library from the host.
CFLAGS       := -O2 -Wall -static -I$(KMD_INC) -I$(FW_INC) -I$(NV_INC)
EXTRA_CFLAGS ?=
LDFLAGS      := -lm

SRC := src/run.c
BIN := build/run

# Model files
MODEL_DIR     := models
MODEL_URL     := https://huggingface.co/karpathy/tinyllamas/resolve/main/stories15M.bin
TOKENIZER_URL := https://github.com/karpathy/llama2.c/raw/master/tokenizer.bin

.PHONY: all submodules check-submodules models clean

all: $(BIN)

$(BIN): $(SRC) | check-submodules
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) $(EXTRA_CFLAGS) -o $@ $< $(LDFLAGS)

# Stop with a clear message if the submodules are missing.
check-submodules:
	@test -f $(KMD_INC)/nvdla_ioctl.h || { \
		echo "Error: $(KMD_INC)/nvdla_ioctl.h is missing."; \
		echo "Run 'make submodules' first."; \
		exit 1; }
	@test -f $(FW_INC)/dla_interface.h || { \
		echo "Error: $(FW_INC)/dla_interface.h is missing."; \
		echo "Run 'make submodules' first."; \
		exit 1; }

# Get only the first level of submodules. Do not add --recursive:
# the nested QEMU submodules in nvdla-vp use git:// servers that are not available.
submodules:
	git submodule update --init

models: $(MODEL_DIR)/stories15M.bin $(MODEL_DIR)/tokenizer.bin

$(MODEL_DIR)/stories15M.bin:
	@mkdir -p $(MODEL_DIR)
	wget -O $@ $(MODEL_URL)

$(MODEL_DIR)/tokenizer.bin:
	@mkdir -p $(MODEL_DIR)
	wget -O $@ $(TOKENIZER_URL)

clean:
	rm -rf build