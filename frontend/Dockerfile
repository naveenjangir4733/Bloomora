# ---------- Stage 1: dependencies & build ----------
FROM node:22-alpine AS build

WORKDIR /app
# Uses the pnpm version pinned in package.json "packageManager"
RUN corepack enable

# pnpm-workspace.yaml carries `allowBuilds` (esbuild etc.) — without it native builds are skipped.
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile

COPY . .
RUN pnpm build

# ---------- Stage 2: production runtime ----------
# Nitro's `.output` is self-contained: no node_modules or pnpm needed at runtime.
FROM node:22-alpine AS production

WORKDIR /app
ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3000

COPY --from=build --chown=node:node /app/.output ./.output

# Never run the app as root
USER node

EXPOSE 3000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT}/" > /dev/null || exit 1

# NUXT_PUBLIC_API_BASE_URL is read at runtime, so one image works for every environment.
CMD ["node", ".output/server/index.mjs"]
