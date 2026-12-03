# Build context = this directory (relay/). Railway: Root Directory = `relay`,
# so the repo-relative path is relay/Dockerfile (see README, "Railway setup").
#
# Base image pinned by digest (node:22-alpine, multi-arch index). Refresh with:
#   docker buildx imagetools inspect node:22-alpine

# Production dependencies only; own layer so source edits don't reinstall.
FROM node:22-alpine@sha256:1314fb30ec37592d5845e5a160d522c0e680972aa534549940b8d73bde88481a AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

FROM node:22-alpine@sha256:1314fb30ec37592d5845e5a160d522c0e680972aa534549940b8d73bde88481a
WORKDIR /app
ENV NODE_ENV=production
COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node package.json tsconfig.json ./
COPY --chown=node:node src ./src
USER node
EXPOSE 8080
# tsx (a production dependency) runs the TypeScript sources; node is PID 1
# and handles SIGTERM itself (graceful shutdown in src/index.ts).
CMD ["node", "--import", "tsx", "src/index.ts"]
