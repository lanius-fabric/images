# Lanius Fabric images

Container images for Lanius Fabric GPU jobs. You pick an image, paste a startup script and hit run.

## vllm-serve

`ghcr.io/lanius-fabric/vllm-serve:0.1` serves any Hugging Face model with [vLLM](https://docs.vllm.ai) behind a public Cloudflare quick tunnel. It is vLLM's official image plus `cloudflared` and one helper, `lanius-serve`.

### Use it

**1. Set the image.** Open [Workload](https://lanius-fabric.com/#/workload) and enter `ghcr.io/lanius-fabric/vllm-serve:0.1` under **Image**.

![Workload page, Image field](docs/img/1-image.png)

**2. Paste the startup script, then Save.** Ready-made scripts are in [`templates/`](templates/), one per model and GPU size. Each names the image it needs:

| Template | Image | GPU |
|---|---|---|
| [`qwen3.6-35b-a3b-fp8-48gb.sh`](templates/qwen3.6-35b-a3b-fp8-48gb.sh) | `vllm-serve:0.1` | 48 GB, e.g. L40S |
| [`qwen4-35b-a3b-mxfp4-48gb.sh`](templates/qwen4-35b-a3b-mxfp4-48gb.sh) | `vllm-serve:0.2` | 48 GB, e.g. RTX A6000, L40S |

`0.2` is built on vLLM's dedicated Qwen4 image, because no vLLM release runs Qwen4 yet. Paste the whole file under **Script**, comments included. The smallest possible script is one line:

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

`vllm-serve/build.sh [IMAGE]` builds `0.2`. It appends one layer (`cloudflared`, `lanius-serve`, `lanius-stream-probe`, `lanius_guard.py`) to the vLLM base image inside the registry with [crane](https://github.com/google/go-containerregistry/tree/main/cmd/crane). No Docker daemon, no local copy of the ~10 GB base. It needs `crane`, and `gh` logged in with `write:packages`. The `Dockerfile` describes the same image. Change both together. Commit before building: the image's revision label names the commit. `0.1` was built from commit `3cb281c` on `vllm/vllm-openai:v0.34.0` and stays as it is.

A home connection can be too slow for the base image's multi-GB layers. Then run the **build** workflow under Actions instead: pick the branch, optionally an image name, and it runs `build.sh` on a GitHub runner.

## License

[MIT](LICENSE). The images also contain vLLM and cloudflared, both under the Apache License 2.0.
