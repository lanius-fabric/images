# DiffusionGemma 26B-A4B (FP8) on one 80 GB GPU, e.g. H100.
# Image: ghcr.io/lanius-fabric/vllm-serve:0.2
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://<machine ip>/v1 model=... key=...
#
# Flags follow the vLLM recipe for this model and RedHatAI's FP8 model card
# (both read 2026-12-30). The FP8 weights are a 27 GB download.
#
# Measured on a spot H100 (2026-12-30): ready about 11 min after launch. One
# request at a time, network included: 1,355 to 1,615 tokens/s for a Snake
# game (5 runs, median 1,431), 692 to 839 for a short function.
#
# Stops itself after this many seconds, counted from the server's start.
export LANIUS_MAX_RUNTIME=14400
exec lanius-serve RedHatAI/diffusiongemma-26B-A4B-it-FP8-dynamic \
  --trust-remote-code \
  --max-model-len 65536 \
  --max-num-seqs 4 \
  --gpu-memory-utilization 0.85 \
  --generation-config vllm \
  --hf-overrides '{"diffusion_sampler":"entropy_bound","diffusion_entropy_bound":0.1}' \
  --diffusion-config '{"canvas_length":256}' \
  --enable-auto-tool-choice --tool-call-parser gemma4 \
  --reasoning-parser gemma4
