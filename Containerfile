# syntax=docker/dockerfile:1.7

# lucidplan - free and open project management for everyone
#
# SPDX-License-Identifier: MIT
# Copyright © Josep Bigorra <jjbigorra@gmail.com>

# The server as a self-contained image: the checkout, GNU Artanis and every
# Guile library the project pins, on Alpine Linux.  Nothing in the image comes
# from a Guix store or from the host it is built on: each library is fetched at
# the release or commit this project pins -- the same releases `channels.scm'
# names -- verified by its SHA-256, and installed into Guile's own site
# directory.  Alpine is a few megabytes and musl has no locale archive to
# install, so the image is the runtime and the application and little else.
#
# What a deployment owns is not in the image.  `env.scm' and `lucidplan.db'
# live in a state directory mounted at `/etc/lucidplan` (see `compose.yaml')
# and are linked into `/app`, where the server looks for them.  The attachments
# and pictures an instance serves are rows of that database, so the two files
# are the whole of what a deployment backs up.  `/app/serve` runs the server
# with `conf/production.conf'; `/app/serve migrate` applies the SQL migrations
# with the image's own mutastructura, and `/app/serve init-db` makes a new
# database and applies them to it.
#
#   podman build -t localhost/lucidplan:latest .
#   maak container-build
#
# Both do the same thing; `maak container-build` also tags the image with the
# version the checkout would be released as.

FROM alpine:3.25 AS builder

ARG VERSION=dev

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    GUILE_SITE=/usr/share/guile/site/3.0 \
    GUILE_CCACHE=/usr/lib/guile/3.0/site-ccache \
    ACLOCAL_PATH=/usr/share/gettext/m4 \
    AUTOPOINT=true

WORKDIR /src

# guile and guile-dev carry aclocal's guile.m4 and pkg-config's guile-3.0.pc;
# gettext-dev carries the lib-link.m4 macro guile.m4 asks for, and ACLOCAL_PATH
# above names the directory Alpine installs it in;
# util-linux-misc is the `script` the Artanis Makefile compiles modules with;
# texinfo is the makeinfo guile-curl's `make` builds its manual with;
# nss, nspr and argon2-dev are the shared libraries Artanis binds by FFI while
# it compiles.  guile-json and guile-gcrypt come from Alpine's own packages.
RUN apk add --no-cache \
      build-base autoconf automake libtool pkgconf \
      guile guile-dev \
      guile-json guile-gcrypt guile-readline \
      curl-dev sqlite-dev \
      nss nspr argon2-dev \
      gettext-dev util-linux-misc texinfo \
      bash tar gzip

# guile-curl: curl's bindings for Guile, which Artanis requires at configure
# time and `(lucidplan mail)` posts the notices to pingwing with (`(curl)`).
# `AUTOPOINT=true` above skips the autopoint step of autoreconf: neither this
# project nor Artanis uses gettext, and autopoint refuses the
# build-aux/config.rpath their tarballs carry.
ADD https://github.com/spk121/guile-curl/archive/refs/tags/v0.9.tar.gz /tmp/guile-curl.tar.gz
RUN set -eu; \
    echo "d241f27c2a6d2ac768ce1ae64fd27e6854b34ace6ce35ce810fb41a2a7b20ed6  /tmp/guile-curl.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/guile-curl; \
    tar xzf /tmp/guile-curl.tar.gz -C /tmp/guile-curl --strip-components=1; \
    cd /tmp/guile-curl; \
    autoreconf -vi; \
    ./configure --prefix=/usr; \
    make -j"$(nproc)"; \
    make install; \
    rm -rf /tmp/guile-curl /tmp/guile-curl.tar.gz

# guile-redis: Artanis' Redis backend imports it when the framework loads,
# whether or not the site uses Redis, and Alpine packages every other Guile
# library lucidplan needs but this one.
ADD https://github.com/aconchillo/guile-redis/archive/refs/tags/2.2.0.tar.gz /tmp/guile-redis.tar.gz
RUN set -eu; \
    echo "3e757919508abc7dcd2964adaec32439fb45da62a70f76b1ca235fb9d36130d1  /tmp/guile-redis.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/guile-redis; \
    tar xzf /tmp/guile-redis.tar.gz -C /tmp/guile-redis --strip-components=1; \
    install -d "$GUILE_SITE/redis"; \
    cp /tmp/guile-redis/redis.scm "$GUILE_SITE/redis.scm"; \
    cp -r /tmp/guile-redis/redis/. "$GUILE_SITE/redis/"; \
    rm -rf /tmp/guile-redis /tmp/guile-redis.tar.gz

# guile-dbi and its SQLite driver: Alpine packages neither, and `(artanis db)'
# is written against them.  3.3.0 rather than the 2.1.8 Guix carries, because
# the autoloads Artanis asks the driver for by that name only exist here.
ADD https://github.com/opencog/guile-dbi/archive/refs/tags/guile-dbi-3.3.0.tar.gz /tmp/guile-dbi.tar.gz
RUN set -eu; \
    echo "af92ca21240eda178da8528ba8b77dd2245813d1bef524d6015b5f6519df800b  /tmp/guile-dbi.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/guile-dbi; \
    tar xzf /tmp/guile-dbi.tar.gz -C /tmp/guile-dbi --strip-components=1; \
    cd /tmp/guile-dbi/guile-dbi; \
    ./autogen.sh; \
    ./configure --prefix=/usr; \
    make -j"$(nproc)"; \
    make install; \
    ldconfig; \
    cd /tmp/guile-dbi/guile-dbd-sqlite3; \
    ./autogen.sh; \
    ./configure --prefix=/usr; \
    make -j"$(nproc)"; \
    make install; \
    ldconfig; \
    rm -rf /tmp/guile-dbi /tmp/guile-dbi.tar.gz

# guile-uuid, which no distribution in reach packages.
ADD https://github.com/jjba23/guile-uuid/archive/refs/tags/v0.9.1.tar.gz /tmp/guile-uuid.tar.gz
RUN set -eu; \
    echo "5185ef6c22d2d4c92b735292bc4f82c770b9f319ea026f8d56f9c0b73639e193  /tmp/guile-uuid.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/guile-uuid; \
    tar xzf /tmp/guile-uuid.tar.gz -C /tmp/guile-uuid --strip-components=1; \
    install -d "$GUILE_SITE/uuid"; \
    cp -r /tmp/guile-uuid/uuid/. "$GUILE_SITE/uuid/"; \
    rm -rf /tmp/guile-uuid /tmp/guile-uuid.tar.gz

# The collection's libraries, at the releases `channels.scm' pins: the prelude
# and the SQL builders the repositories are written with, the logging the
# server writes every line through, the tokens a session is sealed with, the
# components the pages are built from, and the Org reader the about page is
# parsed with.
ADD https://github.com/jjba23/hygguile/archive/refs/tags/v2.10.2.tar.gz /tmp/hygguile.tar.gz
ADD https://github.com/jjba23/kracht/archive/refs/tags/v0.4.9.tar.gz /tmp/kracht.tar.gz
ADD https://github.com/jjba23/scriba/archive/refs/tags/v1.2.1.tar.gz /tmp/scriba.tar.gz
ADD https://github.com/jjba23/bewaking/archive/refs/tags/v3.0.1.tar.gz /tmp/bewaking.tar.gz
ADD https://github.com/jjba23/orgwebalchemy/archive/refs/tags/v1.3.14.tar.gz /tmp/orgwebalchemy.tar.gz
RUN set -eu; \
    echo "1b968a5c61abc374f35fbaf9d30eab472f432138839690d35de450393c504b12  /tmp/hygguile.tar.gz" \
      | sha256sum -c -; \
    echo "a00fd051e528effa855d349f84b11a2ff2d24fefd77af93e54f413075e71cf6f  /tmp/kracht.tar.gz" \
      | sha256sum -c -; \
    echo "19ef79c48e5c2ec8d3515dab86335882d297de51aaef06cfbc009182527ee1f8  /tmp/scriba.tar.gz" \
      | sha256sum -c -; \
    echo "875580263c49102819a981c065ce62d84b786472fcd4b92439da8cb5eade9395  /tmp/bewaking.tar.gz" \
      | sha256sum -c -; \
    echo "b4491b7a8014b2bb138c29131eed737e4374d6478ac10704f849345acd48c512  /tmp/orgwebalchemy.tar.gz" \
      | sha256sum -c -; \
    for lib in hygguile kracht scriba bewaking orgwebalchemy; do \
      mkdir -p "/tmp/$lib"; \
      tar xzf "/tmp/$lib.tar.gz" -C "/tmp/$lib" --strip-components=1; \
      install -d "$GUILE_SITE/$lib"; \
      cp -r "/tmp/$lib/src/$lib/." "$GUILE_SITE/$lib/"; \
      rm -rf "/tmp/$lib" "/tmp/$lib.tar.gz"; \
    done; \
    for lib in uuid hygguile kracht scriba bewaking orgwebalchemy; do \
      cd "$GUILE_SITE"; \
      find "$lib" -name '*.scm' | while read -r file; do \
        mkdir -p "$GUILE_CCACHE/$(dirname "$file")"; \
        guild compile -L "$GUILE_SITE" \
          -o "$GUILE_CCACHE/${file%.scm}.go" "$GUILE_SITE/$file"; \
      done; \
    done; \
    guild compile -L "$GUILE_SITE" -o "$GUILE_CCACHE/redis.go" \
      "$GUILE_SITE/redis.scm"

# The migration tool the image applies a database's migrations with, at the
# release `channels.scm` pins.  Its launcher is a bash script that reads its
# modules and resources from the prefix it was installed into (`/usr`), so its
# interpreter is pointed at the `/bin/bash` Alpine installs and the paths are
# rewritten for the two directories under share/.
ADD https://github.com/jjba23/mutastructura/archive/refs/tags/v0.9.25.tar.gz /tmp/mutastructura.tar.gz
RUN set -eu; \
    echo "7a8ea5ed00540e2a7f4ac23441697d6320a70cad71f0cd746e1e1654993d0b02  /tmp/mutastructura.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/mutastructura; \
    tar xzf /tmp/mutastructura.tar.gz -C /tmp/mutastructura --strip-components=1; \
    install -d "$GUILE_SITE/mutastructura"; \
    cp -r /tmp/mutastructura/src/mutastructura/. "$GUILE_SITE/mutastructura/"; \
    install -D -m 0755 /tmp/mutastructura/scripts/mutastructura /usr/bin/mutastructura; \
    sed -i '1s|^#!/usr/bin/env \(.*\)$|#!/bin/\1|' /usr/bin/mutastructura; \
    sed -i 's|share/resources|share/mutastructura/resources|g' /usr/bin/mutastructura; \
    install -d /usr/share/mutastructura/resources; \
    cp -r /tmp/mutastructura/resources/. /usr/share/mutastructura/resources/; \
    rm -rf /tmp/mutastructura /tmp/mutastructura.tar.gz

# GNU Artanis, at the commit the project pins (the mirror of the Savannah
# repository; `channels.scm' carries the same commit).  Two lines are changed
# in it, because they are what this project expects of the framework:
#
#   - `(artanis db)' opens the SQLite file as `<name>.db' in the working
#     directory rather than under Artanis' own `prv/', which is where
#     `lucidplan.db' is and what a deployment backs up;
#   - `(artanis mvc model)' takes a `date-field' declaration's options as
#     options.
#
# And the patch beside this file, which `manifest.scm' has no counterpart for:
# the driver in this image is guile-dbi 3.3.0, whose SQLite driver calls a
# fetched row "symbol loaded" rather than "row fetched", so `(artanis db)'
# would otherwise throw on the first row of every query.
#
# Its configure.ac does not use automake, so autoreconf leaves the bundled
# build-aux/config.sub in place -- and that copy predates `-musl' triples, which
# is why the current one is copied in from automake before ./autogen.sh.
ADD https://github.com/NalaGinrut/artanis/archive/17b157db763e722c6d565c0e44d07dfe83f3d651.tar.gz /tmp/artanis.tar.gz
COPY packaging/container/artanis-db-rows-from-guile-dbi-3.patch /tmp/
RUN set -eu; \
    echo "fff1e383a95d8cb7f915c9ae115e15a48c117e3d717ec5e5f51fa311bc7a2065  /tmp/artanis.tar.gz" \
      | sha256sum -c -; \
    mkdir -p /tmp/artanis; \
    tar xzf /tmp/artanis.tar.gz -C /tmp/artanis --strip-components=1; \
    cd /tmp/artanis; \
    patch -p1 < /tmp/artanis-db-rows-from-guile-dbi-3.patch; \
    sed -i 's|(format #f "~a/prv/~a.sqlite3" (current-toplevel) dbname)|(string-append dbname ".db")|' artanis/db.scm; \
    sed -i 's|(apply date-field-handler (car opts) (cdr opts))|(apply date-field-handler name opts)|' artanis/mvc/model.scm; \
    cp /usr/share/automake-*/config.sub /usr/share/automake-*/config.guess build-aux/; \
    ./autogen.sh; \
    ./configure --prefix=/usr; \
    make -j"$(nproc)"; \
    make install; \
    rm -rf /tmp/artanis /tmp/artanis.tar.gz \
           /tmp/artanis-db-rows-from-guile-dbi-3.patch

# ----------------------------------------------------------------------
# Runtime
# ----------------------------------------------------------------------

FROM alpine:3.25 AS runtime

ARG VERSION=dev

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    HOME=/tmp

LABEL org.opencontainers.image.title="lucidplan" \
      org.opencontainers.image.description="Free and open project management for everyone" \
      org.opencontainers.image.url="https://github.com/jjba23/lucidplan" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${VERSION}"

# What the programs the server and its migrations are need: Guile itself, the
# two libraries Alpine packages, the shared libraries the built extensions link
# against, the `getopt` mutastructura's launcher reads its arguments with, and
# the sqlite3 CLI `init-db' sets WAL mode with.  `libargon2.so' is the name
# Artanis binds Argon2 by, and only the versioned library is in argon2-libs;
# musl carries C.UTF-8 and takes any other locale name as an alias of it, so
# there is no locale archive to install.
RUN apk add --no-cache \
      guile guile-json guile-gcrypt guile-readline \
      ca-certificates-bundle bash coreutils util-linux-misc \
      sqlite sqlite-libs \
      libltdl libcurl libgcrypt \
      nss nspr argon2-libs; \
    ln -sf libargon2.so.1 /usr/lib/libargon2.so

COPY --from=builder /usr/share/guile/site /usr/share/guile/site
COPY --from=builder /usr/lib/guile /usr/lib/guile
COPY --from=builder /usr/lib/libguile-dbi.so* /usr/lib/
COPY --from=builder /usr/lib/libguile-dbd-sqlite3.so* /usr/lib/
COPY --from=builder /usr/bin/art /usr/bin/art
COPY --from=builder /usr/bin/mutastructura /usr/bin/mutastructura
COPY --from=builder /usr/share/mutastructura /usr/share/mutastructura
COPY --from=builder /etc/artanis /etc/artanis
RUN ldconfig

WORKDIR /app

COPY . /app
COPY packaging/container/serve /app/serve

# The two files a deployment owns, linked into the checkout where the server
# looks for them: `env.scm' is loaded from the toplevel, and `lucidplan.db' is
# the database conf/production.conf names.  The links dangle until the state
# directory is mounted.
RUN set -eu; \
    chmod 0755 /app/serve; \
    ln -s /etc/lucidplan/env.scm /app/env.scm; \
    ln -s /etc/lucidplan/lucidplan.db /app/lucidplan.db

EXPOSE 50025

ENTRYPOINT ["/app/serve"]
