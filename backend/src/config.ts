function readEnv(name: string, fallback: string): string {
  const value = process.env[name];
  return value === undefined || value === "" ? fallback : value;
}

export const config = {
  nodeEnv: readEnv("NODE_ENV", "development"),
  port: Number(readEnv("PORT", "8080")),
  version: readEnv("APP_VERSION", "dev"),
  allowedOrigin: readEnv("ALLOWED_ORIGIN", "*"),
  database: {
    host: readEnv("PGHOST", "localhost"),
    port: Number(readEnv("PGPORT", "5432")),
    user: readEnv("PGUSER", "matchpulse"),
    password: readEnv("PGPASSWORD", "matchpulse"),
    name: readEnv("PGDATABASE", "matchpulse"),
    ssl: readEnv("PGSSLMODE", "disable") === "require",
  },
};
