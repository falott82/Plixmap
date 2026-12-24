FROM node:26-alpine AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund
COPY . .
RUN npm run build

FROM node:26-alpine
WORKDIR /app
ENV NODE_ENV=production
RUN apk upgrade --no-cache
RUN npm install --global npm@12.2.3 --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force
COPY package*.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force
# Keep npm audit/outdated for the admin panel. npm 12.2.3 still bundles
# vulnerable dependencies; promzard is only needed by the unused init command.
RUN set -eu; \
    npm install --prefix /tmp/npm-security --install-strategy=nested --ignore-scripts --no-audit --no-fund \
        glob@15.0.10 minimatch@11.0.22 postcss-selector-parser@7.2.1 tar@8.2.0; \
    npm cache clean --force; \
    cli=/usr/local/lib/node_modules/npm; \
    rm -rf "$cli/lib/commands/init.js" "$cli/node_modules/init-package-json" "$cli/node_modules/promzard"; \
    for pkg in glob minimatch postcss-selector-parser tar; do \
        rm -rf "$cli/node_modules/$pkg"; \
        mv "/tmp/npm-security/node_modules/$pkg" "$cli/node_modules/$pkg"; \
    done; \
    rm -rf /tmp/npm-security; \
    npm audit --help >/dev/null; \
    npm outdated --help >/dev/null
COPY --from=builder /app/dist ./dist
COPY server ./server
COPY dbsetup.cjs ./dbsetup.cjs
RUN mkdir -p /app/data && chown -R node:node /app
# Drop root: the runtime writes only to /app/data (owned by node above).
USER node
EXPOSE 8787
HEALTHCHECK --interval=15s --timeout=5s --start-period=30s --retries=3 \
    CMD node -e "fetch('http://127.0.0.1:8787/api/health/ready').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"
CMD ["sh", "-c", "node ./dbsetup.cjs && exec node server/index.cjs"]
