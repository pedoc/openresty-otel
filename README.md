# openresty-otel

OpenResty **1.27.1.1** compiled with `--with-compat` together with the
[OpenTelemetry nginx module](https://github.com/open-telemetry/opentelemetry-cpp-contrib/tree/main/instrumentation/nginx)
(OTLP/HTTP), so the nginx proxy layer can emit its own SERVER span and propagate W3C
trace context.

Built for the ART ui-app: the official OpenResty image does not ship this module, and
compiling it as a dynamic module against vanilla nginx fails inside OpenResty because
the configure signatures differ. Both the server binary and the module are therefore
compiled from the same OpenResty source tree.

## Image

```
ghcr.io/pedoc/openresty-otel:1.27.1.1-bookworm
```

Contents:

- `/usr/local/openresty` — OpenResty 1.27.1.1 (same layout as the official image)
- `/usr/local/openresty/nginx/modules/otel_ngx_module.so` — load with
  `load_module modules/otel_ngx_module.so;` in the main context
- `/usr/bin/openresty` symlink

## Usage

```nginx
load_module modules/otel_ngx_module.so;

# Export headers: the OTLP/HTTP exporter reads the standard env variable.
env OTEL_EXPORTER_OTLP_HEADERS;

http {
  opentelemetry_service_name "ui-app";
  opentelemetry_otlp_traces_endpoint "http://jaeger:4318/v1/traces";

  server {
    location /api/ {
      opentelemetry_propagate;
      proxy_pass http://apisix:9080/api/;
    }
  }
}
```

`OTEL_EXPORTER_OTLP_HEADERS` uses the OpenTelemetry spec format
(`key=value,key2=value2`, values URL-encoded), e.g.
`Authorization=Basic%20YXJ0OkFydF9wYXNz`.

## Build

`Dockerfile` is built by GitHub Actions on push to `main`; tags follow the OpenResty
version (`1.27.1.1-bookworm`) plus `latest`. The GitHub Container Registry package must
be public for anonymous pulls; otherwise pull with a GHCR token.
