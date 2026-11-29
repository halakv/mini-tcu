# Pinned Buildroot build host for Mini-TCU. No repo content is copied in; the
# repo is bind-mounted at its host path by scripts/build.sh --docker.
# Base tag matches Buildroot's own CI image. Apt uses the normal Debian
# mirrors (not a snapshot), so package versions float within bookworm.
FROM debian:bookworm-20250203

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get -o APT::Retries=3 update -y && \
    apt-get -o APT::Retries=3 install -y --no-install-recommends \
        bc \
        bison \
        build-essential \
        bzip2 \
        ca-certificates \
        ccache \
        cpio \
        curl \
        file \
        flex \
        gawk \
        git \
        libelf-dev \
        libncurses-dev \
        libssl-dev \
        locales \
        patch \
        perl \
        python3 \
        python3-dev \
        python3-setuptools \
        rsync \
        swig \
        unzip \
        wget \
        xz-utils \
        && \
    apt-get -y autoremove && \
    apt-get -y clean && \
    rm -rf /var/lib/apt/lists/*

# Toolchain with locales needs one UTF-8 locale
RUN sed -i 's/# \(en_US.UTF-8\)/\1/' /etc/locale.gen && /usr/sbin/locale-gen

ARG UID=1000
ARG GID=1000
RUN groupadd -g "${GID}" builder && \
    useradd -m -u "${UID}" -g "${GID}" -s /bin/bash builder

USER builder
ENV LC_ALL=en_US.UTF-8
