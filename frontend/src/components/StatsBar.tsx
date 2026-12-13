import { formatUptime } from "../format";
import type { Stats } from "../types";

interface Props {
  stats: Stats | null;
}

export function StatsBar({ stats }: Props) {
  return (
    <section className="stats" aria-label="Service statistics">
      <div className="stat">
        <span className="stat-value">{stats?.totalPulses ?? "—"}</span>
        <span className="stat-label">Total pulses</span>
      </div>
      <div className="stat">
        <span className="stat-value">{stats ? formatUptime(stats.uptimeSeconds) : "—"}</span>
        <span className="stat-label">Process uptime</span>
      </div>
      <div className="stat">
        <span className="stat-value">{stats?.version ?? "—"}</span>
        <span className="stat-label">Backend version</span>
      </div>
    </section>
  );
}
