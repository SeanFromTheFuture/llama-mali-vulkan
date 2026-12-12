# llama.cpp Vulkan fix for Android / Mali (pre-Vulkan-1.2)

Working Vulkan + CPU build of [llama.cpp](https://github.com/ggml-org/llama.cpp) on a
Termux/Android phone with a **Mali-G57 MC2** (MediaTek MT6789 / Helio G99,
Android 15, Vulkan 1.1.177).

Stock llama.cpp segfaults at startup/load on this class of device. The patches here
make both the **CPU backend** and the **Vulkan GPU backend** work in one binary:

- GPU: `llama-cli -m model.gguf` (auto-offload, `n_gpu_layers` defaults to auto)
- GPU explicit: `llama-cli -m model.gguf -ngl 99`
- CPU fallback: `llama-cli -m model.gguf -ngl 0`

The same build also falls back to CPU automatically if no Vulkan device is found
or an op is unsupported.

## What was broken

On Mali + the Android platform Vulkan loader (`/system/lib64/libvulkan.so`), the
driver advertises Vulkan 1.2 features on a Vulkan 1.1 device and returns NULL for
several device-level entry points / queues. The backend then jumps through a NULL
pointer (`SIGSEGV`, `pc = 0`) or crashes inside the loader on the first
`vkQueueSubmit`.

The OpenCL backend is **not** a usable alternative: current `ggml-opencl` only
accepts Adreno/Intel GPUs and exits with "Unsupported GPU Family" on Mali.

This is the same crash chain as upstream PR
[#28593](https://github.com/ggml-org/llama.cpp/pull/28593) and issue
[#30920](https://github.com/ggml-org/llama.cpp/issues/30920).

## The five fixes (`patches/mali-vulkan-vk11-and-queue-fix.patch`)

| # | Root cause | Fix |
|---|------------|-----|
| 1 | `VULKAN_HPP_DEFAULT_DISPATCHER` only initialized against the `VkInstance`; spec-correct loaders return NULL for device functions from `vkGetInstanceProcAddr`. | Re-`init()` the dispatcher with the `VkDevice` after `createDevice()`. |
| 2 | `buffer_device_address` taken from the 1.2 feature bit, but `VK_KHR_buffer_device_address` not enabled on a pre-1.2 driver. | Enable the KHR extension when `apiVersion < 1.2`. |
| 3 | Same gap for `VK_KHR_timeline_semaphore` (used unconditionally). | Enable it when `apiVersion < 1.2`. |
| 4 | `VK_KHR_16bit_storage` requested unconditionally; core since 1.1 and some drivers stop listing it. | Only request it when `apiVersion < 1.1`. |
| 5 | Mali reports `VK_KHR_internally_synchronized_queues` but `vkGetDeviceQueue2()` returns a NULL `VkQueue`; `vkQueueSubmit(NULL, ...)` crashes in the loader. | Force internally-synchronized queues off and fall back to Vulkan 1.0 `getQueue()` if `getQueue2()` yields NULL. |

## Build

Prerequisites (Termux):

```bash
pkg install cmake ninja clang make git vulkan-headers shaderc vulkan-loader-android
```

Then:

```bash
git clone https://github.com/ggml-org/llama.cpp
cd llama.cpp
git apply /path/to/patches/mali-vulkan-vk11-and-queue-fix.patch
cmake -S . -B build-vulkan \
  -DCMAKE_BUILD_TYPE=Release \
  -DGGML_VULKAN=ON -DGGML_OPENCL=OFF -DGGML_CPU=ON -DGGML_NATIVE=ON \
  -DGGML_BACKEND_DL=OFF \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON
cmake --build build-vulkan --target llama-cli llama-server llama-bench llama-completion -j3
```

Or use `scripts/build-llama-vulkan.sh` (set `LLAMA_DIR` if the clone is not `~/llama.cpp`).

## Install / use

`scripts/install.sh` copies the binaries and shared libraries into
`~/llama-gpu/bin` (kept together so the bundled libs are always used instead of an
older `/usr/lib` llama-cpp package), sets `RPATH=$ORIGIN` with `patchelf`, and adds
wrapper scripts to `~/bin`:

```bash
scripts/install.sh
llama-cli --list-devices          # Vulkan0: Mali-G57 MC2
llama-cli -m model.gguf           # GPU (auto)
llama-cli -m model.gguf -ngl 0    # CPU only
llama-server -m model.gguf --port 8080
```

> **Important:** do not put an older `llama-bin` build on `LD_LIBRARY_PATH`. Mixed
> `libggml*` versions cause the Android "Pointer tag ... was truncated" abort or a
> silent CPU-only fallback. The bundled libs are found through `RPATH`, so
> `LD_LIBRARY_PATH` is not needed.

## Verified on

| Item | Value |
|------|-------|
| Device | Infinix X6880 (MediaTek MT6789, Helio G99) |
| GPU | Mali-G57 MC2, Vulkan 1.1.177 (driver r32p1) |
| OS | Android 15, Termux (bionic), Clang 21.1.8 |
| llama.cpp | master `4783b1145` |
| GPU detection | `Vulkan0: Mali-G57 MC2 (7651 MiB)` |
| Model | Qwen2.5-Coder-1.5B-Instruct Q4_K_M |
| GPU `-ngl 99` | ~2.0 t/s prompt, ~3.5 t/s generate (first run, includes pipeline compile) |
| CPU | functional; benchmark in a *foreground* Termux session (Android throttles background processes to a crawl) |

## Notes

- The first GPU load is slow (~10 s) because the Mali driver compiles pipelines.
- Mali-G57 has no matrix cores and no integer-dot, so speedups are real but modest;
  a Snapdragon/Adreno device will be much faster.
- If a future `git pull` rewrites the patched regions, re-apply the patch manually.
