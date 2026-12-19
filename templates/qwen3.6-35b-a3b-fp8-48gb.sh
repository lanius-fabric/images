# Qwen3.6-35B-A3B (FP8) on one 48 GB GPU, e.g. L40S.
# Image: ghcr.io/lanius-fabric/vllm-serve:0.1
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://....trycloudflare.com/v1 model=... key=...
# Point any OpenAI-compatible client at url, with key as the API key.
#
# Needs about 70 GB free disk: the image unpacks to roughly 20 GB and
# every run downloads 37.5 GB of weights again.
#
# Uncomment for a fixed key; it is stored with the job in plain text.
# export VLLM_API_KEY=change-me
#
# Measured on an L40S (2026-11-30): weights 34.1 GiB, KV pool
# 352,021 tokens, so 2.7 requests of the full 131,072 tokens fit at once;
# 8 sequences fit only when requests are shorter. Ready ~9 min after launch.
#
# What the flags do:
#   --max-model-len           longest single request; the KV pool is shared
#   --max-num-seqs            requests generating at once
#   --gpu-memory-utilization  higher risks out-of-memory at start
#   --language-model-only     skips the vision encoder, frees KV memory
#   --speculative-config      MTP draft tokens, as on the model card
exec lanius-serve Qwen/Qwen3.6-35B-A3B-FP8 \
  --max-model-len 131072 \
  --max-num-seqs 8 \
  --gpu-memory-utilization 0.98 \
  --kv-cache-dtype fp8 \
  --language-model-only \
  --reasoning-parser qwen3 \
  --enable-auto-tool-choice --tool-call-parser qwen3_coder \
  --no-enable-prefix-caching \
  --speculative-config '{"method":"qwen3_next_mtp","num_speculative_tokens":2}' \
  --max-num-batched-tokens 8192
