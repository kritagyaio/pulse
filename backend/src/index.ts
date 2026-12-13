import { createApp } from "./app.js";
import { config } from "./config.js";
import { initDb, pool } from "./db.js";
import { logger } from "./logger.js";

async function main(): Promise<void> {
  await initDb();

  const app = createApp();
  const server = app.listen(config.port, () => {
    logger.info("MatchPulse backend listening", {
      port: config.port,
      environment: config.nodeEnv,
      version: config.version,
    });
  });

  const shutdown = (signal: string): void => {
    logger.info("Shutdown signal received", { signal });
    server.close(() => {
      void pool.end().finally(() => process.exit(0));
    });
    // Do not hang forever if a connection refuses to close.
    setTimeout(() => process.exit(1), 10_000).unref();
  };

  process.on("SIGTERM", () => shutdown("SIGTERM"));
  process.on("SIGINT", () => shutdown("SIGINT"));
}

main().catch((error: unknown) => {
  const message = error instanceof Error ? error.message : String(error);
  logger.error("Fatal startup error", { error: message });
  process.exit(1);
});
