# Build from the repository root: the server shares PaperplaneCore with the app.
#   docker build -f Server/Dockerfile -t paperplane-server .
FROM swift:6.4-noble AS build
WORKDIR /src
COPY Packages/PaperplaneKit Packages/PaperplaneKit
COPY Server Server
RUN swift build --package-path Server -c release --product paperplane-server --static-swift-stdlib \
    && bin="$(swift build --package-path Server -c release --show-bin-path)" \
    && mkdir /out \
    && cp "$bin/paperplane-server" /out/ \
    && find -L "$bin" -maxdepth 1 \( -name '*.resources' -o -name '*.bundle' \) -exec cp -R {} /out/ \;

FROM ubuntu:noble
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl tzdata libcurl4t64 libxml2 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --no-create-home --uid 10001 paperplane \
    && install -d -o paperplane /data
COPY --from=build /out /app
USER paperplane
ENV PAPERPLANE_DATA=/data PAPERPLANE_HOST=0.0.0.0 PAPERPLANE_PORT=8787
VOLUME /data
EXPOSE 8787
HEALTHCHECK --interval=60s --timeout=5s CMD curl -fsS http://127.0.0.1:8787/health || exit 1
ENTRYPOINT ["/app/paperplane-server"]
CMD ["serve"]
