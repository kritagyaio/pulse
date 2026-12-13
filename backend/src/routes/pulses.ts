import { Router } from "express";
import { config } from "../config.js";
import { pool } from "../db.js";
import { clampIterations, runCpuWork } from "../lib/compute.js";
import { validatePulse } from "../lib/validate.js";

export const apiRouter = Router();

apiRouter.get("/pulses", async (req, res, next) => {
  const requested = Number(req.query.limit ?? 20);
  const limit = Number.isFinite(requested) ? Math.min(Math.max(Math.floor(requested), 1), 100) : 20;

  try {
    const { rows } = await pool.query(
      "SELECT id, author, message, created_at FROM pulses ORDER BY created_at DESC LIMIT $1",
      [limit],
    );
    res.json({ pulses: rows });
  } catch (error) {
    next(error);
  }
});

apiRouter.post("/pulses", async (req, res, next) => {
  const result = validatePulse(req.body);
  if (!result.ok) {
    res.status(400).json({ errors: result.errors });
    return;
  }

  try {
    const { rows } = await pool.query(
      `INSERT INTO pulses (author, message)
       VALUES ($1, $2)
       RETURNING id, author, message, created_at`,
      [result.value.author, result.value.message],
    );
    res.status(201).json({ pulse: rows[0] });
  } catch (error) {
    next(error);
  }
});

apiRouter.get("/stats", async (_req, res, next) => {
  try {
    const { rows } = await pool.query("SELECT COUNT(*)::int AS total FROM pulses");
    res.json({
      totalPulses: rows[0]?.total ?? 0,
      uptimeSeconds: Math.floor(process.uptime()),
      version: config.version,
    });
  } catch (error) {
    next(error);
  }
});

// CPU work for the autoscaling demo. See docs/OPERATIONS.md.
apiRouter.get("/compute", (req, res) => {
  const iterations = clampIterations(req.query.iterations);
  const start = process.hrtime.bigint();
  const checksum = runCpuWork(iterations);
  const durationMs = Number(process.hrtime.bigint() - start) / 1_000_000;

  res.json({
    iterations,
    checksum,
    durationMs: Math.round(durationMs * 100) / 100,
  });
});
