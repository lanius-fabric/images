# Lanius Fabric images

Container images for Lanius Fabric GPU jobs. You pick an image, paste a startup script and hit run.

## vllm-serve

`ghcr.io/lanius-fabric/vllm-serve:0.1` serves any Hugging Face model with [vLLM](https://docs.vllm.ai) behind a public Cloudflare quick tunnel. It is vLLM's official image plus `cloudflared` and one helper, `lanius-serve`.

### Use it

**1. Set the image.** Open [Workload](https://lanius-fabric.com/#/workload) and enter `ghcr.io/lanius-fabric/vllm-serve:0.1` under **Image**.

![Workload page, Image field](docs/img/1-image.png)

**2. Paste the startup script, then Save.** Ready-made scripts are in [`templates/`](templates/), one per model and GPU size. Paste the whole file under **Script**, comments included. The smallest possible script is one line:

```sh
exec lanius-serve Qwen/Qwen3.6-35B-A3B-FP8 --max-model-len 65536
```

![Workload page, Script field and Save button](docs/img/2-script.png)

**3. Pick a GPU and launch.** On the [map](https://lanius-fabric.com/#/), narrow **GPUs** to one with enough memory. The template's name says which size it was made for; the Qwen template needs 48 GB, e.g. **L40S ×1**. Then hit **Launch job**.

![Map page, GPU filter and Launch job button](docs/img/3-launch.png)

**4. Check the price and machine, then confirm.** Lanius picks the cheapest machine that matches your filters and shows its hourly price. Billing stops when the job ends.

![Confirm dialog, price panel and Launch job button](docs/img/4-confirm.png)

**5. Read the URL and key from the job log.** The machine pulls the image and the weights (tens of GB), vLLM starts, and the job log ends with one line (about 10 minutes for the Qwen template on an L40S):

```
LANIUS-READY url=https://<random>.trycloudflare.com/v1 model=Qwen/Qwen3.6-35B-A3B-FP8 key=<api key>
```

![Job page, LANIUS-READY line in the log](docs/img/5-ready.png)

**6. Connect a client.** Any OpenAI-compatible client works, with `url` as the base URL, `key` as the API key and `model` as the model name:

```sh
curl https://<random>.trycloudflare.com/v1/chat/completions \
  -H "Authorization: Bearer <api key>" -H "Content-Type: application/json" \
  -d '{"model": "Qwen/Qwen3.6-35B-A3B-FP8", "messages": [{"role": "user", "content": "Hello"}]}'
```

The server stops itself after four hours (see Settings), or when you stop the job.

### The startup script

Lanius runs the script with `sh -c`, in place of the image's entrypoint, so the script must be POSIX `sh` (no `[[ ]]`, no arrays).

`lanius-serve MODEL [VLLM_ARGS...]` passes everything to `vllm serve`. The exceptions are `--host`, `--port` and `--api-key`. `lanius-serve` sets those itself and refuses to start if the script sets them. Start the line with `exec`, so a stop request reaches vLLM.

If you set `--served-model-name`, that name is what the `LANIUS-READY` line shows and what clients send.

### The API key

The URL is public, and the GPU bills by the hour. The key keeps strangers from using it, and every request must send `Authorization: Bearer <key>`. Only `/health` and CORS preflights (`OPTIONS`) answer without it.

vLLM's own `--api-key` check covers only paths under `/v1`, `/v2`, `/inference` and `/cohere`. Routes like `/invocations` would run inference without a key. So `lanius-serve` also loads `lanius_guard`, a small middleware that requires the key on every path. Before the tunnel opens, `lanius-serve` checks that the server answers 401 without a key, and refuses to publish otherwise.

- **Default:** leave `VLLM_API_KEY` unset. A random key is generated each run and printed once, in the `LANIUS-READY` line.
- **Fixed key:** put `export VLLM_API_KEY=...` before the `exec` line. The startup script is stored with the job in plain text, so use a key you don't reuse elsewhere.

Gated models need a Hugging Face token: `export HF_TOKEN=...`. It is stored in plain text, the same way.

### Settings

| Variable | Default | Meaning |
|---|---|---|
| `VLLM_API_KEY` | random | API key clients send |
| `LANIUS_HEALTH_TIMEOUT` | `3600` | Seconds for download and load before giving up |
| `LANIUS_MAX_RUNTIME` | `14400` | Seconds until the server stops itself; `0` disables the cap |
| `LANIUS_TUNNEL_TIMEOUT` | `120` | Seconds to wait for the tunnel URL |
| `LANIUS_CUDA_COMPAT` | `auto` | CUDA forward compatibility: `auto` turns it on only when the driver is older than the image's CUDA; `0` off, `1` on |

The runtime cap is on by default because a forgotten job keeps billing. Hitting it ends the job as a success.

vLLM's full log is written to `vllm.log` in the job's output directory. The job log shows it only until the server is ready, so the `LANIUS-READY` line stays the last line in view.

vLLM sends anonymous usage data to the vLLM project by default. The image turns that off with `VLLM_NO_USAGE_STATS=1`.

### Quick tunnel limits

- Cloudflare documents quick tunnels as unsupported for Server-Sent Events, so streamed answers could arrive all at once. In our test on 2026-11-30 they streamed live (200 tokens, first chunk after 0.2 s, last after 1.3 s). Each start runs one streamed request through the URL and prints `STREAM-PROBE chunks=N first_chunk_s=X last_chunk_s=Y`. Close first and last times mean the stream was buffered.
- Cloudflare limits a quick tunnel to 200 requests in flight, and gives no uptime guarantee. If the tunnel dies, the job ends rather than bill for a dead URL.
- All traffic passes through Cloudflare.

See https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/do-more-with-tunnels/trycloudflare/.

### Without a startup script

With an empty script, the image's entrypoint is `lanius-serve`, and the job's command arguments become `MODEL [VLLM_ARGS...]`. With no arguments at all it prints usage and exits at once.

### Build

`vllm-serve/build.sh [IMAGE]` appends one layer (`cloudflared`, `lanius-serve`, `lanius-stream-probe`, `lanius_guard.py`) to the vLLM base image inside the registry with [crane](https://github.com/google/go-containerregistry/tree/main/cmd/crane). No Docker daemon, no local copy of the ~10 GB base. It needs `crane`, and `gh` logged in with `write:packages`. The `Dockerfile` describes the same image. Change both together. Commit before building: the image's revision label names the commit.

A home connection can be too slow for the base image's multi-GB layers. Then run the **build** workflow under Actions instead: pick the branch, optionally an image name, and it runs `build.sh` on a GitHub runner.

## vllm-serve-mistral5

`ghcr.io/lanius-fabric/vllm-serve-mistral5:0.1` serves Mistral 5 Nano (mistralai/NemoChonk-Nano-95B-A7B-Preview) on one 96 GB GPU such as the RTX PRO 6000 Blackwell. It works like vllm-serve: same `lanius-serve` helper, same API key, settings and `LANIUS-READY` line. Use it with [`templates/mistral-5-nano-96gb.sh`](templates/mistral-5-nano-96gb.sh) and pick an RTX PRO 6000 ×1 on the map.

### Why it is a separate image

Released vLLM cannot load Mistral 5 as of 2026-12-19. Mistral publishes the support as a vLLM fork, [mistral/Mistral5-NemoChonk-Preview](https://github.com/mistral/Mistral5-NemoChonk-Preview), which runs only on H100, H200 and B200-class GPUs. Its pull request [#7](https://github.com/mistral/Mistral5-NemoChonk-Preview/pull/7) adds the RTX PRO 6000; several people report it working on that card, and the image uses it.

The fork changes only Python files. So the image is vLLM's nightly build at the fork's base commit, with the fork's files, mistral_common 2.0.0rc1 and the Lanius helpers in one added layer. Both are preview code, so expect bugs and expect this image to be replaced once vLLM releases Mistral 5 support.

### Before you use it

- The weights' license limits serving the model as a paid service and use by companies with over $1B yearly revenue. Read it on the [model page](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview).
- The machine needs about 100 GB free disk for the image and 63 GB of weights.
- The image is built on CUDA 13.2. On an older driver, `lanius-serve` turns on vLLM's CUDA forward compatibility and logs a line saying so; `LANIUS_CUDA_COMPAT=0` turns that off if the card then fails with error 803. Some older drivers make the container fail before the script runs, with `unsatisfied condition: cuda>=13.2`; such a machine cannot run this image.
- Clients should send `temperature` 1.0, `top_p` 1.0 and `min_p` 0.005, as the model card says. `reasoning_effort` takes `low`, `high` (default) or `max`.

### Build

`vllm-serve-mistral5/build.sh [IMAGE]` works like the vllm-serve build: no Docker daemon, needs `crane`, `git`, and `gh` with `write:packages`. It takes the shared helpers from `vllm-serve/`, so a change there reaches both images on their next build. The `Dockerfile` describes the same image; build it from the repo root with `docker build -f vllm-serve-mistral5/Dockerfile .`. The **build** workflow builds this image too: pick `vllm-serve-mistral5` as its target.

## License

[MIT](LICENSE). The images also contain vLLM and cloudflared, both under the Apache License 2.0.
