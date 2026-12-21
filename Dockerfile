# The pinned PHP image selects the stable Alpine branch for both architectures.
FROM php:8.5.14-fpm-alpine3.24@sha256:b572e5f3b5aed06301919cdff705f1ce8e26a2f80cba4ae2533b9a81829cfdd0 AS php-base

# Refresh inherited packages for both the extension builder and runtime.
RUN apk upgrade --no-cache

FROM php-base AS build-deps

ARG TARGETARCH
RUN --mount=type=bind,source=packages/${TARGETARCH}/build.lock,target=/tmp/packages.lock \
  xargs -r apk add --no-cache --virtual .build-deps < /tmp/packages.lock

FROM build-deps AS extensions

RUN set -eux; \
  docker-php-ext-configure gd \
    --with-webp \
    --with-freetype \
    --with-jpeg \
  ; \
  \
  docker-php-ext-install -j "$(nproc)" \
    bcmath \
    bz2 \
    calendar \
    exif \
    gd \
    gmp \
    intl \
    ldap \
    mysqli \
    pcntl \
    pdo_mysql \
    soap \
    sockets \
    tidy \
    xsl \
    zip \
  ; \
  \
  for extension in \
    apcu-5.1.28 \
    ast-1.1.4 \
    ds-2.0.0 \
    event-4.0.2 \
    igbinary-3.2.17RC1 \
    imagick-3.8.1 \
    mcrypt-1.0.9 \
    memcached-3.4.0 \
    oauth-2.0.10 \
    pcov-1.0.12 \
    redis-6.3.0 \
    uploadprogress-2.0.2 \
    uuid-1.3.0 \
    yaml-2.3.0 \
    channel://pecl.php.net/xmlrpc-1.0.0RC3 \
  ; do \
    module="${extension##*/}"; \
    module="${module%%-*}"; \
    attempt=1; \
    until pecl install "$extension" && test -f "$(php-config --extension-dir)/$module.so"; do \
      if [ "$attempt" -ge 3 ]; then \
        echo "Failed to install PHP extension: $extension" >&2; \
        exit 1; \
      fi; \
      attempt=$((attempt + 1)); \
      sleep 5; \
    done; \
  done; \
  docker-php-ext-enable \
    apcu \
    ast \
    ds \
    event \
    igbinary \
    imagick \
    mcrypt \
    memcached \
    oauth \
    pcov \
    redis \
    uploadprogress \
    uuid \
    yaml \
    xmlrpc \
  ; \
  mv /usr/local/etc/php/conf.d/docker-php-ext-event.ini /usr/local/etc/php/conf.d/z-docker-php-ext-event.ini

FROM php-base AS runtime-deps

ARG TARGETARCH
RUN --mount=type=bind,source=packages/${TARGETARCH}/runtime.lock,target=/tmp/packages.lock \
  xargs -r apk add --no-cache < /tmp/packages.lock

FROM runtime-deps AS runtime

# Only compiled modules and their ini files cross the stage boundary.
COPY --from=extensions /usr/local/lib/php/extensions/ /usr/local/lib/php/extensions/
COPY --from=extensions /usr/local/etc/php/conf.d/ /usr/local/etc/php/conf.d/

RUN mv /usr/local/etc/php/php.ini-production /usr/local/etc/php/php.ini && \
  rm /usr/local/etc/php-fpm.d/*docker*.conf

COPY config/nginx-general.conf /etc/nginx/nginx.conf
COPY config/nginx-site.conf /etc/nginx/conf.d/default.conf
COPY config/php-fpm-custom.conf /usr/local/etc/php-fpm.d/zzz-custom.conf
COPY config/php-custom.ini /usr/local/etc/php/conf.d/zzz-custom.ini
COPY config/supervisord.conf /etc/supervisor/conf.d/supervisord.conf
COPY scripts/docker-entrypoint.sh /docker-entrypoint.sh

# set default UID and GID for www-data to 1000
# override these with PUID and PGID environment variables
RUN usermod -u 1000 www-data && \
  groupmod -g 1000 www-data && \
  chown www-data:www-data /home/www-data && \
  chown -R www-data:www-data /var/www

# Install Composer
COPY --from=composer:2.11.4@sha256:e9b7acaf51666397cca0df2e570b7e1bf01a3bb8154737244025b6e215baaa0e /usr/bin/composer /usr/local/bin/composer

# Fail the build if an extension or one of its runtime libraries is missing.
RUN php -r 'foreach (explode(" ", "bcmath bz2 calendar exif gd gmp intl ldap mysqli pcntl pdo_mysql soap sockets tidy xsl zip apcu ast ds event igbinary imagick mcrypt memcached oauth pcov redis uploadprogress uuid yaml xmlrpc") as $extension) { if (!extension_loaded($extension)) { fwrite(STDERR, "Missing PHP extension: $extension\n"); exit(1); } }'

WORKDIR /var/www/html
ENTRYPOINT ["/docker-entrypoint.sh"]
CMD ["/usr/bin/supervisord","-c","/etc/supervisor/conf.d/supervisord.conf"]
EXPOSE 8080

# vim:set ft=dockerfile:
