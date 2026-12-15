# Results

> **The speed numbers are measured. The quality numbers are not.** One benchmark arm ran and it does not support a
> quality conclusion either way; see *Benchmark* below. Nothing from any other build is used.

## The build measured

| | |
|---|---|
| weights | `AtomicChat/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF`, variant `IQ1_M`, revision `9df213dbcf6b91e1c13728096700044dd9bf549a` (all downloaded files matched its `SHA256SUMS`) |
| engine | llama.cpp `4b6414fa9998281026348a5c3fd5410dd025c09f` (build 13298), aarch64/CUDA, GB10 |
| machine | one NVIDIA DGX Spark (GB10), 119.7 GiB of unified memory |
| settings | speed tests as `serve.sh` without `--no-op-offload`: `-ngl 99 -ncmoe 8 -c 65536 -np 8 -t 10 -fa on -fit off --jinja --cache-ram 0 --load-mode mmap --no-warmup`, vision projector loaded, cores 5-9 and 15-19. The benchmark added `--no-op-offload -c 262144 -np 4`, which is what real documents needed. |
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

## Prefill on real documents, and the stall

The synthetic prefill table above is optimistic. In the configuration that ran real documents (`--no-op-offload`),
prefill was **about 65-85 tok/s**: a 10k-token prompt takes about 2 minutes before the first word, and a 61k-token
prompt took 12 minutes.

**One long prompt freezes everyone else.** While a slot reads a long prompt or encodes an image, the other streams
drop to about 0.1 tok/s and then return to about 7.85 tok/s each. Some replies ran past 24k-32k tokens at about
8.4 tok/s per slot even at low reasoning effort, which is past a 60-minute harness timeout; three were cancelled at
exactly 60 minutes and resent.

## Benchmark

SeesaBench, effort `low`, with images: a **partial arm, n = 15 of 36**. The 36-task subset was fixed before any result
was seen; it did not fit the box window and 15 finished. The default-effort arm was not run.

**Baseline:** the public Qwen4 build with images, same box, same suite, **on the same 15 tasks only**.

| Same 15 tasks | 1214 IQ1_M | Qwen4 |
|---|---|---|
| Mean score | 0.917 | 0.967 |
| Pass rate | 0.800 | 0.867 |
| Without `hd-long-contract` (n = 14), mean | 0.982 | 0.965 |

Paired difference on the 15: **-0.049, 95% range -0.202 to +0.055**. 1214 was better on 1 task, worse on 2.

**Do not quote this as a result.** The 0 on `hd-long-contract` is a configuration artefact, not the model: with page
images the prompt was 61,094 tokens in a 65,536-token slot, so the reply was cut with no answer. The finished set leans
easy and short because long generations had not finished. n is small, and most of these tasks score 1.0 for both
models, so the arm cannot separate them. Median latency was 583 s against Qwen4's about 80 s on the same box.

## Against the alternatives

| | decode, 1 stream | decode, aggregate |
|---|---|---|
| This build, one Spark | 13.7 tok/s | 42.7 at 8 |
| Public Qwen4 build, one Spark | 94 code / 79 prose | 335 / 288 at 8 |
| A four-Spark native-precision 1214 recipe (published figures) | 92.1 | 299 at 16 |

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
- **The op-offload fix is not isolated.** The restart that made real documents work changed `-ncmoe` and
  `--no-op-offload` at once, so we cannot say which one mattered. Testing op-offload on at `-ncmoe 8` and 16 with real
  documents is the cheapest next check.
- **It is too slow for interactive multi-user use.** About 14 tok/s for one user, about 43 across 8, and one long
  prompt stalls every other stream. The honest claim is that 1214 *runs* on one Spark, not that it runs well.

## Cutting experts: tried, and it does not work

We cut 64 of the 384 experts per layer (chosen on six domains, REAP-style) to get the whole model onto the GPU. It
fits - 94.3 GiB of weights, all 41 layers resident, about 17 GiB spare - and it is faster: **20.4 / 53.5 / 71.4
tok/s** prose at 1 / 4 / 8 streams against 15.2 / 33.0 / 43.9 for the 384 build with `-ncmoe 8`.

**It fails on quality.** On the same 15 SeesaBench tasks with matching prompts:

| Same 15 tasks | 320 cut | 384 build | Qwen4 |
|---|---|---|---|
| Mean score | **0.728** | 0.917 | 0.967 |
| Pass rate | 0.667 | 0.800 | 0.867 |

The losses are replies that do not stop: three tasks ran to the 32,000-token cap with no answer where the 384 build
answered in 3-6k tokens, and one produced wrong arithmetic after 25,781 tokens. Paired against Qwen4 the difference
is -0.239 (95% -0.488 to -0.029).

**Do not cut experts on this build.** Our routing statistics looked fine for the cut - KL 0.040 on held-out English -
and did not predict any of this: that metric is next-token error on short text at full precision, and it covers
neither long generation nor a cut stacked on a 1.75-bit quantisation. If you want to try a cut, measure it on a
higher-precision build first, so cut damage can be told apart from quantisation damage.

DSpark drafting does fit beside the all-GPU cut (104.9 GiB with the drafter, no paging) and helps one stream - 1.4x
prose, 1.9x code, 1.3x chat - but is slower than no drafting at 4 and 8 streams, and it cannot fix quality, because
the target model still decides every token.

## Not done

| | |
|---|---|
| a full 36-task arm, and the default-effort arm | not run |
| exactness checks (drafted against plain, concurrent against alone, vision on against off) | not run |
| DSpark draft-model decoding | not run - this is the untested speed lever |
| a second box's worth of context (`-c` above 65,536) | not run |
