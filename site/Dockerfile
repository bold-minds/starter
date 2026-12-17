# The Astro site, built and run as its own Node program (the Node adapter, standalone mode), listening on 4321.
# compose.yaml builds it with the repo's root as the context, where package.json, the lock file and .npmrc are (the
# site is a workspace of the root's package.json); Dockerfile.dockerignore, beside this file, lets in those and site/.
# The build bundles the server's dependencies into dist (astro.config.mjs), so the image holds dist and Node alone.
# Base images are pinned by digest; bump one on purpose, never by a floating tag.
FROM node:22-alpine@sha256:4e5e4d771c83a7427bf92fa7706b43a3bb0e0374ff2583319a4af2e46e05e694 AS build
WORKDIR /app
COPY package.json package-lock.json .npmrc ./
COPY site/package.json site/
RUN npm ci --no-audit --no-fund
COPY site site
WORKDIR /app/site
RUN npx astro build

FROM node:22-alpine@sha256:4e5e4d771c83a7427bf92fa7706b43a3bb0e0374ff2583319a4af2e46e05e694
ENV NODE_ENV=production HOST=0.0.0.0 PORT=4321
WORKDIR /site
COPY --from=build /app/site/dist ./dist
USER node
EXPOSE 4321
CMD ["node", "dist/server/entry.mjs"]
