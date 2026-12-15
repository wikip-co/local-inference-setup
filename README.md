# local-inference-setup

Reproducible `llama.cpp` Vulkan build scripts, systemd user units, model-swap tooling, and tuning notes for running local OpenAI-compatible inference for the `wikip-co` research pipeline and local coding agents (`freehand-local`, Codex, OpenCode, `wiki-research-publisher`).

## Reference Stack Overview

Originally validated on an AMD Strix Halo workstation (**Ryzen AI MAX+ 395 / Radeon 8060S `gfx1151`**, 96 GiB BIOS GPU carve-out + ~31 GiB OS RAM, Arch/Omarchy Linux, Vulkan 1.4 via Mesa RADV):

| Systemd User Unit | Port | `llama.cpp` Build | Model & Alias | Context | Speculative Draft |
| --- | ---: | --- | --- | ---: | --- |
| **`research-llm.service`** *(primary)* | `8080` | `llama-master-dd6b0fa-vulkan` | `Qwen4-35B-A3B-Q4_K_M.gguf` (`qwen4-35b-a3b`) | `262144` | `mtp-Qwen4-35B-A3B-Q8_0.gguf` (`draft-mtp`, `n=2`) |
| `inkling-llm.service` | `8081` | `llama-b12774-vulkan` | `Inkling-2-Mini-UD-Q4_K_XL.gguf` (`inkling-2-mini`) | `131072` | `dspark-Inkling-2-Mini-Q8_0.gguf` (`n=2`) |
| `medgemma-llm.service` | `8082` | `llama-b12774-vulkan` | `medgemma-2-26B-A4B-it-Q8_0.gguf` (`medgemma-2-26b`) | `262144` | None |

All units:
- Bind strictly to **`127.0.0.1`** (loopback only, no external network exposure).
- Declare symmetric **`Conflicts=`** against each other so only one large GPU model runs at a time.
- Remain **disabled at login** (`on-demand` via `systemctl --user start <unit>`).
- Use **`WorkingDirectory=%h`** so the server has zero dependency on any project repository folder.

## Why Each `research-llm` Flag Matters

The active `Qwen4-35B-A3B` profile runs:

```text
llama-server \
  -m ~/Models/Qwen4-35B-A3B-GGUF/Qwen4-35B-A3B-Q4_K_M.gguf \
  --alias qwen4-35b-a3b --host 127.0.0.1 --port 8080 \
  -ngl 99 -c 262144 -np 1 --fit off -fa on -ctk q8_0 -ctv q8_0 \
  --jinja --cache-ram 0 -ub 512 -t 4 --load-mode mmap --lazy-mode on \
  --spec-type draft-mtp --spec-draft-n-max 2 \
  --spec-draft-model ~/Models/Qwen4-35B-A3B-GGUF/mtp-Qwen4-35B-A3B-Q8_0.gguf \
  --spec-draft-ngl 99
```

Key tuning choices for `research-pipeline` / `freehand-local` / `wiki-research-publisher`:

- **`-c 262144 -np 1 --cache-ram 0`:** Allocates one large 256K KV-cache slot in VRAM (~28 GiB total GPU footprint on Q4_K_M + MTP). Because `-np 1 --cache-ram 0` retains only one active prefix in KV cache, agent-orchestrated `research-pipeline` runs use single-session `--plan` publishing (`wiki-research-publisher draft --plan`) rather than nested `/v1/chat/completions` calls — achieving **96% KV-cache reuse** across 28-turn runs.
- **Omit `--reasoning off`:** Passing `--reasoning off` forces `enable_thinking=false` globally and causes `llama-server` to reject agent harnesses (Codex, Freehand) that send `reasoning_effort`. Instead, `wiki-research-publisher` sends `chat_template_kwargs.enable_thinking=false` per request when running standalone `--backend local`.
- **`Qwen4-35B-A3B` `reasoning_effort` values:** The Qwen4 chat template supports **`low`**, **`high`**, and **`xhigh`** only (passing `medium` returns HTTP 400). `research-test` defaults to `--effort high` (use `--effort low` for faster runs).
- **`--spec-type draft-mtp --spec-draft-n-max 2`:** Raised Qwen4-35B-A3B Q4_K_M generation from ~52.2 tok/s (no MTP) to **~66.5 tok/s** (~0.61 acceptance, ~1012 tok/s prompt prefill) on Radeon 8060S Vulkan. (`n=3` dropped acceptance to 0.47 and slowed to ~61.1 tok/s.)
- **Single `--alias` only:** `llama-server` accepts any requested model name when one model is loaded, so older client defaults (`qwen3-27b`) continue working while `/v1/models` advertises the clean single ID (`qwen4-35b-a3b`).
- **`MemoryMax=32G`, `MemorySwapMax=0`:** Sized for Qwen4's lazy-mmap peak RSS (~18.9 GiB during cold load, settling around 5–6.5 GiB).
- **`llama.cpp` master build required for Qwen4:** Older releases (including `b12774`) fail to load Qwen4 with `unknown pre-tokenizer type: 'qwen4'`. Use `scripts/build-llama-vulkan.sh` on commit `dd6b0fa` or newer.

## Quick Start

### 1. Build `llama.cpp` with Vulkan support

```bash
./scripts/build-llama-vulkan.sh --ref dd6b0fa --name llama-master-dd6b0fa-vulkan
```

This compiles `llama-server`, `llama-cli`, and `llama-bench` with `-DGGML_VULKAN=ON -DGGML_NATIVE=ON -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF` and installs them alongside their shared libraries under `~/.local/opt/llama.cpp/<name>/` (with `$ORIGIN` RPATH so no fragile build-tree path remains).

### 2. Place GGUF model files under `~/Models/`

```text
~/Models/
├── Qwen4-35B-A3B-GGUF/
│   ├── Qwen4-35B-A3B-Q4_K_M.gguf
│   └── mtp-Qwen4-35B-A3B-Q8_0.gguf
└── Qwen3.8-Flash-Next-GGUF/          # Optional rollback model
    ├── UD-Q4_K_XL/Qwen3.8-Flash-Next-UD-Q4_K_XL-00001-of-00004.gguf
    └── MTP/mtp-Qwen3.8-Flash-Next-Q8_0.gguf
```

### 3. Install the systemd user unit and start serving

```bash
./scripts/install-systemd.sh --profile qwen4-35b-a3b --start
./scripts/check-health.sh --probe
```

## Swapping Models & Adjusting Settings

### Swap between saved profiles

All profiles live in [`systemd/profiles/`](systemd/profiles/). To swap models cleanly with automatic systemd reload, restart, and `/health` polling:

```bash
# List available profiles
ls systemd/profiles/

# Switch to a different profile (e.g., rollback to Flash Next)
./scripts/swap-profile.sh qwen38-flash-next

# Switch back to Qwen4-35B-A3B
./scripts/swap-profile.sh qwen4-35b-a3b
```

### Adding a new model safely

1. Copy `systemd/profiles/qwen4-35b-a3b.conf` to `systemd/profiles/<new-model>.conf`.
2. Update `ExecStart=`, `-m`, `--alias`, `--spec-draft-model` (or remove `--spec-*` if the model has no MTP/drafter), `-c`, and `MemoryMax=`.
3. Test the new model first on a spare port (`8083`) or swap with `./scripts/swap-profile.sh <new-model>` and verify:
   ```bash
   ./scripts/check-health.sh --probe
   research-test "https://www.frontiersin.org/journals/cell-and-developmental-biology/articles/10.3389/fcell.2026.2037628/abstract"
   ```
4. If the new model has different `reasoning_effort` constraints or KV-cache sizing, update `EFFORT` / `--effort` in your `research-test` calls or `~/Tools/freehand/home/config.json`.

### Common Runtime Operations

```bash
systemctl --user start research-llm     # Start primary model (stops conflicting LLM units)
systemctl --user stop research-llm      # Free ~28-30 GiB GPU memory (e.g., for gaming)
systemctl --user status research-llm    # Inspect status & memory
journalctl --user -u research-llm -f    # Follow server logs
./scripts/check-health.sh --probe       # Verify /health, /v1/models, and live tok/s
```

## License

MIT

## Nemotron Decision on demand

The additional user unit serves local classification requests at `127.0.0.1:8095/v1/systemone`. It requires the preinstalled ROCm PyTorch, Accelerate and Transformers environment in `~/Tools/nemotron-decision/venv` and the reviewed BF16 checkpoint in `~/Models/Nemotron-3.5-Decision-8B-BF16`. It executes the checkpoint's custom Python offline. Keep its NOTICE and attribution files with the weights. This repository contains neither the weights nor that code.

Run `scripts/install-nemotron.sh` to install the adapter, readiness check and unit. This does not enable boot startup. The service conflicts with Qwen, both Clef units, Inkling and MedGemma. Starting a conflicting unit by hand can stop an active one. Check the units and any manually launched servers before starting. Only use an idle GPU.

```bash
systemctl --user start nemotron-decision.service
curl --noproxy '*' -fsS http://127.0.0.1:8095/health
systemctl --user stop nemotron-decision.service
```

The health endpoint becomes available after warmup. AOTriton is enabled. The unit caps host memory at 24 GiB and disables swap. Device memory needs separate monitoring. The adapter processes one request at a time, limits the body to 65,536 bytes and requires instructions for each of one to eight questions. The default gives each question its own read. A shared read requires an explicit request and limits the JSON state to 900 characters. Check the December 15 comparison in the pipeline evaluation notes before changing layouts or thresholds.

The December 15 stress test found substantial load-time variance after model changes. With Qwen previously resident, a 120-second readiness limit expired. The revised unit allows 300 seconds with a 290-second health loop, places weights on device 0, disables parallel tensor loading and opens its socket only after warmup. Test changes with the local comparison harness and separate sessions for each backend.

### Diagnosing slow starts on Btrfs

On the test machine, a cold start of the 16.98 GB BF16 checkpoint took 178.29 seconds and read 96.65 GB from the NVMe device. After rewriting the same four shards without compression, it took 15.20 seconds and read 17.79 GB. With another 10 GiB allocated on the host it took 28.29 seconds and read 17.77 GB. Each is one observation through service readiness, including warmup. All three used the same encrypted mapping and began with zero resident weight pages. The device counters include other system activity. The unit briefly reached 22.8 GiB of charged memory on the faster start, including file cache. Process RSS alone misses this peak.

On Btrfs, inspect the directory policy, extent flags and cached bytes separately before timing a start.

```bash
weights="$HOME/Models/Nemotron-3.5-Decision-8B-BF16"
lsattr -d "$weights"
for shard in "$weights"/*.safetensors; do
    filefrag -v "$shard" | awk -v path="$shard" '/encoded/ {n++} END {print path, n+0, "encoded extents"}'
done
fincore -b -o RES,SIZE,FILE "$weights"/*.safetensors
```

Set `chattr +m` on the destination directory **before** downloading new weights. Moving existing files into it can preserve compressed extents. For existing shards, stop the model, allow space for a second copy and copy one file at a time with `cp --reflink=never` into a fresh file in the same directory. Verify its size, SHA-256, permissions and zero encoded extents before atomic replacement. Preserve the model configuration and attribution files. Keep the service offline until every shard passes. Use a file-specific cache release in a controlled benchmark and confirm residency again. Avoid dropping the system cache.
