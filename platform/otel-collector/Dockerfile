# Coletor OpenTelemetry da plataforma. A imagem oficial não tem shell nem cliente HTTP; o busybox entra só para o
# healthcheck (wget no health_check do coletor). A pasta do checkpoint já nasce do usuário do coletor (10001), para o
# volume novo herdar o dono.
FROM busybox:1.37.0-musl@sha256:f6a95d611e0a8780fabdb2aec43e31275b2720dfefa3e41b16835bfc42454478 AS tools
RUN mkdir -p /out/var/lib/otelcol

FROM otel/opentelemetry-collector-contrib:0.167.0@sha256:f563e1c93442c64c14b6922c9ec92ef611b74af509987e17014e685d64f2b8d0
COPY --from=tools /bin/busybox /bin/busybox
COPY --from=tools --chown=10001:0 /out/var/lib/otelcol /var/lib/otelcol
