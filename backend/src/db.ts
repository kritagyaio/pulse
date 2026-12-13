import { Pool } from "pg";
import { config } from "./config.js";
import { logger } from "./logger.js";

export const pool = new Pool({
  host: config.database.host,
  port: config.database.port,
  user: config.database.user,
  password: config.database.password,
  database: config.database.name,
  ssl: config.database.ssl ? { rejectUnauthorized: false } : undefined,
  max: Number(process.env.PGPOOL_MAX ?? "10"),
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 5_000,
});

pool.on("error", (error) => {
  logger.error("Unexpected database pool error", { error: error.message });
});

const SCHEMA = `
  CREATE TABLE IF NOT EXISTS pulses (
    id         SERIAL PRIMARY KEY,
    author     VARCHAR(60)  NOT NULL,
    message    VARCHAR(280) NOT NULL,
    created_at TIMESTAMPTZ  NOT NULL DEFAULT NOW()
  );
  CREATE INDEX IF NOT EXISTS idx_pulses_created_at ON pulses (created_at DESC);
`;

/**
 * Waits for PostgreSQL to accept connections, then creates the schema.
 * RDS can take a minute to become reachable after `terraform apply`, so we
 * retry with a delay instead of crashing the pod on the first failure.
 */
export async function initDb(retries = 10, delayMs = 3_000): Promise<void> {
  for (let attempt = 1; attempt <= retries; attempt += 1) {
    try {
      await pool.query(SCHEMA);
      logger.info("Database schema ready");
      return;
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      logger.warn("Database not ready yet", { attempt, retries, error: message });
      if (attempt === retries) {
        throw error;
      }
      await new Promise((resolve) => setTimeout(resolve, delayMs));
    }
  }
}

export async function checkDb(): Promise<boolean> {
  try {
    await pool.query("SELECT 1");
    return true;
  } catch {
    return false;
  }
}
