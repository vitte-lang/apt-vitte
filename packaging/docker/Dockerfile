FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl dpkg-dev debhelper devscripts build-essential \
      gnupg lintian reprepro file git make python3 xz-utils \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /work
