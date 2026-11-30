# ---------- Stage 1: dependencies & build ----------
FROM node:22-alpine AS build

WORKDIR /app
# Uses the pnpm version pinned in package.json "packageManager"
RUN corepack enable

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile

COPY tsconfig.json tsup.config.ts ./
COPY src ./src
RUN pnpm build

# ---------- Stage 2: production runtime ----------
FROM node:22-alpine AS production

WORKDIR /app
ENV NODE_ENV=production
RUN corepack enable

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --prod --frozen-lockfile --ignore-scripts

COPY --from=build /app/dist ./dist

# Never run the app as root
USER node

EXPOSE 5000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT:-5000}${API_PREFIX:-/api/v1}/health" > /dev/null || exit 1

# Apply pending migrations (idempotent, transactional), then hand PID 1 to the server for clean signals.
CMD ["sh", "-c", "node dist/db/migrate.js && exec node dist/server.js"]
