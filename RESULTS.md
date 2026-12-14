# Results

> **The speed numbers are measured. The quality numbers are not.** Every cell marked _pending_ is waiting on a
> measurement of this exact build, and nothing from any other build is used.

## The build measured

| | |
|---|---|
| weights | `AtomicChat/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF`, variant `IQ1_M`, revision `9df213dbcf6b91e1c13728096700044dd9bf549a` (all downloaded files matched its `SHA256SUMS`) |
| engine | llama.cpp `4b6414fa9998281026348a5c3fd5410dd025c09f` (build 13298), aarch64/CUDA, GB10 |
| machine | one NVIDIA DGX Spark (GB10), 119.7 GiB of unified memory |
| settings | as `serve.sh`: `-ngl 99 -ncmoe 8 -c 65536 -np 8 -t 10 -fa on -fit off --jinja --cache-ram 0 --load-mode mmap --no-warmup`, vision projector loaded, cores 5-9 and 15-19 |
| not in this configuration | DSpark draft-model decoding; quality measurement; separate thinking-mode measurement |

## Speed

**Decode**, aggregate generated tokens per second, raw prose completion, 8 slots.

| streams | 1 | 4 | 8 |
|---|---|---|---|
| `-ncmoe 8` (the default) | 13.7 | 33.0 | 42.7 |
| `-ncmoe 16` | 11.0 | 25.2 | 30.9 |
| `-ncmoe 16`, code prompts | 11.1 | 22.9 | 28.5 |

**Prefill**, tokens per second, synthetic prompts — **optimistic, see the caveat below**.

| prompt | 1 stream | 8 streams |
|---|---|---|
| 4k tokens, `-ncmoe 8` | 498 | 452 |
| 4k tokens, `-ncmoe 16` | 484 | 446 |
| 1.5k tokens, `-ncmoe 16` | 427 | 373 |

**KV per user** (`llama-fit-params`, the same at 1 or 8 users): **430 MiB at 128k, 830 MiB at 256k.** KV and SWA at 8k
context: 45 MiB.

**Load:** 6–8 minutes. At `-ncmoe 16` the first load took 384 s.

**First request:** "What is the capital of France?" → "Paris". That cold request ran at 4.9 tok/s over two tokens, which
is **not a measurement**; three warm single-stream checks of 64–128 tokens ran at 7.6–10.2 tok/s.

## The `-ncmoe` sweep

`-ncmoe` is the number of layers whose experts stay mmapped on the CPU. All 41 layers are otherwise on the GPU.

| `-ncmoe` | GPU weights | decode 1 / 4 / 8 | RAM available | verdict |
|---|---|---|---|---|
| 16 | 70.6 GiB | 11.0 / 25.2 / 30.9 | 40 GiB | works |
| **8** | ~91 GiB | **13.7 / 33.0 / 42.7** | 18 GiB | works on these tests — the default |
| 4 | 102.3 GiB | 14.9 / 35.1 / 46.2 | 6 GiB | **unusable on real prompts** |
| 0 | 112.1 GiB | — | — | cannot fit: 112.1 GiB of weights plus KV, compute buffers and the OS on a 119.7 GiB box |

Decode is limited by **CPU compute on the offloaded expert layers, not by NVMe**: speed rises as layers move to the
GPU, and NVMe reads stayed at 50–175 MB/s throughout.

## Caveats

- **Prefill is optimistic.** At `-ncmoe 4` the synthetic speed tests looked best and then real documents collapsed:
  0 of 36 benchmark tasks in 11 minutes, prompts 630 s into prefill, one thread pinned at 100%, NVMe at ~560 MB/s and
  about 8,500 major faults per 10 s. The likely cause is llama.cpp's op-offload copying whole mmapped expert tensors
  to the GPU during prefill, where they no longer fit in page cache. A fix is under test; until it is proven, treat
  the prefill table as a ceiling, not a promise.
- **Engram is a lookup, so leaving it on NVMe is the point.** `per_layer_token_embd.weight` is 105,471 MiB and is
  lazy-read; only the rows a token touches are read.
- **Upstream moves.** The weights repository has changed its variants and retired the IQ1_M link since these numbers
  were taken, which is why `versions.env` pins a revision rather than following `main`.

## Pending

| | |
|---|---|
| benchmark quality (SeesaBench, both thinking settings, with images) | _pending_ |
| decode and prefill with the op-offload fix | _pending_ |
| a second box's worth of context (`-c` above 65,536) | _pending_ |
