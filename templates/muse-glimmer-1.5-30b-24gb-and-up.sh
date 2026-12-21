# Muse Glimmer 1.5 30B (4 bit, NVFP4) on any NVIDIA GPU with 24 GB or more,
# Ampere or newer: L4, RTX PRO 4500, A100, RTX A6000, L40S, H100, ...
# Image: ghcr.io/lanius-fabric/vllm-serve-muse-glimmer:0.1
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://<machine ip>/v1 model=... key=...
# Point any OpenAI-compatible client at url, with key as the API key.
#
# lanius-muse-glimmer reads the GPU's memory and picks the settings:
#   24 GB          text only, 16 requests at once, no draft model
#   2x 24 GB       text and images, 8 requests at once, draft model
#   32 GB          text and images, 8 requests at once, draft model
#   40-48 GB       text and images, 16 requests at once, draft model
#   80 GB or more  text and images, 64 requests at once, draft model
# With more cards, each serves its own requests behind the same URL.
# The context length is the longest that fits, up to 1,048,576 tokens.
#
# Needs about 60 GB free disk: the image unpacks to roughly 35 GB and
# every run downloads up to 19.3 GB of weights again.
#
# Uncomment for a fixed key; it is stored with the job in plain text.
# export VLLM_API_KEY=change-me
#
# The draft model speeds up single answers; 0 leaves more room for context
# and can be faster with 16 or more requests at once.
# export LANIUS_DRAFTER=0
#
# Any `vllm serve` flag can follow the command and wins over its choice:
#   --no-language-model-only          images on a 24 GB card
#   --kv-cache-dtype nvfp4_swa_fp8    more context, Blackwell cards only
#   --max-num-seqs N                  requests generating at once
#
# Clients: temperature 1.0, top_p 0.95 and top_k 64 are the server's
# defaults. reasoning_effort takes low, medium, high or xhigh (default).
exec lanius-muse-glimmer
