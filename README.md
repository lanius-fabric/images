# Lanius Fabric images

Container images for Lanius Fabric GPU jobs. You pick an image, paste a startup script and hit run.

## vllm-serve

`ghcr.io/lanius-fabric/vllm-serve:0.2` serves any Hugging Face model with [vLLM](https://docs.vllm.ai) on the GPU machine's own public IP, over HTTPS. It is vLLM's official image plus [Caddy](https://caddyserver.com) and one helper, `lanius-serve`. Prompts and answers go straight between your client and the machine; no tunnel or relay sits in between.

### Use it

**1. Set the image.** Open [Workload](https://lanius-fabric.com/#/workload) and enter `ghcr.io/lanius-fabric/vllm-serve:0.2` under **Image**.

![Workload page, Image field](docs/img/1-image.png)

**2. Paste the startup script, then Save.** Ready-made scripts are in [`templates/`](templates/), one per model and GPU size. Paste the whole file under **Script**, comments included. The smallest possible script is one line:

```sh
exec lanius-serve Qwen/Qwen3.6-35B-A3B-FP8 --max-model-len 65536
```

![Workload page, Script field and Save button](docs/img/2-script.png)

**3. Pick a GPU and launch.** On the [map](https://lanius-fabric.com/#/), narrow **GPUs** to one with enough memory. The template's name says which size it was made for, or the smallest size when it ends in `and-up`; the Qwen template needs 48 GB, e.g. **L40S ×1**. Then hit **Launch job**.

![Map page, GPU filter and Launch job button](docs/img/3-launch.png)

**4. Check the price and machine, then confirm.** Lanius picks the cheapest machine that matches your filters and shows its hourly price. Billing stops when the job ends.

![Confirm dialog, price panel and Launch job button](docs/img/4-confirm.png)

**5. Read the URL and key from the job log.** The machine pulls the image and the weights (tens of GB), vLLM starts, and the job log ends with one line (about 10 minutes for the Qwen template on an L40S):

```
LANIUS-READY url=https://<machine ip>/v1 model=Qwen/Qwen3.6-35B-A3B-FP8 key=<api key>
```

![Job page, LANIUS-READY line in the log](docs/img/5-ready.png)

**6. Connect a client.** Any OpenAI-compatible client works, with `url` as the base URL, `key` as the API key and `model` as the model name:

```sh
curl https://<machine ip>/v1/chat/completions \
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

vLLM's own `--api-key` check covers only paths under `/v1`, `/v2`, `/inference` and `/cohere`. Routes like `/invocations` would run inference without a key. So `lanius-serve` also loads `lanius_guard`, a small middleware that requires the key on every path. Before Caddy starts, `lanius-serve` checks that the server answers 401 without a key, and refuses to publish otherwise.

- **Default:** leave `VLLM_API_KEY` unset. A random key is generated each run and printed once, in the `LANIUS-READY` line.
- **Fixed key:** put `export VLLM_API_KEY=...` before the `exec` line. The startup script is stored with the job in plain text, so use a key you don't reuse elsewhere.

Gated models need a Hugging Face token: `export HF_TOKEN=...`. It is stored in plain text, the same way.

### Settings

| Variable | Default | Meaning |
|---|---|---|
| `VLLM_API_KEY` | random | API key clients send |
| `LANIUS_HEALTH_TIMEOUT` | `3600` | Seconds for download and load before giving up |
| `LANIUS_MAX_RUNTIME` | `14400` | Seconds until the server stops itself; `0` disables the cap |
| `LANIUS_CERT_TIMEOUT` | `300` | Seconds to wait for the certificate after vLLM is ready |
| `LANIUS_PUBLIC_IP` | set by Lanius | The machine's public IPv4; the URL and certificate name it |
| `LANIUS_CUDA_COMPAT` | `auto` | CUDA forward compatibility: `auto` turns it on only when the driver is older than the image's CUDA; `0` off, `1` on |

The runtime cap is on by default because a forgotten job keeps billing. Hitting it ends the job as a success.

vLLM's full log is written to `vllm.log` in the job's output directory. The job log shows it only until the server is ready, so the `LANIUS-READY` line stays the last line in view.

vLLM sends anonymous usage data to the vLLM project by default. The image turns that off with `VLLM_NO_USAGE_STATS=1`.

### How the URL works

Lanius starts the container with port 443 published and `LANIUS_PUBLIC_IP` set to the machine's public IPv4. Once vLLM is ready and refuses requests without the key, `lanius-serve` starts Caddy on port 443. Caddy gets a Let's Encrypt certificate for the IP address itself, so the URL needs no domain name, and forwards requests to vLLM on loopback. `lanius-serve` prints the `LANIUS-READY` line only after a request through that certificate comes back refused without the key.

- Traffic stays between the client and the GPU provider. Let's Encrypt signs the certificate and sees only the IP address, never requests.
- Let's Encrypt issues IP certificates only as short-lived certificates, valid for 160 hours; Caddy renews them while the job runs. The certificate's private key stays inside the container and never reaches the job's output directory.
- Caddy streams answers as they come (`flush_interval -1`).
- The certificate check needs port 443 reachable from the internet. If the provider blocks it, the job ends after `LANIUS_CERT_TIMEOUT` with a message saying so.
- Behind NAT, where the machine has no public IP of its own, the image refuses to start. A script that downloads for a long time first should run `lanius-serve --preflight || exit 1` at its top; the Mistral template does.
- Let's Encrypt issues at most 5 certificates for one IP address in 7 days. A machine that gets an IP used by 5 earlier jobs that week fails its certificate.
- If Caddy exits, the job ends rather than bill for a dead URL.

To run the image outside Lanius: `docker run -p 443:443 -e LANIUS_PUBLIC_IP=<public ipv4> ...`.

### Without a startup script

With an empty script, the image's entrypoint is `lanius-serve`, and the job's command arguments become `MODEL [VLLM_ARGS...]`. With no arguments at all it prints usage and exits at once.

### Build

`vllm-serve/build.sh [IMAGE]` appends one layer (`caddy`, `lanius-serve`, `lanius_guard.py`) to the vLLM base image inside the registry with [crane](https://github.com/google/go-containerregistry/tree/main/cmd/crane). No Docker daemon, no local copy of the ~10 GB base. It needs `crane`, and `gh` logged in with `write:packages`. The `Dockerfile` describes the same image. Change both together. Commit before building: the image's revision label names the commit.

A home connection can be too slow for the base image's multi-GB layers. Then run the **build** workflow under Actions instead: pick the branch, optionally an image name, and it runs `build.sh` on a GitHub runner.

## vllm-serve-mistral5

`ghcr.io/lanius-fabric/vllm-serve-mistral5:0.2` serves Mistral 5 Nano (mistralai/NemoChonk-Nano-95B-A7B-Preview) on one 96 GB GPU such as the RTX PRO 6000 Blackwell. It works like vllm-serve: same `lanius-serve` helper, same API key, settings and `LANIUS-READY` line. Use it with [`templates/mistral-5-nano-96gb.sh`](templates/mistral-5-nano-96gb.sh) and pick an RTX PRO 6000 ×1 on the map.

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

## vllm-serve-muse-glimmer

`ghcr.io/lanius-fabric/vllm-serve-muse-glimmer:0.1` serves Meta's Muse Glimmer 1.5 30B, a model for coding and agent work that reads text and images. One image covers NVIDIA cards from 24 GB up, because its helper `lanius-muse-glimmer` picks the settings for the card it finds. API key, settings and `LANIUS-READY` line are the same as for vllm-serve.

### It starts without a script

Set the image, leave **Script** empty and launch. To change a setting, paste [`templates/muse-glimmer-1.5-30b-24gb-and-up.sh`](templates/muse-glimmer-1.5-30b-24gb-and-up.sh) and edit it. Any `vllm serve` flag after the command wins over the helper's choice.

### The card's memory decides the settings

The draft model is a small second model that proposes words for the large one to check, which speeds up single answers. The context length is always the longest that fits, up to 1,048,576 tokens.

- One 24 GB card, such as L4: text only, 16 requests at once, no draft model
- 32 GB, such as RTX PRO 4500: text and images, 8 requests at once, draft model
- 40 to 48 GB, such as A100, RTX A6000 and L40S: text and images, 16 requests at once, draft model
- 80 GB or more, such as A100 80GB, H100, H200, RTX PRO 6000, B200 and B300: text and images, 64 requests at once, draft model

### Cards that do not work are refused before the download

The helper stops within seconds on a card with less than 24 GB or older than the Ampere generation of 2020. On Lanius that rules out only RENDER-S, a 16 GB P100. The smallest card decides the settings when a machine has several.

### Several cards serve more requests, not faster answers

Each card runs its own copy of the model behind the same URL, so the request limits above count per card. Cards with 24 GB are the exception: two of them share one copy, which makes room for images and the draft model. An odd 24 GB card stays unused.

### One 4-bit checkpoint serves every card

The weights are Meta's own 4-bit release in the NVFP4 format, 17.4 GB plus 1.9 GB for the draft model. Blackwell cards compute in that format directly; older cards use the 4-bit weights with 16-bit math. Meta's INT4 release is no alternative, because vLLM cannot load it.

### It ran correctly on one RTX PRO 4500

On 2026-12-21 a 32 GB RTX PRO 4500 on Lanius was ready about five minutes after launch, and text, image and tool requests worked. The context length was 709,120 tokens. A single answer ran at 180 to 230 tokens per second for code and 67 to 75 for prose, and eight requests at once reached 817 in total.

### It also ran on an L4 and an RTX PRO 6000

On 2026-12-23 two more cards ran the image on Lanius, with an empty script, and were called from outside over HTTPS. A request without the key got 401 on both.

- **L4, 24 GB (Scaleway, on demand):** ready 6.4 minutes after launch. It chose text only, no draft model, and a KV cache of 333,628 tokens. A coding answer ran at 16 tokens per second.
- **RTX PRO 6000, 96 GB (Verda, spot):** ready about 6 minutes after launch, in the 80 GB tier with images and the draft model. Coding answers ran at 164 to 224 tokens per second. An image sent inline as base64 was described correctly. An image given as a Wikimedia link was refused with 422; the cause was not checked.

### Other cards and long prompts are untested

The 40 to 48 GB tier and machines with several cards have not run this image. Their settings follow measurements that others published for an RTX 4090 and an RTX 5090, listed in vLLM's [recipe](https://recipes.vllm.ai/meta-models/Muse-Glimmer-1.5-30B). The longest context was accepted at startup, but no long prompt was run to completion.

### Settings of its own

- `LANIUS_DRAFTER=0` turns the draft model off, which leaves more room for context and can be faster with 16 or more requests at once; `1` forces it on a single 24 GB card
- `--spec-tokens N` changes how many words the draft model proposes at a time, 15 by default
- `--no-language-model-only` turns images on for a 24 GB card
- `--limit-mm-per-prompt '{"video":1}'` allows video, which shortens the context a lot on cards with less than 80 GB
- `--kv-cache-dtype nvfp4_swa_fp8` fits more context, on Blackwell cards only

### Before you use it

The machine needs about 60 GB of free disk. The weights are under Apache 2.0, and Meta adds a [usage policy](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B/blob/main/USAGE_POLICY.md). The vLLM inside is a preview build from 2026-12-21, because no vLLM release up to 0.35.0 contains the model.

### It is built like the other images

`vllm-serve-muse-glimmer/build.sh [IMAGE]` needs `crane`, and `gh` with `write:packages`. It takes the shared helpers from `vllm-serve/`, so a change there reaches this image on its next build. The **build** workflow builds it too: pick `vllm-serve-muse-glimmer` as its target.

## vllm-serve-qwen3-tts

`ghcr.io/lanius-fabric/vllm-serve-qwen3-tts:0.1` turns text into speech with Alibaba's Qwen3-TTS 1.7B. You describe a voice in words, and the model reads your text in it. API key, settings and `LANIUS-READY` line are the same as for vllm-serve.

### It ran correctly on one L4

On 2026-12-23 the image ran on Lanius on an L4 (24 GB) in Paris, EUR 0.9844 per hour, and was called from outside over HTTPS:

- Ready about 8 minutes after launch
- About 30 seconds of speech took 10 to 12 seconds to generate, one request at a time
- GPU memory reached 7.7 GB, sampled every 20 seconds
- The same request with the same `seed` returned an identical file
- A speech request without the key got 401

A transcription of four takes in English, each in a different described voice, matched the text apart from the spelling of a brand name and one added "s". Other cards, other languages, the `preset` mode, streaming and several requests at once are untested.

### It starts without a script

Set the image, leave **Script** empty, pick a single GPU with 20 GB or more and launch. To change a setting, paste [`templates/qwen3-tts-1.7b-20gb-and-up.sh`](templates/qwen3-tts-1.7b-20gb-and-up.sh) and edit it.

### Describe the voice in the request

```sh
curl https://<machine ip>/v1/audio/speech \
  -H "Authorization: Bearer <api key>" -H "Content-Type: application/json" \
  -d '{"task_type": "VoiceDesign",
       "input": "Hello from a GPU in Europe.", "language": "English",
       "instructions": "A calm woman in her forties, slightly hoarse", "seed": 7}' \
  -o hello.wav
```

- `task_type`: must be `VoiceDesign` in this mode; without it the server refuses the request
- `input`: the text to read
- `instructions`: the voice, in up to 500 characters; `--tts-max-instructions-length N` raises the limit
- `language`: Chinese, English, Japanese, Korean, German, French, Russian, Portuguese, Spanish or Italian; without it the model decides
- `response_format`: `wav` (default), `mp3`, `flac`, `opus` or `pcm`
- `seed`: a fixed number makes the same request return the same audio

The model samples, so two requests with the same description can sound like two different people. For one voice throughout, send the whole text in one request. A response with the header `X-Audio-Truncated: true` stopped before the end of the text.

vLLM-Omni's [speech API](https://github.com/vllm-project/vllm-omni/blob/v0.34.0/docs/serving/speech_api.md) lists all fields, including streaming.

### Built-in voices are the other mode

`exec lanius-qwen3-tts preset` serves the CustomVoice model instead. Requests then leave out `task_type` and name one of its nine voices in `voice`, and `instructions` is optional and steers the delivery. `GET /v1/audio/voices` lists the names. One job serves one mode.

### Small, old and extra cards

The helper stops before the download on a card with less than 20 GB, or older than the Ampere generation of 2020. On a machine with several cards it uses only the first.

### Before you use it

The weights are about 4.5 GB, under Apache 2.0. Tell listeners that a voice is generated where the law or the platform asks for it.

### It is built like the other images

The base is vLLM-Omni 0.34.0, vLLM's build for speech models. `vllm-serve-qwen3-tts/build.sh [IMAGE]` needs `crane`, and `gh` with `write:packages`. It takes the shared helpers from `vllm-serve/`, so a change there reaches this image on its next build. The **build** workflow builds it too: pick `vllm-serve-qwen3-tts` as its target.

## lora-train

`ghcr.io/lanius-fabric/lora-train:0.1` trains a LoRA adapter for a Hugging Face language model on one GPU. A LoRA adapter is a small set of extra weights, tens to hundreds of MB, that changes how the base model answers without changing the base model itself. The image is PyTorch's official CUDA image plus Hugging Face's training libraries (transformers, TRL, PEFT) and one helper, `lanius-train`.

### Use it

Set the image on [Workload](https://lanius-fabric.com/#/workload), paste [`templates/lora-qwen3.5-9b-48gb.sh`](templates/lora-qwen3.5-9b-48gb.sh) under **Script**, change `--dataset` to your data, then pick a 48 GB GPU such as **RTX A6000 ×1** and launch. The job log prints one line per optimizer step and ends with

```
LANIUS-DONE adapter=adapter/ steps=<done>/<total> loss=<final training loss> minutes=<runtime> (finished)
```

The job ends by itself. Download its `output.tar` from the job page.

### The output directory holds the adapter and the checkpoints

- `adapter/`: the trained adapter, with the tokenizer, ready for PEFT or vLLM
- `checkpoints/step-NNNNNN/`: the last two checkpoints, with optimizer state, for `--resume`
- `metrics.jsonl`: one line per step: loss, learning rate, elapsed seconds
- `samples.json`: the answers to the `--sample` prompts, from the trained model
- `run.json`: model, dataset, GPU, library versions, steps, final loss, why it stopped

Each checkpoint is written under a temporary name and renamed when complete, so the copy Lanius makes every 10 minutes never holds a half-written one. A directory named `.incomplete-...` in an `output.tar` is such an unfinished write; ignore it.

### A stopped job continues where it stopped

Lanius keeps the newest copy of the output directory when a job stops early: the balance ran out, a spot machine was reclaimed, or you stopped it. Launch the same script again with `--resume` and the old job's `output.tar` download link. `lanius-train` downloads it, takes the newest checkpoint in it and continues from that step, with the same data order and learning-rate schedule. Training after that checkpoint is lost: with the defaults up to about 20 minutes, because checkpoints and Lanius's copies both come every 10 minutes and are not aligned. A smaller `--save-minutes` brings it closer to 10.

The runtime cap saves a checkpoint before the job ends. Stopping a job on Lanius does not: it deletes the machine without signalling the container, so the last 10-minute copy is what remains. Outside Lanius, a SIGTERM saves first. The job page signs a new download link on every request, valid for 15 minutes; copy it right before the relaunch. Lanius keeps a stopped job's output for 24 hours and other jobs' for 7 days.

### Your data comes from a link

Lanius has no upload for inputs yet. `--dataset` takes a Hugging Face dataset id, or an https link to a `.jsonl`, `.json`, `.csv`, `.parquet` or `.txt` file. Rows need one of these layouts:

- `messages`: a chat, a list of `{"role", "content"}`; trained with the model's chat template
- `prompt` and `completion`: loss only on the completion
- `instruction`, `input` (optional) and `output`: the Alpaca layout, turned into prompt and completion
- `conversations` with `from` and `value`: the ShareGPT layout, turned into `messages`
- `text`: plain text, loss on every token

The Alpha Terms forbid personal data in jobs. A private dataset on the Hub needs `export HF_TOKEN=...`, which is stored with the job in plain text.

### Options

`lanius-train --help` lists all of them with their defaults. The common ones:

- `--model`: Hugging Face id of the base model, a chat or instruct model for chat data
- `--epochs`, `--max-steps`, `--max-samples`: how much to train
- `--max-length`: tokens per row; longer rows are cut
- `--batch-size`, `--grad-accum`: rows per GPU step, and GPU steps per update; lower `--batch-size` on out-of-memory
- `--lr`, `--lora-r`, `--lora-alpha`, `--target-modules`: learning rate and adapter shape; `all-linear` adapts every linear layer
- `--4bit`: QLoRA, the base model's weights loaded in 4 bit instead of 16, which needs less GPU memory and trains more slowly
- `--packing`: packs short rows into full-length ones, faster on datasets of short rows
- `--eval-fraction`: holds out a share of rows and reports their loss at every checkpoint
- `--save-minutes`, `--keep`: checkpoint rhythm and how many stay in the output
- `--sample "..."`: a prompt the trained model answers at the end, repeatable
- `--set KEY=VALUE`: any other field of TRL's [SFTConfig](https://huggingface.co/docs/trl/sft_trainer), e.g. `--set lr_scheduler_type=constant`

### Settings

| Variable | Default | Meaning |
|---|---|---|
| `LANIUS_MAX_RUNTIME` | `14400` | Seconds until training saves and stops; `0` disables the cap |
| `HF_TOKEN` | unset | Token for gated models and private datasets |
| `LANIUS_ALLOW_CPU` | unset | `1` trains on the CPU when no GPU is visible, for testing on a laptop |

The runtime cap is on by default because a forgotten job keeps billing. It ends the job as a success, with a checkpoint to resume from.

### One GPU per job

`lanius-train` uses the first GPU only. A machine with several cards bills for all of them, so pick a single-card offer.

### What was tested

On 2026-12-23 the template ran on Lanius on a spot L40S ×1 (48 GB) at Verda FIN-02, EUR 0.7386 per hour, in two jobs:

- **Job 1, stopped on purpose.** The first training step came about 7 minutes after launch, after the image pull, 19.3 GB of weights, model load and tokenizing. Training then ran at about 2.8 seconds per optimizer step of 16 rows, so the 125 steps take about 6 minutes. flash-linear-attention was used; no fallback warning appeared. The job was stopped at step 96, right after Lanius's first copy, which held the step-26 checkpoint: the step-91 checkpoint was renamed into place seconds after the copy was taken. 704 billable seconds, EUR 0.12.
- **Job 2, the same script with `--resume` and job 1's link.** It downloaded the copy, resumed at step 26 and finished all 125 steps, final training loss 0.876. At the 77 steps both jobs ran, the losses differed by at most 0.0044, 0.0009 on average, so data order and schedule carried over. The adapter is 205 MB; with two checkpoints the `output.tar` is 1.4 GB. 849 billable seconds, EUR 0.15.

A run without the stop should bill about 15 minutes: about EUR 0.19 on spot, or EUR 0.47 on demand (L40S at EUR 1.85 per hour). The two job records show EUR 0.12 and EUR 0.15, while the account balance fell by EUR 0.32.

Not tested: a real spot eviction (the stop stood in for it), peak GPU memory (not logged), `--4bit`, `--packing`, `--eval-fraction`, and every model except Qwen3.5-9B. The sample answer starts with Qwen3.5's visible reasoning, because `--sample` does not turn thinking off.

Before that, on a laptop CPU: SmolLM2-135M-Instruct covered training, checkpoints, `--sample`, the runtime cap, SIGTERM and `--resume`.

### Build

`lora-train/build.sh [IMAGE]` appends one layer to PyTorch's image inside the registry with crane, like the vllm-serve build. It needs `crane`, `uv`, and `gh` with `write:packages`. The layer holds `lanius-train` and the packages pinned in `lora-train/requirements.txt`, installed to `/opt/lanius/python`, which is on `PYTHONPATH`. The pins cover only what the base image lacks, so PyTorch and its CUDA libraries stay the base's own. `lora-train/lock.sh` regenerates the pins from `requirements.in` against the base image. The **build** workflow builds this image too: pick `lora-train` as its target.

## License

[MIT](LICENSE). The images also contain vLLM and Caddy, both under the Apache License 2.0.
