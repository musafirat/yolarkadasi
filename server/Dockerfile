FROM node:22-alpine
WORKDIR /app
COPY server.js ihbar.js yedek.js rota.js trafik.js ./
# Yedekler bu klasörde (docker-compose'da kalıcı birime bağlı).
RUN mkdir -p /data/yedek /data/trafik && chown node /data/yedek /data/trafik
USER node
EXPOSE 8080
CMD ["node", "server.js"]
