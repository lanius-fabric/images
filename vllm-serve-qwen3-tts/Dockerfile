# syntax=docker/dockerfile:1
# Describes the image; build.sh assembles the same layer with crane.
# Change both together.

# Newest release on 2026-12-19; Go builds it static. Checksum: GitHub release digest.
FROM alpine:3.20 AS caddy
ARG CADDY_VERSION=2.11.9
ADD --checksum=sha256:5b8cb7faf8726a2028ad96a66e54e6e81e8f361bc6175e5d22bbd997cc5177fb \
    https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/caddy_${CADDY_VERSION}_linux_amd64.tar.gz \
    /caddy.tar.gz
RUN tar -xzf /caddy.tar.gz -C / caddy

# vLLM-Omni is vLLM's build for speech models; this release sits on vLLM
# 0.34.0 and CUDA 13.0, like vllm-serve.
FROM vllm/vllm-omni:v0.34.0

# Terminates TLS on the machine's public IP; replaces the Cloudflare tunnel.
COPY --from=caddy --chmod=0755 /caddy /usr/local/bin/caddy

# lanius-serve is shared with vllm-serve; build with the repo root as context:
#   docker build -f vllm-serve-qwen3-tts/Dockerfile .
COPY --chmod=0755 vllm-serve/lanius-serve vllm-serve-qwen3-tts/lanius-qwen3-tts /usr/local/bin/
# On PYTHONPATH only for vLLM, set by lanius-serve.
COPY --chmod=0644 vllm-serve/lanius_guard.py /usr/local/lib/lanius/

# vLLM sends anonymous usage data by default; customer jobs should not.
ENV VLLM_NO_USAGE_STATS=1

# Replaces vLLM's own version, URL and revision labels, which would
# otherwise describe this image as a vLLM release.
ARG VERSION=0.1
ARG REVISION=unknown
LABEL org.opencontainers.image.source=https://github.com/lanius-fabric/images \
      org.opencontainers.image.url=https://github.com/lanius-fabric/images \
      org.opencontainers.image.version=${VERSION} \
      org.opencontainers.image.revision=${REVISION} \
      org.opencontainers.image.licenses=MIT

# Works with an empty startup script; the job's arguments become vLLM flags.
ENTRYPOINT ["/usr/local/bin/lanius-qwen3-tts"]
