# OpenResty with the OpenTelemetry nginx module (OTLP/HTTP).
#
# Built for the ART ui-app so the openresty proxy layer emits its own SERVER span
# and propagates W3C trace context to the gateway/applications. Both the nginx
# binary and the dynamic module are compiled from the same, --with-compat OpenResty
# source tree, so the module signature matches the binary.
#
# Image: ghcr.io/pedoc/openresty-otel:<openresty version>-bookworm
#   nginx module: /usr/local/openresty/nginx/modules/otel_ngx_module.so
#   exporter headers: OTEL_EXPORTER_OTLP_HEADERS (nginx `env` directive required)
#   authentication: Bearer/Basic via the standard OTLP headers env variable
ARG DEBIAN_IMAGE=debian:bookworm-slim

FROM ${DEBIAN_IMAGE} AS build
ARG OPENRESTY_VERSION=1.27.1.1
ARG NGINX_VERSION=1.27.1
ARG OTEL_CPP_VERSION=v1.18.0
ARG CONTRIB_COMMIT=60042e2e5a29167b6541c39bd19ca5b365ace6c2

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential autoconf automake libtool pkg-config \
      ca-certificates curl git python3 \
      cmake libcurl4-openssl-dev libpcre3-dev libpcre2-dev zlib1g-dev libssl-dev perl \
      libprotobuf-dev protobuf-compiler \
    && rm -rf /var/lib/apt/lists/*

# opentelemetry-cpp: static, PIC, OTLP/HTTP only (the module links it into the .so).
RUN git clone --depth 1 --recurse-submodules --shallow-submodules \
      --branch ${OTEL_CPP_VERSION} \
      https://github.com/open-telemetry/opentelemetry-cpp.git /src/otel-cpp \
 && cmake -S /src/otel-cpp -B /src/otel-cpp/build \
      -DCMAKE_BUILD_TYPE=Release \
      -DWITH_OTLP_HTTP=ON -DWITH_OTLP_GRPC=OFF \
      -DWITH_PROMETHEUS=OFF -DWITH_ELASTICSEARCH=OFF \
      -DBUILD_TESTING=OFF -DWITH_EXAMPLES=OFF -DWITH_FUNC_TESTS=OFF \
      -DOPENTELEMETRY_INSTALL=ON -DCMAKE_CXX_STANDARD=17 \
      -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
 && cmake --build /src/otel-cpp/build -j"$(nproc)" \
 && cmake --install /src/otel-cpp/build --prefix /opt/otel-cpp

# OpenResty compiled with --with-compat (required for dynamic modules).
RUN curl -fsSL "https://openresty.org/download/openresty-${OPENRESTY_VERSION}.tar.gz" \
      | tar -xz -C /src \
 && cd "/src/openresty-${OPENRESTY_VERSION}" \
 && ./configure \
      --prefix=/usr/local/openresty \
      --with-compat \
      --with-http_ssl_module \
      --with-http_v2_module \
      --with-http_realip_module \
      --with-http_stub_status_module \
 && make -j"$(nproc)" \
 && make install

# Module: compiled against the nginx source tree configured by OpenResty above, so
# ngx_auto_config.h matches the server binary exactly.
COPY docker/nginx.cmake /patch/nginx.cmake
RUN git clone https://github.com/open-telemetry/opentelemetry-cpp-contrib.git /src/contrib \
 && cd /src/contrib && git checkout ${CONTRIB_COMMIT} \
 && cp /patch/nginx.cmake instrumentation/nginx/nginx.cmake \
 && sed -i 's/^add_dependencies(otel_ngx_module project_nginx)/if (NOT DEFINED NGINX_SOURCE_DIR)\n  add_dependencies(otel_ngx_module project_nginx)\nendif()/' instrumentation/nginx/CMakeLists.txt \
 && cmake -S instrumentation/nginx -B /src/otel-nginx \
      -DCMAKE_BUILD_TYPE=Release \
      -DNGINX_WITH_COMPAT=ON \
      -DNGINX_VERSION=${NGINX_VERSION} \
      -DNGINX_SOURCE_DIR="/src/openresty-${OPENRESTY_VERSION}/build/nginx-${NGINX_VERSION}" \
      -DCMAKE_PREFIX_PATH=/opt/otel-cpp \
      -DCMAKE_INSTALL_PREFIX=/opt/otel-nginx \
 && cmake --build /src/otel-nginx -j"$(nproc)" \
 && cmake --install /src/otel-nginx

FROM ${DEBIAN_IMAGE}
RUN apt-get update && apt-get install -y --no-install-recommends \
      libstdc++6 libcurl4 libssl3 zlib1g libpcre2-8-0 libprotobuf32 tzdata ca-certificates curl \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /usr/local/openresty /usr/local/openresty
COPY --from=build /opt/otel-nginx/otel_ngx_module.so /usr/local/openresty/nginx/modules/otel_ngx_module.so

RUN ln -sf /usr/local/openresty/bin/openresty /usr/bin/openresty \
 && mkdir -p /usr/local/openresty/nginx/logs /var/run/openresty /var/log/nginx \
 # Workers run as nobody (OpenResty default); per-request log files and temp dirs
 # must be writable after the privilege drop.
 && chown -R 65534:65534 /var/log/nginx /var/run/openresty

ENV PATH=/usr/local/openresty/luajit/bin:/usr/local/openresty/nginx/sbin:/usr/local/openresty/bin:$PATH

STOPSIGNAL SIGQUIT
CMD ["/usr/local/openresty/bin/openresty", "-g", "daemon off;"]
