# syntax=docker/dockerfile:1
# Lightweight isolated LaTeX environment based on Debian Bookworm Slim + TinyTeX-1.
# Built from ./docker so host sources and personal files never enter the build context.
FROM debian:bookworm-slim

LABEL org.opencontainers.image.title="docker-latex" \
      org.opencontainers.image.description="Lightweight isolated TinyTeX container for compiling ATS-friendly LaTeX documents"

ENV DEBIAN_FRONTEND=noninteractive \
    TINYTEX_INSTALLER=TinyTeX-1 \
    PATH="/usr/local/bin:/opt/tinytex/bin/x86_64-linux:/opt/tinytex/bin/aarch64-linux:${PATH}"

# Minimal system dependencies (curl handles both TinyTeX download and tlmgr fetches)
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        fontconfig \
        libfontconfig1 \
        perl \
        tar \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Install TinyTeX-1 globally into /opt/tinytex (supports x86_64 and aarch64).
# Disable autobackup to avoid storing redundant package tarballs inside the image.
RUN curl -fsSL "https://yihui.org/tinytex/install-bin-unix.sh" | sh -s -- "" --no-path \
    && mv /root/.TinyTeX /opt/tinytex \
    && /opt/tinytex/bin/*/tlmgr option sys_bin /usr/local/bin \
    && /opt/tinytex/bin/*/tlmgr option autobackup 0 \
    && /opt/tinytex/bin/*/tlmgr path add \
    && tlmgr update --self

# Install curated TeX Live packages from docker/packages.txt and configure font discovery
COPY packages.txt /tmp/packages.txt
RUN PKGS=$(tr -d '\r' < /tmp/packages.txt | sed 's/#.*//' | xargs) \
    && if [ -n "$PKGS" ]; then tlmgr install $PKGS; fi \
    && tlmgr path add \
    && printf '%s\n' \
        '<?xml version="1.0"?>' \
        '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">' \
        '<fontconfig>' \
        '  <dir>/opt/tinytex/texmf-dist/fonts/opentype</dir>' \
        '  <dir>/opt/tinytex/texmf-dist/fonts/truetype</dir>' \
        '  <dir>/workspace/context</dir>' \
        '</fontconfig>' > /etc/fonts/local.conf \
    && fc-cache -f \
    && rm -rf /tmp/packages.txt /opt/tinytex/texmf-var/web2c/*.log /opt/tinytex/tlpkg/backups/* \
    && chmod -R a+rX /opt/tinytex

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh \
    && chmod +x /usr/local/bin/entrypoint.sh

# Writable runtime cache paths when running with host UID/GID (--user)
ENV HOME=/tmp \
    TEXMFVAR=/tmp/texmf-var \
    FONTCONFIG_CACHE=/tmp/fontconfig

WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
