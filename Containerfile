# Adapted from bootcrew/mono/debian/Containerfile; see UPSTREAM.md.
ARG DEBIAN_RELEASE=trixie
FROM docker.io/library/debian:${DEBIAN_RELEASE} AS base
ARG DEBIAN_RELEASE
ENV DEBIAN_FRONTEND=noninteractive
RUN sed -i 's/^Components: main$/Components: main contrib non-free-firmware/' /etc/apt/sources.list.d/debian.sources

FROM base AS builder
ARG BOOTC_REF=v1.17.6
ENV CARGO_HOME=/opt/cargo RUSTUP_HOME=/opt/rustup CARGO_BUILD_JOBS=2 \
    CARGO_PROFILE_RELEASE_DEBUG=0 CARGO_NET_GIT_FETCH_WITH_CLI=true
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git curl make build-essential go-md2man pkgconf \
    dracut libostree-dev libssl-dev libselinux1-dev libclang-dev \
    libzstd-dev liblzma-dev libbz2-dev zlib1g-dev libpcre2-dev libfuse3-dev && \
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs -o /tmp/rustup.sh && \
    sh /tmp/rustup.sh --profile minimal -y && rm /tmp/rustup.sh
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf automake libtool bison flex libcap-dev libsystemd-dev
RUN --mount=type=bind,source=shared/build-ostree.sh,target=/build-ostree.sh /build-ostree.sh
WORKDIR /home/build
RUN --mount=type=bind,source=shared/build.sh,target=/build-bootc.sh \
    . "${CARGO_HOME}/env" && /build-bootc.sh

# Pre-render terminal art so SSH/serial consoles need no pixel-size queries.
FROM base AS logo-builder
RUN apt-get update && apt-get install -y --no-install-recommends chafa
COPY logo.png /logo.png
RUN chafa --format symbols --colors 16/8 --symbols block --size 36x12 \
    --animate off /logo.png > /logo.ansi

FROM docker.io/library/golang:1.26.12-trixie AS installer-builder
ARG IMAGE_REVISION=local
WORKDIR /build
COPY installer/go.mod installer/go.sum ./
RUN go mod download
COPY installer/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X main.installerVersion=${IMAGE_REVISION}" -o /dcore-installer .

FROM base AS system
ARG DEBIAN_RELEASE
ARG INCUS_CHANNEL=stable
ARG IMAGE_SOURCE=https://github.com/rosti-cz/dcore
ARG IMAGE_REVISION=local
ARG SECUREBOOT_REQUIRED=1
LABEL containers.bootc="1" \
    org.opencontainers.image.title="dcore Debian bootc" \
    org.opencontainers.image.source="${IMAGE_SOURCE}" \
    org.opencontainers.image.revision="${IMAGE_REVISION}"
COPY rootfs/ /
COPY logo.png /usr/share/dcore/logo.png
COPY --from=logo-builder /logo.ansi /usr/share/dcore/logo.ansi
COPY secureboot/dcore.crt secureboot/dcore.der /usr/share/dcore/secureboot/
RUN --mount=type=tmpfs,target=/tmp --mount=type=tmpfs,target=/boot \
    --mount=type=bind,source=scripts/install-system.sh,target=/install-system.sh \
    --mount=type=bind,source=scripts/install-homebrew.sh,target=/install-homebrew.sh \
    /install-system.sh && /install-homebrew.sh
# Recheck upstream on every CI run, even when the OS build is cached.
ARG RCLONE_REFRESH
RUN --mount=type=tmpfs,target=/tmp \
    --mount=type=bind,source=scripts/install-rclone.sh,target=/install-rclone.sh \
    /install-rclone.sh
COPY scripts/block_install /usr/libexec/dcore/install/block_install
COPY scripts/lib/ /usr/libexec/dcore/install/lib/
COPY scripts/iso/host-backend.py scripts/iso/checks.py /usr/libexec/dcore/installer/
COPY --from=installer-builder /dcore-installer /usr/libexec/dcore/installer/dcore-installer
# Install the source-built boot stack after APT so Debian packages cannot overwrite it.
COPY --from=builder /output/ /
RUN ldconfig
# Keep signing-secret mount directories out of the committed image layer.
RUN --mount=type=tmpfs,target=/run --mount=type=tmpfs,target=/tmp --mount=type=tmpfs,target=/boot \
    --mount=type=bind,source=scripts/configure-system.sh,target=/configure-system.sh \
    --mount=type=bind,source=scripts/sign-secureboot.py,target=/sign-secureboot.py \
    --mount=type=secret,id=secureboot_key \
    --mount=type=bind,source=shared/initramfs.sh,target=/initramfs.sh \
    --mount=type=bind,source=shared/dracut/94dcore-grow-root,target=/dcore-grow-dracut,ro \
    /configure-system.sh && python3 /sign-secureboot.py --required "$SECUREBOOT_REQUIRED" && /initramfs.sh
RUN --mount=type=bind,source=shared/bootc-rootfs.sh,target=/bootc-rootfs.sh \
    sed -i 's|^HOME=.*|HOME=/var/home|' /etc/default/useradd && \
    mkdir -p /usr/lib/sysimage && \
    mv /var/lib/dpkg /usr/lib/sysimage/dpkg && \
    /bootc-rootfs.sh && \
    mkdir -p /var/lib && ln -s /usr/lib/sysimage/dpkg /var/lib/dpkg && \
    find /run /tmp -mindepth 1 -maxdepth 1 ! -path /run/secrets ! -path /run/.containerenv -exec rm -rf -- {} +
RUN --mount=type=tmpfs,target=/run --mount=type=tmpfs,target=/tmp /usr/libexec/dcore/verify-image
# Build containers mount their own /etc/hosts during RUN. Ship the VM defaults last.
COPY --chmod=0644 shared/hosts /etc/hosts
ENV PATH="/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
