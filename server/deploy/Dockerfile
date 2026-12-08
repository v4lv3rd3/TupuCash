# Imagen del servidor de TupuCash. Se construye desde la raíz del repositorio:
#   docker build -f server/deploy/Dockerfile -t tupucash-server .

# El panel de administración (Flutter web, con el mismo aspecto que la app).
FROM ghcr.io/cirruslabs/flutter:3.50.1 AS web
WORKDIR /src
COPY packages/core packages/core
COPY app app
COPY server/tool server/tool
RUN server/tool/build_admin_web.sh /web/admin

FROM dart:3.14 AS build
WORKDIR /src
COPY packages/core/pubspec.yaml packages/core/
COPY server/pubspec.yaml server/pubspec.lock server/
RUN cd server && dart pub get
COPY packages/core packages/core
COPY server server
RUN cd server && dart pub get --offline && dart build cli -t bin/tupucash_server.dart -o /out

FROM debian:bookworm-slim
RUN useradd --system --uid 1000 --home-dir /data tupucash && mkdir /data && chown tupucash /data
COPY --from=build /out/bundle /opt/tupucash
COPY --from=web /web/admin /opt/tupucash/web/admin
ENV TUPUCASH_DATA=/data TUPUCASH_PORT=8443 TUPUCASH_ADMIN_PORT=8444 TUPUCASH_DOCKER=1
VOLUME /data
EXPOSE 8443 8444
USER tupucash
ENTRYPOINT ["/opt/tupucash/bin/tupucash_server"]
CMD ["serve"]
