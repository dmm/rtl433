# syntax=docker/dockerfile:1

FROM alpine:3.25 AS builder

ARG LIBUSB_VERSION=1.0.30
ARG RTLSDR_VERSION=2.0.3
ARG RTL433_VERSION=25.12

RUN apk add --no-cache \
    build-base \
    bzip2 \
    cmake \
    curl \
    linux-headers \
    pkgconf

WORKDIR /src

# Build static libusb with Linux netlink backend (no udev dependency)
RUN curl -fsSL "https://github.com/libusb/libusb/releases/download/v${LIBUSB_VERSION}/libusb-${LIBUSB_VERSION}.tar.bz2" \
    | tar -xj \
    && cd "libusb-${LIBUSB_VERSION}" \
    && ./configure \
        --prefix=/usr/local \
        --enable-static \
        --disable-shared \
        --disable-udev \
    && make -j"$(nproc)" \
    && make install

# Build static librtlsdr against our static libusb
RUN curl -fsSL "https://github.com/osmocom/rtl-sdr/archive/refs/tags/v${RTLSDR_VERSION}.tar.gz" \
    | tar -xz \
    && PKG_CONFIG_PATH=/usr/local/lib/pkgconfig \
       cmake -S "rtl-sdr-${RTLSDR_VERSION}" -B rtl-sdr-build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DBUILD_SHARED_LIBS=OFF \
        -DINSTALL_UDEV_RULES=OFF \
        -DDETACH_KERNEL_DRIVER=ON \
    && cmake --build rtl-sdr-build --target rtlsdr_static -j"$(nproc)" \
    && cp rtl-sdr-build/src/librtlsdr.a /usr/local/lib/ \
    && cp "rtl-sdr-${RTLSDR_VERSION}/include/"*.h /usr/local/include/ \
    && cp rtl-sdr-build/librtlsdr.pc /usr/local/lib/pkgconfig/

# Build fully static rtl_433 (RTL-SDR only, no SoapySDR, no TLS)
RUN curl -fsSL "https://github.com/merbanan/rtl_433/archive/refs/tags/${RTL433_VERSION}.tar.gz" \
    | tar -xz \
    && PKG_CONFIG_PATH=/usr/local/lib/pkgconfig \
       cmake -S "rtl_433-${RTL433_VERSION}" -B rtl_433-build \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DCMAKE_FIND_LIBRARY_SUFFIXES=".a" \
        -DCMAKE_EXE_LINKER_FLAGS="-static" \
        -DENABLE_RTLSDR=ON \
        -DENABLE_SOAPYSDR=OFF \
        -DENABLE_OPENSSL=OFF \
        -DENABLE_THREADS=ON \
    && cmake --build rtl_433-build -j"$(nproc)" \
    && strip rtl_433-build/src/rtl_433 \
    && ! readelf -l rtl_433-build/src/rtl_433 | grep -q INTERP

FROM scratch

COPY --from=builder /src/rtl_433-build/src/rtl_433 /usr/local/bin/rtl_433

ENTRYPOINT ["/usr/local/bin/rtl_433"]
