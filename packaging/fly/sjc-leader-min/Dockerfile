FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends libstdc++6 ca-certificates procps \
 && apt-get clean && rm -rf /var/lib/apt/lists/*
# rootfs is staged by build-and-deploy.sh: the fork fdbserver (nix closure) + the pinned fdbcli + entrypoint.
COPY rootfs/ /
RUN chmod +x /entrypoint.sh && /opt/fdb/bin/fdbserver --version || true
ENTRYPOINT ["/entrypoint.sh"]
