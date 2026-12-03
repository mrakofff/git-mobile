/** Entrypoint: load config, connect, migrate, serve the HTTP app. */
import { serve } from "@hono/node-server";
import { loadConfig } from "./config.js";
import { PgStore } from "./store.js";
import { ApnsClient, Http2ApnsHttp } from "./apns.js";
import { createApp } from "./app.js";
import { startSweeper } from "./sweeper.js";

const config = loadConfig();
const store = new PgStore(config.databaseURL);
await store.migrate();

const apns = config.apns
  ? new ApnsClient(config.apns, new Http2ApnsHttp())
  : null;
if (!apns) {
  console.warn(
    "[relay] APNS_* env incomplete: running without APNs delivery (health/test mode)"
  );
}

const publicBaseURL = (
  process.env.PUBLIC_BASE_URL ?? `http://localhost:${config.port}`
).replace(/\/+$/, "");
const app = createApp({
  store,
  apns,
  now: config.now,
  hookSecret: config.hookSecret,
  publicBaseURL,
});
const stopSweeper = startSweeper(store, config.now);

const server = serve({ fetch: app.fetch, port: config.port });
console.log(`[relay] listening on :${config.port}`);

for (const signal of ["SIGTERM", "SIGINT"] as const) {
  process.on(signal, () => {
    stopSweeper();
    server.close(() => {
      void store.close().finally(() => process.exit(0));
    });
  });
}
