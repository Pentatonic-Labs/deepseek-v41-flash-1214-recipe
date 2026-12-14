# DeepSeek-V4.1-Flash-1214 on one DGX Spark

![Decode on one DGX Spark: 13.7 tok/s at one stream, 33.0 at four, 42.7 at eight](banner.png)

The Pentatonic Labs recipe for serving [DeepSeek-V4.1-Flash-1214](https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash-1214) — a 763-billion-parameter open model — on a single NVIDIA DGX Spark:

- **Weights:** a public low-bit build, [AtomicChat/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF](https://huggingface.co/AtomicChat/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF), variant **IQ1_M** (about 1.75 bits per weight on the backbone). We did not make it and **we have not measured its quality** — see *What this recipe is not*.
- **Upstream [llama.cpp](https://github.com/ggml-org/llama.cpp)**, pinned to one commit. No fork, no patches.
- **Most of the model does not need to be resident.** The 105 GB n-gram lookup table stays on NVMe and is read lazily, and the experts of 8 of the 41 layers stay mmapped on the CPU.
- Images work (the build's mmproj projector is loaded). There is **no draft-model decoding** in this configuration.

Measured numbers and how they were taken: [RESULTS.md](RESULTS.md).

## What you need

| | |
|---|---|
| machine | NVIDIA DGX Spark, or another GB10 box with about 120 GB of unified memory |
| disk | about 250 GB (231.5 GB of weights, 1 GB projector, the build) |
| software | Linux with the NVIDIA driver and CUDA (`nvcc`), git, cmake, a C/C++ compiler, curl, and the Hugging Face CLI (`pip install -U huggingface_hub`) |

## Quick start

```sh
git clone https://github.com/Pentatonic-Labs/deepseek-v41-flash-1214-recipe
cd deepseek-v41-flash-1214-recipe
./setup.sh      # builds llama.cpp at the pinned commit, downloads and checks the weights
./serve.sh      # http://127.0.0.1:8080/v1, model name dsv41-1214-iq1m
```

```sh
curl http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' -d '{
  "model": "dsv41-1214-iq1m",
  "messages": [{"role": "user", "content": "Explain MoE models in two sentences."}]
}'
```

Images go in as OpenAI `image_url` parts with a base64 `data:` URL.

The server listens on loopback only and has no authentication of its own here. Put an authenticating proxy in front of it before anything else can reach it.

## What serve.sh sets

| setting | value | change with |
|---|---|---|
| context per conversation | 65,536 tokens | `CONTEXT` |
| conversations decoded at once | 8 | `PARALLEL` |
| layers whose experts stay mmapped on the CPU | 8 | `NCMOE` |
| threads | 10 | `THREADS` |
| vision projector | on | `VISION=0` |
| CPU pinning | the GB10's Cortex-X925 cores (5-9, 15-19) | `CPUSET=` to run unpinned |
| model name clients send | `dsv41-1214-iq1m` | `NAME` |
| listen address | `127.0.0.1:8080` | `HOST`, `PORT` |

`--load-mode mmap` is not optional: llama.cpp's default (`auto`) chose `load_mode = none` on this GPU and read the whole model into RAM, which does not fit.

## What this recipe is not

- **Not a quality claim.** This is a low-bit build and we have no quality measurement of it. Nothing here should be read as DeepSeek-V4.1-Flash-1214's real quality.
- **Not our engine.** Pentatonic's TensorFold engine is not used here; this is upstream llama.cpp and somebody else's quantisation.
- **Not fast at prefill on real documents.** The prefill figures in RESULTS.md come from synthetic prompts and are optimistic. Push more layers onto the GPU and long real documents collapse — see the `-ncmoe` sweep.
- **Not a speed record.** It is a recipe that runs a 763B model on one 119 GB desktop box.
- **Not usable for interactive multi-user work as measured.** About 14 tok/s for one user, about 43 across eight, and
  one long prompt stalls the other streams. See [RESULTS.md](RESULTS.md) for what that costs on real documents.
