import cors from "cors";
import express, { type ErrorRequestHandler, type RequestHandler } from "express";
import { config } from "./config.js";
import { logger } from "./logger.js";
import { healthRouter } from "./routes/health.js";
import { apiRouter } from "./routes/pulses.js";

const requestLogger: RequestHandler = (req, res, next) => {
  const start = Date.now();
  res.on("finish", () => {
    logger.info("request completed", {
      method: req.method,
      path: req.path,
      status: res.statusCode,
      durationMs: Date.now() - start,
    });
  });
  next();
};

const errorHandler: ErrorRequestHandler = (error, _req, res, _next) => {
  const message = error instanceof Error ? error.message : String(error);
  logger.error("Unhandled request error", { error: message });
  res.status(500).json({ error: "internal server error" });
};

export function createApp(): express.Express {
  const app = express();
  app.disable("x-powered-by");

  app.use(cors({ origin: config.allowedOrigin === "*" ? true : config.allowedOrigin }));
  app.use(express.json({ limit: "16kb" }));
  app.use(requestLogger);

  app.use(healthRouter);
  app.use("/api", apiRouter);

  app.get("/", (_req, res) => {
    res.json({
      service: "matchpulse-backend",
      version: config.version,
      endpoints: ["/healthz", "/readyz", "/api/pulses", "/api/stats", "/api/compute"],
    });
  });

  app.use((_req, res) => {
    res.status(404).json({ error: "not found" });
  });
  app.use(errorHandler);

  return app;
}
