import { Router } from "express";
import { checkDb } from "../db.js";

export const healthRouter = Router();

// Liveness: is the process alive? Does not touch the database.
healthRouter.get("/healthz", (_req, res) => {
  res.json({ status: "ok" });
});

// Readiness: can this pod actually serve traffic? Checks PostgreSQL.
healthRouter.get("/readyz", async (_req, res) => {
  const databaseUp = await checkDb();
  res.status(databaseUp ? 200 : 503).json({
    status: databaseUp ? "ready" : "not-ready",
    database: databaseUp ? "up" : "down",
  });
});
