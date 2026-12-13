/**
 * Deliberately CPU-bound helper used by the load-testing endpoint.
 * It exists so we can demonstrate CPU-based Horizontal Pod Autoscaling with
 * real traffic instead of relying on fake screenshots.
 */
export function runCpuWork(iterations: number): number {
  let accumulator = 0;
  for (let i = 0; i < iterations; i += 1) {
    accumulator += Math.sqrt(i) % 7;
  }
  return Math.round(accumulator);
}

export function clampIterations(value: unknown): number {
  const parsed = Number(value ?? 50_000);
  if (!Number.isFinite(parsed)) {
    return 50_000;
  }
  return Math.min(Math.max(Math.floor(parsed), 1_000), 500_000);
}
