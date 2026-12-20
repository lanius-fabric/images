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

# Newest stable on 2026-11-24; Qwen3.6 needs 0.19+.
FROM vllm/vllm-openai:v0.34.0

# Terminates TLS on the machine's public IP; replaces the Cloudflare tunnel.
COPY --from=caddy --chmod=0755 /caddy /usr/local/bin/caddy

COPY --chmod=0755 lanius-serve /usr/local/bin/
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
