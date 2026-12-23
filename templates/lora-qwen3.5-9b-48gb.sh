# LoRA fine-tune of Qwen3.5-9B on one 48 GB GPU, e.g. RTX A6000 or L40S.
# Image: ghcr.io/lanius-fabric/lora-train:0.1
# Paste into the job's startup script. The log prints one line per step
# and ends with
#   LANIUS-DONE adapter=adapter/ steps=... loss=... minutes=...
# Download the job's output.tar: the adapter is in adapter/.
#
# The example trains on 2,000 rows of yahma/alpaca-cleaned (CC BY 4.0).
# Replace --dataset with your own: a Hugging Face dataset id, or an https
# link to a .jsonl, .json, .csv, .parquet or .txt file. Rows need one of
#   messages               [{"role": "user", "content": ...}, ...]
#   prompt + completion    loss only on the completion
#   instruction + output   Alpaca layout; input is optional
#   conversations          ShareGPT layout, from/value
#   text                   plain text, loss on every token
# The Alpha Terms forbid personal data in jobs.
#
# The image is about 4 GB to download, and every run downloads 19.3 GB
# of weights again. Measured on a spot L40S (2026-12-23): training starts
# about 5 min after launch, the 125 steps take about 11 min, about EUR 0.21
# on spot. The adapter is 205 MB.
#
# Every 10 minutes a checkpoint lands in checkpoints/; Lanius copies the
# output directory on the same rhythm. If the job stops early, launch
# it again with --resume and the https:// output.tar download link of the old job;
# training after the newest copied checkpoint is lost. Resume only from your own jobs.
#
# Stops itself after this many seconds and saves first; 0 disables it.
export LANIUS_MAX_RUNTIME=14400
#
# Gated models need a token; it is stored with the job in plain text.
# export HF_TOKEN=hf_...
#
# What the flags do:
#   --max-samples   rows used; drop it to train on the whole dataset
#   --epochs        passes over the rows
#   --max-length    tokens per row; longer rows are cut
#   --batch-size    rows per GPU step; lower it on out-of-memory
#   --grad-accum    GPU steps per optimizer step (16 rows per update here)
#   --lora-r        adapter rank; higher learns more and needs more memory
#   --4bit          QLoRA: base weights in 4 bit, less memory, slower
#   --sample        a prompt the trained model answers at the end
exec lanius-train \
  --model Qwen/Qwen3.5-9B \
  --dataset yahma/alpaca-cleaned \
  --max-samples 2000 \
  --epochs 1 \
  --max-length 2048 \
  --batch-size 4 \
  --grad-accum 4 \
  --lora-r 16 \
  --sample "Write a one-sentence description of a rusty iron sword for a fantasy game."
