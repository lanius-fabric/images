# Qwen3-TTS 1.7B (text to speech) on one NVIDIA GPU with 20 GB or more,
# Ampere or newer: L4, RTX PRO 4500, A100, L40S, ...
# Image: ghcr.io/lanius-fabric/vllm-serve-qwen3-tts:0.1
# Paste into the job's startup script. The log ends with
#   LANIUS-READY url=https://<machine ip>/v1 model=... key=...
#
# Then ask for speech; "instructions" describes the voice you want:
#   curl https://<machine ip>/v1/audio/speech \
#     -H "Authorization: Bearer <key>" -H "Content-Type: application/json" \
#     -d '{"task_type": "VoiceDesign",
#          "input": "Hello from a GPU in Europe.", "language": "English",
#          "instructions": "A calm woman in her forties, slightly hoarse",
#          "seed": 7}' -o hello.wav
#
# Uncomment for a fixed key; it is stored with the job in plain text.
# export VLLM_API_KEY=change-me
#
# "preset" instead of "design" serves the model's nine built-in voices:
# exec lanius-qwen3-tts preset
#
# Any `vllm serve` flag can follow the command and wins over its choice:
#   --tts-max-instructions-length N   longer voice descriptions, default 500
exec lanius-qwen3-tts design
