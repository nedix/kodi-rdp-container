ARG DEBIAN_VERSION=trixie
ARG PULSEAUDIO_MODULE_XRDP_VERSION=0.8
ARG PULSEAUDIO_VERSION=17.0
ARG S6_OVERLAY_VERSION=3.2.3.2
ARG XORGXRDP_VERSION=0.10.5
ARG XRDP_VERSION=0.10.7
ARG XORG_SERVER_VERSION=26.1.0

FROM debian:${DEBIAN_VERSION}-slim AS base

ARG S6_OVERLAY_VERSION

RUN apt update -y \
    && apt install -y --no-install-recommends \
        ca-certificates \
        tar \
        wget \
        xz-utils \
    && case "$(uname -m)" in \
        aarch64) \
            S6_OVERLAY_ARCHITECTURE="aarch64" \
        ;; arm*) \
            S6_OVERLAY_ARCHITECTURE="arm" \
        ;; x86_64) \
            S6_OVERLAY_ARCHITECTURE="x86_64" \
        ;; *) echo "Unsupported architecture: $(uname -m)"; exit 1; ;; \
    esac \
    && wget -qO- "https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz" \
    | tar -xpJf- -C / \
    && wget -qO- "https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-${S6_OVERLAY_ARCHITECTURE}.tar.xz" \
    | tar -xpJf- -C / \
    && rm -rf /var/lib/apt/lists/*

FROM base AS build-base

RUN apt update -y \
    && apt install -y --no-install-recommends \
        autoconf \
        automake \
        bison \
        build-essential \
        cmake \
        cpio \
        doxygen \
        flex \
        g++ \
        gawk \
        gcc \
        gettext \
        git \
        gzip \
        intltool \
        libtool \
        libtool-bin \
        linux-libc-dev \
        m4 \
        make \
        meson \
        ninja-build \
        pkg-config \
        tar \
        xmltoman \
    && rm -rf /var/lib/apt/lists/*

FROM build-base AS xorg-server

RUN apt update -y \
    && apt install -y --no-install-recommends \
        libdrm-dev \
        libegl-dev \
        libepoxy-dev \
        libgbm-dev \
        libgl-dev \
        libgudev-1.0-dev \
        libpciaccess-dev \
        libpixman-1-dev \
        libssl-dev \
        libudev-dev \
        libx11-dev \
        libxau-dev \
        libxcvt-dev \
        libxext-dev \
        libxfixes-dev \
        libxfont-dev \
        libxi-dev \
        libxinerama-dev \
        libxkbfile-dev \
        libxrandr-dev \
        libxres-dev \
        libxshmfence-dev \
        libxv-dev \
        systemtap-sdt-dev \
        x11proto-dev \
        xtrans-dev \
        xutils-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build/xorg-server

ARG XORG_SERVER_VERSION

RUN wget -qO- "https://gitlab.freedesktop.org/xorg/xserver/-/archive/xorg-server-${XORG_SERVER_VERSION}/xserver-xorg-server-${XORG_SERVER_VERSION}.tar.gz" \
    | tar -xpzf- --strip-components=1 \
    && export CFLAGS="-O2 -g1" CPPFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1" \
    && meson setup build \
        --prefix=/usr \
        -Db_lto=true \
        -Db_ndebug=true \
        -Ddefault_font_path="/usr/share/fonts/X11/misc,/usr/share/fonts/X11/Type1,built-ins" \
        -Ddpms=true \
        -Ddri1=false \
        -Ddri2=true \
        -Ddri3=true \
        -Dfallback_input_driver=libinput \
        -Dglamor=true \
        -Dglx=true \
        -Dhal=false \
        -Dipv6=true \
        -Dlisten_local=true \
        -Dlisten_tcp=false \
        -Dlisten_unix=true \
        -Dmodule_dir=/usr/lib/xorg/modules \
        -Dpciaccess=true \
        -Dsuid_wrapper=true \
        -Dsystemd_logind=false \
        -Dudev=true \
        -Dxcsecurity=true \
        -Dxdm-auth-1=true \
        -Dxdmcp=false \
        -Dxephyr=false \
        -Dxkb_dir=/usr/share/X11/xkb \
        -Dxkb_output_dir=/var/lib/xkb \
        -Dxnest=false \
        -Dxorg=true \
        -Dxvfb=true \
        -Dxwin=false \
    && DESTDIR="${PWD}/output" ninja -C build install

FROM build-base AS xrdp

RUN apt update -y \
    && apt install -y --no-install-recommends \
        libdrm-dev \
        libepoxy-dev \
        libmp3lame-dev \
        libpam0g-dev \
        libpixman-1-dev \
        libssl-dev \
        libturbojpeg0-dev \
        libx11-dev \
        libxext-dev \
        libxfixes-dev \
        libxkbfile-dev \
        libxrandr-dev \
        nasm \
        yasm \
    && rm -rf /var/lib/apt/lists/*

COPY --link --from=xorg-server /build/xorg-server/output/ /

WORKDIR /build/xrdp

ARG XRDP_VERSION

RUN git init "$PWD" \
    && git remote add origin https://github.com/neutrinolabs/xrdp.git \
    && git fetch origin \
    && git checkout -b main "v${XRDP_VERSION}" \
    && git submodule update --init --recursive --depth=1 \
    && sed -E \
        -e "s|#define MIN_MS_BETWEEN_FRAMES 40|#define MIN_MS_BETWEEN_FRAMES 10|" \
        -i /build/xrdp/xrdp/xrdp_mm.c

RUN export CFLAGS="-O2 -g1" CPPFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1" \
    && ./bootstrap \
    && ./configure \
        --localstatedir=/var \
        --prefix=/usr \
        --sysconfdir=/etc \
        --enable-glamor \
        --enable-ipv6 \
        --enable-mp3lame \
        --enable-pam \
        --enable-pixman \
        --enable-rfxcodec \
        --enable-tjpeg \
        --enable-vsock \
    && make -j $(( $(nproc) + 1 )) \
    && make DESTDIR="${PWD}/output" install

FROM build-base AS xorgxrdp

RUN apt update \
    && apt install -y --no-install-recommends \
        libdrm-dev \
        libegl-dev \
        libepoxy-dev \
        libgbm-dev \
        nasm \
        xserver-xorg-dev \
        yasm \
    && rm -rf /var/lib/apt/lists/*

COPY --link --from=xorg-server /build/xorg-server/output/ /
COPY --link --from=xrdp /build/xrdp/output/ /

WORKDIR /build/xorgxrdp

ARG XORGXRDP_VERSION

RUN wget -qO- "https://github.com/neutrinolabs/xorgxrdp/tarball/v${XORGXRDP_VERSION}" \
    | tar -xpzf- --strip-components=1 \
    && sed -E \
        -e "s|#define MIN_MS_BETWEEN_FRAMES 40|#define MIN_MS_BETWEEN_FRAMES 10|" \
        -i /build/xorgxrdp/module/rdpClientCon.c \
    && sed -E \
        -e "s|const int vfreq = 50;|const int vfreq = 60;|" \
        -i /build/xorgxrdp/module/rdpRandR.c \
    && export CFLAGS="-O2 -g1 $(pkg-config --cflags libdrm)" CPPFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1" \
    && ./bootstrap \
    && ./configure \
        --localstatedir=/var \
        --mandir=/usr/share/man \
        --prefix=/usr \
        --sysconfdir=/etc \
        --enable-glamor \
    && make -j $(( $(nproc) + 1 )) \
    && make DESTDIR="${PWD}/output" install \
    && sed -E \
        -e "s|^(Section \"Module\")$|\1\n    Load \"glamoregl\"|" \
        -i /build/xorgxrdp/output/etc/X11/xrdp/xorg.conf

FROM build-base AS pulseaudio

RUN apt update \
    && apt install -y --no-install-recommends \
        check \
        libasyncns-dev \
        libatomic-ops-dev \
        libavahi-client-dev \
        libcap-dev \
        libdbus-1-dev \
        libglib2.0-dev \
        libice-dev \
        libltdl-dev \
        liborc-0.4-dev \
        libsbc-dev \
        libsm-dev \
        libsndfile1-dev \
        libssl-dev \
        libtdb-dev \
        libx11-dev \
        libxcb-util-dev \
        libxi-dev \
        libxt-dev \
        libxtst-dev \
        x11proto-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build/pulseaudio

ARG PULSEAUDIO_VERSION

RUN wget -qO- "https://github.com/pulseaudio/pulseaudio/tarball/v${PULSEAUDIO_VERSION}" \
    | gunzip \
    | tar -xvf- --strip-components=1 \
    && export CFLAGS="-O2 -g1" CPPFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1" \
    && meson rewrite kwargs set project / version "$PULSEAUDIO_VERSION" \
    && meson setup build \
        --prefix=/usr \
        -Db_lto=true \
        -Db_ndebug=true \
    && DESTDIR="${PWD}/output" ninja -C build install

FROM build-base AS pulseaudio-module-xrdp

RUN apt update \
    && apt install -y --no-install-recommends \
        libltdl-dev \
    && rm -rf /var/lib/apt/lists/*

COPY --link --from=pulseaudio /build/pulseaudio/ /build/pulseaudio/
COPY --link --from=pulseaudio /build/pulseaudio/output/ /
COPY --link --from=xrdp /build/xrdp/output/ /

WORKDIR /build/pulseaudio-module-xrdp

ARG PULSEAUDIO_MODULE_XRDP_VERSION

RUN wget -qO- "https://github.com/neutrinolabs/pulseaudio-module-xrdp/tarball/v${PULSEAUDIO_MODULE_XRDP_VERSION}" \
    | tar -xpzf- --strip-components=1 \
    && export CFLAGS="-O2 -g1" CXXFLAGS="-O2 -g1" CPPFLAGS="-O2 -g1" \
    && ./bootstrap \
    && ./configure \
        PULSE_DIR=/build/pulseaudio \
        --localstatedir=/var \
        --mandir=/usr/share/man \
        --prefix=/usr \
        --sysconfdir=/etc \
    && make -j $(( $(nproc) + 1 )) \
    && make DESTDIR="${PWD}/output" install

FROM base

RUN apt update \
    && apt install -y --no-install-recommends \
        dbus-daemon \
        dbus-x11 \
        libavahi-client3 \
        libcap2 \
        libdrm2 \
        libegl1 \
        libepoxy0 \
        libgbm1 \
        libgl1 \
        libgl1-mesa-dri \
        libgudev-1.0-0 \
        libltdl7 \
        libmp3lame0 \
        liborc-0.4-0t64 \
        libpam0g \
        libpciaccess0 \
        libpixman-1-0 \
        libsbc1 \
        libsndfile1 \
        libssl3t64 \
        libtdb1 \
        libturbojpeg0 \
        libx11-6 \
        libxau6 \
        libxcvt0 \
        libxfixes3 \
        libxfont2 \
        libxi6 \
        libxinerama1 \
        libxkbfile1 \
        libxrandr2 \
        libxres1 \
        libxshmfence1 \
        libxv1 \
        openssl \
        rtkit \
        seatd \
        x11-xkb-utils \
        x11-xserver-utils \
        xauth \
        xkb-data \
        xxd \
    && apt install -y --no-install-recommends \
        kodi \
        kodi-inputstream-adaptive \
    && apt install -y --no-install-recommends \
        libx264-164 \
        libx265-215 \
    && rm -rf /var/lib/apt/lists/*

COPY --from=xorg-server /build/xorg-server/output/ /
COPY --from=xrdp /build/xrdp/output/ /
COPY --from=xorgxrdp /build/xorgxrdp/output/ /
COPY --from=pulseaudio /build/pulseaudio/output/ /
COPY --from=pulseaudio-module-xrdp /build/pulseaudio-module-xrdp/output/ /

COPY /rootfs/ /

RUN groupadd \
        --system \
        xrdp \
    && useradd \
        --system \
        --gid xrdp \
        --no-create-home \
        --home-dir /run/xrdp \
        --shell /usr/sbin/nologin \
        xrdp

ENV NVIDIA_DRIVER_CAPABILITIES=compute,graphics,utility,video,display

ENTRYPOINT ["/entrypoint.sh"]

# RDP
EXPOSE 3389

VOLUME /var/kodi-rdp/.kodi/
VOLUME /var/xrdp/certs/
