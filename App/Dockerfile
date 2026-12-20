# Aplicacion web y dashboard (Node.js 22, node-oracledb en modo thin: sin Instant Client)
FROM node:22-alpine

ENV NODE_ENV=production \
    TZ=America/La_Paz
RUN apk add --no-cache tzdata

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY src ./src
COPY views ./views
COPY public ./public

# Nunca correr como root dentro del contenedor
USER node
EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
  CMD wget -qO- http://127.0.0.1:3000/salud || exit 1

CMD ["node", "src/servidor.js"]
