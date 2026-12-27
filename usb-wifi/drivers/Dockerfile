# Debian 9 has the GCC 6 these drivers were tested with. It is end-of-life, hence the archive.
FROM debian/eol:stretch
RUN apt-get update && apt-get install -y --no-install-recommends \
      gcc libc6-dev make bc patch binutils gcc-arm-linux-gnueabihf libc6-dev-armhf-cross && \
    rm -rf /var/lib/apt/lists/*
