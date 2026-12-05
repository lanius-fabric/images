# syntax=docker/dockerfile:1
# Describes the image; build.sh assembles the same layer with crane.
# Change both together.

# vLLM's dedicated Qwen4 build (recipe, 2026-12-04); v0.34.0 cannot run Qwen4.
# Pinned by digest: the tag moves, and its build commit f247de72 is not public.
FROM vllm/vllm-openai:qwen4@sha256:63a160daa7b2c7eac713d2097c6d84d52d4ccf9a935788acdd610a563d39d286

# Newest release on 2026-11-24; amd64 binary, checksum from its GitHub release.
ARG CLOUDFLARED_VERSION=2026.11.2
ADD --chmod=0755 --checksum=sha256:56f13335143ec0e22772963290683a84a04114a35ec64cbc794a4d39ff9bb8cf \
    https://github.com/cloudflare/cloudflared/releases/download/${CLOUDFLARED_VERSION}/cloudflared-linux-amd64 \
    /usr/local/bin/cloudflared

COPY --chmod=0755 lanius-serve lanius-stream-probe /usr/local/bin/
# On PYTHONPATH only for vLLM, set by lanius-serve.
COPY --chmod=0644 lanius_guard.py /usr/local/lib/lanius/

# vLLM sends anonymous usage data by default; customer jobs should not.
ENV VLLM_NO_USAGE_STATS=1

# Replaces vLLM's own version, URL and revision labels, which would
# otherwise describe this image as a vLLM release.
ARG VERSION=0.2
ARG REVISION=unknown
LABEL org.opencontainers.image.source=https://github.com/lanius-fabric/images \
      org.opencontainers.image.url=https://github.com/lanius-fabric/images \
      org.opencontainers.image.version=${VERSION} \
      org.opencontainers.image.revision=${REVISION} \
      org.opencontainers.image.licenses=MIT

# A Lanius startup script replaces this; command mode passes MODEL and flags as arguments.
ENTRYPOINT ["/usr/local/bin/lanius-serve"]
