FROM node:22-alpine AS test
WORKDIR /app
COPY package.json ./
RUN npm install
COPY . .
# The container image must build without a live database.
RUN npm test

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY package.json ./
RUN npm install --omit=dev
COPY . .
EXPOSE 8080
CMD ["npx", "tsx", "src/index.ts"]
