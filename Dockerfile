# syntax=docker/dockerfile:1.7
#
# SRM Car Rentals — Next.js + Prisma.
#   docker build -t srm-app .                    → the web app (smallest image, the default target)
#   docker build --target migrator -t srm-migrate .  → one-off job that applies database migrations
#
ARG NODE_VERSION=22

# ---------------------------------------------------------------- base
FROM node:${NODE_VERSION}-bookworm-slim AS base
ENV PNPM_HOME=/pnpm \
    PATH=/pnpm:$PATH \
    NEXT_TELEMETRY_DISABLED=1
# openssl is needed by Prisma's query engine; ca-certificates for HTTPS calls (payments, maps, reviews)
RUN apt-get update \
 && apt-get install -y --no-install-recommends openssl ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && corepack enable \
 && corepack prepare pnpm@9.15.0 --activate
WORKDIR /app

# ---------------------------------------------------------------- deps (all packages, for building)
FROM base AS deps
# The prisma folder + config must be here: `postinstall` runs `prisma generate`
COPY package.json pnpm-lock.yaml prisma.config.ts ./
COPY prisma ./prisma
RUN --mount=type=cache,id=pnpm-store,target=/pnpm/store \
    pnpm install --frozen-lockfile

# ---------------------------------------------------------------- builder
FROM base AS builder
COPY --from=deps /app/node_modules ./node_modules
COPY . .

# NEXT_PUBLIC_* values are written into the JavaScript at build time, so they are build arguments.
ARG NEXT_PUBLIC_APP_URL=https://srmcarrentals.com
ARG NEXT_PUBLIC_API_URL=https://srmcarrentals.com/api/v1
ENV NEXT_PUBLIC_APP_URL=$NEXT_PUBLIC_APP_URL \
    NEXT_PUBLIC_API_URL=$NEXT_PUBLIC_API_URL
# Placeholders so the build never needs the real database or secrets (they are only used at run time)
ENV DATABASE_URL="postgresql://build:build@localhost:5432/build" \
    DIRECT_DATABASE_URL="postgresql://build:build@localhost:5432/build" \
    JWT_ACCESS_SECRET="build-time-placeholder-access-secret-0000" \
    JWT_REFRESH_SECRET="build-time-placeholder-refresh-secret-000" \
    NODE_OPTIONS="--max-old-space-size=3072"
RUN pnpm build

# ---------------------------------------------------------------- migrator (applies migrations, then exits)
FROM builder AS migrator
CMD ["pnpm", "exec", "prisma", "migrate", "deploy"]

# ---------------------------------------------------------------- prisma-cli (only the migration tool, for the runner)
# The slim web-app image has no Prisma CLI. Platforms that run migrations inside the app image (Fly.io `release_command`,
# Render pre-deploy…) need it, so it is installed on its own here and copied across.
FROM base AS prisma-cli
ARG PRISMA_VERSION=6.19.3
WORKDIR /opt/prisma
RUN npm init -y >/dev/null 2>&1 && npm install --omit=dev --no-audit --no-fund prisma@${PRISMA_VERSION}

# ---------------------------------------------------------------- runner (the web app)
FROM node:${NODE_VERSION}-bookworm-slim AS runner
RUN apt-get update \
 && apt-get install -y --no-install-recommends openssl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
ENV NODE_ENV=production \
    NEXT_TELEMETRY_DISABLED=1 \
    PORT=3000 \
    HOSTNAME=0.0.0.0 \
    # keeps Node tidy inside a small container; raise it if the container has more memory
    NODE_OPTIONS="--max-old-space-size=768"
WORKDIR /app

# --create-home: tools such as npm need a writable home folder
RUN groupadd --system --gid 1001 nodejs && useradd --system --uid 1001 --gid nodejs --create-home nextjs

COPY --from=builder --chown=nextjs:nodejs /app/public ./public
COPY --from=builder --chown=nextjs:nodejs /app/.next/standalone ./
COPY --from=builder --chown=nextjs:nodejs /app/.next/static ./.next/static

# Database migrations can be run from this same image with:  migrate
COPY --from=prisma-cli --chown=nextjs:nodejs /opt/prisma /opt/prisma
COPY --chown=nextjs:nodejs prisma ./prisma
RUN printf '#!/bin/sh\ncd /app && exec /opt/prisma/node_modules/.bin/prisma migrate deploy --schema /app/prisma/schema.prisma "$@"\n' > /usr/local/bin/migrate \
 && chmod +x /usr/local/bin/migrate

USER nextjs
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:3000/robots.txt').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["node", "server.js"]
