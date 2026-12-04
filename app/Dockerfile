# syntax=docker/dockerfile:1
# Build estático em duas etapas: o binário final roda numa imagem distroless,
# sem shell, como usuário não-root (65532).
FROM golang:1.27-alpine AS build
ARG VERSION=dev
WORKDIR /src
COPY go.mod ./
COPY *.go ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w -X main.version=${VERSION}" -o /out/demo-app .

FROM gcr.io/distroless/static-debian13:nonroot
COPY --from=build /out/demo-app /demo-app
USER 65532:65532
EXPOSE 8080
# Sem HEALTHCHECK: quem checa a saúde é o kubelet, pelas probes do chart.
ENTRYPOINT ["/demo-app"]
