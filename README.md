# tinylm-on-nvdla

This project runs a small Llama-2 language model (Karpathy's `stories15M`) on the NVIDIA Deep Learning Accelerator (NVDLA). The model runs in the NVDLA virtual platform, which is a simulator. The code is based on Karpathy's `run.c` from [llama2.c](https://github.com/karpathy/llama2.c).

The program sends the matrix multiplications of the model to NVDLA. The CPU of the simulated system does all other operations.

## How the program uses NVDLA

- Each matrix-vector multiplication with `n <= 8192` and `d <= 8192` runs on NVDLA as a 1x1 convolution. The convolution core (CONV) does the multiplication. The single data processor (SDP) writes the result to memory.
- NVDLA uses FP16 data. The program changes the inputs from FP32 to FP16 before each operation. It changes the outputs from FP16 back to FP32 after each operation.
- The program packs the weights into the NVDLA weight format one time only. It then keeps the packed weights in a cache for the subsequent tokens.
- The classifier layer has `d = 32000`. This is more than the NVDLA limit of 8192 channels, so this layer runs on the CPU.
- The CPU also does RMSNorm, RoPE, attention, softmax, SwiGLU and sampling.

## Repository structure

```
tinylm-on-nvdla/
├── README.md
├── Makefile
├── .gitignore
├── src/
│   └── run.c            Inference program with NVDLA offload
├── external/
│   ├── nvdla-vp/        Submodule: NVDLA virtual platform (simulator)
│   └── nvdla-sw/        Submodule: NVDLA software (kernel driver headers)
├── models/              Model and tokenizer files (not in Git)
└── build/               Compiled program (not in Git)
```

The two NVDLA repositories are Git submodules. Git keeps only their URLs and one specific commit of each. Git does not keep copies of their files in this repository.

| Submodule | Use in this project |
|---|---|
| `external/nvdla-sw` | Supplies `nvdla_ioctl.h` and `dla_interface.h` for the compilation of `run.c`. |
| `external/nvdla-vp` | Records the simulator version. The `nvdla/vp` Docker image contains a prebuilt copy of this simulator. |

## Prerequisites

You must have these items on your computer:

- Git
- Docker
- GNU Make
- An ARM64 cross-compiler (`aarch64-linux-gnu-gcc`)

To find out if the cross-compiler is installed, use this command:

```bash
aarch64-linux-gnu-gcc --version
```

To install it, use the command for your system:

| System | Command |
|---|---|
| Ubuntu or Debian | `sudo apt install gcc-aarch64-linux-gnu` |
| Fedora | `sudo dnf install gcc-aarch64-linux-gnu sysroot-aarch64-fc*-glibc` |
| Arch | `sudo pacman -S aarch64-linux-gnu-gcc` |

**Note:** If your computer has an ARM64 processor, you do not need a cross-compiler. Use `make CC=gcc` in the build step. To find your processor type, use `uname -m`.

## Procedure

### 1. Clone the repository

Clone the repository together with its submodules:

```bash
git clone --recurse-submodules https://github.com/ArchLabX/tinylm-on-nvdla.git
cd tinylm-on-nvdla
```

If you cloned without `--recurse-submodules`, get the submodules with this command:

```bash
make submodules
```

### 2. Compile the program

```bash
make
```

The result is the static ARM64 binary `build/run`.

If the compiler cannot find `drm.h`, install `libdrm-dev` and compile again with the libdrm headers:

```bash
sudo apt install libdrm-dev
make EXTRA_CFLAGS=-I/usr/include/libdrm
```

### 3. Download the model and the tokenizer

```bash
make models
```

This command downloads `stories15M.bin` (approximately 60 MB) and `tokenizer.bin` into `models/`.

### 4. Start the simulator

Start the `nvdla/vp` Docker container from the repository root. This command makes the repository available in the container at `/usr/local/nvdla/host`:

```bash
sudo docker run -it --rm \
    -v "$(pwd)":/usr/local/nvdla/host \
    -w /usr/local/nvdla \
    nvdla/vp /bin/bash
```

In the container, start the virtual platform:

```bash
export SC_SIGNAL_WRITE_CHECK=DISABLE
aarch64_toplevel -c aarch64_nvdla.lua
```

Wait until the Linux guest shows the login prompt. Then log in with these values:

- User name: `root`
- Password: `nvdla`

### 5. Load the NVDLA driver in the guest

In the guest, mount the shared folder and load the kernel modules:

```bash
mount -t 9p -o trans=virtio r /mnt
insmod /mnt/drm.ko
insmod /mnt/opendla_1.ko
dmesg -n 3
```

The command `dmesg -n 3` stops most kernel messages on the console.

### 6. Run the model

```bash
cd /mnt/host/models
../build/run stories15M.bin -t 0 -n 4 -i "Once"
```

The program reads `tokenizer.bin` from the current folder. At the end, the program shows the number of tokens per second.

The option `-t 0` makes the output deterministic. Thus, you get the same output each time.

The simulator is very slow. Start with a small number of steps (`-n 4`). Then increase the number when the output is correct.

## Expected output

The command in step 6 gives this text:

```
Once upon a time
```

After the text, the program shows the speed, for example `achieved tok/s: ...`. The speed changes with the host computer, so it is not part of the expected output.

If your output is different, make sure that you used `-t 0`, the `stories15M.bin` model and the `tokenizer.bin` file from `make models`.

## Command options

| Option | Description | Default |
|---|---|---|
| `-t <float>` | Temperature. The value `0.0` gives deterministic output. | `1.0` |
| `-p <float>` | Top-p value for nucleus sampling | `0.9` |
| `-s <int>` | Random seed | Current time |
| `-n <int>` | Number of steps. The value `0` uses the maximum sequence length. | `256` |
| `-i <string>` | Input prompt | None |
| `-z <string>` | Path to a different tokenizer file | `tokenizer.bin` |
| `-m <string>` | Mode: `generate` or `chat` | `generate` |
| `-y <string>` | System prompt for chat mode | None |

## Test functions

`src/run.c` contains two test functions. The program does not call them at this time.

- `check(n, d)` compares one NVDLA matrix multiplication with a CPU reference. It shows the maximum error.
- `layout_probe(n, d)` shows which weight goes to which output position. Use it to find errors in the weight packing. Keep `d * n <= 2048`, so that the FP16 values stay exact.

To use a test function, call it at the start of `main()`, after the buffer allocation.

## Known limitations

- FP16 has less precision than FP32. Thus, the output can be different from the CPU-only `run.c`.
- `float_to_fp16()` rounds toward zero. It changes very small values (FP16 subnormals) to zero.
- The weight cache has space for 256 weight matrices. This is sufficient for `stories15M`, but not for much larger models.
- At the end of `main()`, the cleanup code gives the DMA-BUF file descriptor to `DRM_IOCTL_NVDLA_GEM_DESTROY`. That command expects the GEM handle. To correct this, keep the GEM handle in `struct nvdla_buf` as a separate field.

## Update the submodules

To move a submodule to a newer commit, use these commands:

```bash
cd external/nvdla-sw
git fetch
git checkout <commit-id>
cd ../..
git add external/nvdla-sw
git commit -m "Update nvdla-sw submodule"
```

Do the same steps for `external/nvdla-vp`.

## Acknowledgements

- [karpathy/llama2.c](https://github.com/karpathy/llama2.c) for `run.c`, the model and the tokenizer
- [nvdla/vp](https://github.com/nvdla/vp) for the virtual platform
- [nvdla/sw](https://github.com/nvdla/sw) for the kernel driver and its headers