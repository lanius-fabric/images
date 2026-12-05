# Qwen4-35B-A3B, experts in 4 bit (MXFP4), on one 48 GB GPU,
# e.g. RTX A6000 or L40S.
# Image: ghcr.io/lanius-fabric/vllm-serve:0.2 (0.1 cannot run Qwen4)
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://....trycloudflare.com/v1 model=... key=...
# Point any OpenAI-compatible client at url, with key as the API key.
#
# 4 bit: there is no official 4-bit checkpoint. The official FP8 one is
# downloaded, and vLLM requantizes its routed experts (about 32B of the
# 35B parameters) to MXFP4 while loading. Attention and the other layers
# stay as Qwen shipped them. On an A6000 or L40S the experts run on
# vLLM's Marlin kernels, 4-bit weights with 16-bit math.
#
# Needs about 90 GB free disk: the image unpacks to roughly 20 GB and
# every run downloads 60 GB of weights again. Also needs 32 GB or more of
# host RAM: the 20.5 GB n-gram embedding table lives there, not on the GPU.
#
# Uncomment for a fixed key; it is stored with the job in plain text.
# export VLLM_API_KEY=change-me
#
# Estimated, not yet measured (vLLM's recipe lists no A6000 or L40S):
# about 23 GB of weights on the GPU, about 18 GB left for requests on an
# A6000. Each request costs about 64 MB of fixed state plus about 13 KB
# per token, so about 11 requests of the full 131,072 tokens fit at once;
# 16 fit when requests are shorter.
#
# What the flags do:
#   --quantization-config     routed experts to MXFP4 at load, the 4-bit part
#   --max-model-len           longest single request; the cache is shared
#   --max-num-seqs            requests generating at once (the slots)
#   --gpu-memory-utilization  higher risks out-of-memory at start
#   --kv-cache-dtype fp8      halves the cache; the recipe's nvfp4 needs an L40S or newer
#   --language-model-only     skips the vision encoder, frees cache memory
#   --trust-remote-code       Qwen's tokenizer is Python code in the model repo
#   --speculative-config      MTP draft tokens, as in vLLM's recipe
exec lanius-serve Qwen/Qwen4-35B-A3B-FP8 \
  --quantization-config '{"moe":"mxfp4"}' \
  --max-model-len 131072 \
  --max-num-seqs 16 \
  --gpu-memory-utilization 0.92 \
  --kv-cache-dtype fp8 \
  --language-model-only \
  --trust-remote-code \
  --reasoning-parser qwen4 \
  --enable-auto-tool-choice --tool-call-parser qwen4 \
  --enable-prefix-caching \
  --speculative-config '{"method":"mtp","num_speculative_tokens":3,"index_share_for_mtp_iteration":true}'
