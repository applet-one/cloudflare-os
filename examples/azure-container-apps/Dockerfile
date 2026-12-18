FROM docker.io/cloudflare/workerd:1.20261217.1
WORKDIR /app
COPY config.capnp ./
COPY router/ ./router/
COPY backend/ ./backend/
COPY assets/ ./assets/
COPY --chown=65532:65532 data/ /data/
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/workerd", "serve", "--experimental", "/app/config.capnp"]
