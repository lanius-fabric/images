# Mistral 5 Nano (95B total, 7B active, MXFP4) on one 96 GB GPU,
# e.g. RTX PRO 6000 Blackwell.
# Image: ghcr.io/lanius-fabric/vllm-serve-mistral5:0.2
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://<machine ip>/v1 model=... key=...
# Point any OpenAI-compatible client at url, with key as the API key.
#
# Preview model on a preview vLLM fork; see the README before relying on it.
# The weights' license restricts serving the model as a paid service and
# use by companies with over $1B revenue; read it on the model page.
#
# Needs about 100 GB free disk: the image unpacks to roughly 30 GB and
# every run downloads 63 GB of weights again.
#
# Uncomment for a fixed key; it is stored with the job in plain text.
# export VLLM_API_KEY=change-me
#
# Measured on a spot RTX PRO 6000, Verda FIN-02 (2026-12-19): weights
# 59.1 GiB, KV pool 3,102,670 tokens, so 11.8 requests of the full
# 262,144 tokens fit at once. Ready ~9 min after launch, about 94 tokens/s
# for one request through the former Cloudflare tunnel (image 0.1).
#
# The fork reads the checkpoint's tensor names before vLLM downloads
# anything, and only from a local directory, so the script downloads first.
# REVISION is the checkpoint this image was made for.
MODEL=mistralai/NemoChonk-Nano-95B-A7B-Preview
REVISION=8b1fcd46eae2d962c3ccdab0d1dc929990ac2a07
WEIGHTS=/root/mistral-5-nano
# Fails in seconds on a machine that could not publish the URL.
lanius-serve --preflight || exit 1
echo "downloading $MODEL@$REVISION (63 GB)"
HF_HUB_DISABLE_PROGRESS_BARS=1 python3 -c '
import sys
from huggingface_hub import snapshot_download
snapshot_download(sys.argv[1], revision=sys.argv[2], local_dir=sys.argv[3])
' "$MODEL" "$REVISION" "$WEIGHTS" || exit 1
echo "downloaded to $WEIGHTS"
#
# What the flags do:
#   --served-model-name       the name clients send, instead of the path
#   --tokenizer-mode/--config-format/--load-format
#                             Mistral's own format; the repo has no config.json
#   --max-model-len           longest single request; the model takes 1048576
#   --gpu-memory-utilization  higher risks out-of-memory at start
#   --speculative-config      MTP draft tokens, as on the model card
#   --reasoning-parser        puts the reasoning in its own field
#   --tool-call-parser        enables tool calls
#
# Clients: send temperature 1.0, top_p 1.0 and min_p 0.005, as the model
# card says, and reasoning_effort low, high (default) or max.
exec lanius-serve "$WEIGHTS" \
  --served-model-name "$MODEL" \
  --tokenizer-mode mistral \
  --config-format mistral \
  --load-format mistral \
  --max-model-len 262144 \
  --gpu-memory-utilization 0.92 \
  --speculative-config '{"method":"mtp","num_speculative_tokens":3}' \
  --reasoning-parser mistral \
  --enable-auto-tool-choice --tool-call-parser mistral
