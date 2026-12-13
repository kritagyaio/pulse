import { useCallback, useEffect, useState } from "react";
import { createPulse, fetchPulses, fetchStats } from "./api";
import { PulseForm } from "./components/PulseForm";
import { PulseList } from "./components/PulseList";
import { StatsBar } from "./components/StatsBar";
import type { Pulse, PulseInput, Stats } from "./types";

export default function App() {
  const [pulses, setPulses] = useState<Pulse[]>([]);
  const [stats, setStats] = useState<Stats | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const refresh = useCallback(async () => {
    try {
      const [pulseResponse, statsResponse] = await Promise.all([fetchPulses(), fetchStats()]);
      setPulses(pulseResponse.pulses);
      setStats(statsResponse);
      setError(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not reach the backend");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void refresh();
    const interval = window.setInterval(() => void refresh(), 10_000);
    return () => window.clearInterval(interval);
  }, [refresh]);

  async function handleCreate(input: PulseInput) {
    await createPulse(input);
    await refresh();
  }

  return (
    <div className="app">
      <header className="hero">
        <div>
          <p className="eyebrow">Cloud-native demo · React · Node · PostgreSQL · EKS</p>
          <h1>MatchPulse</h1>
          <p className="subtitle">
            A tiny pulse feed that shows the frontend, API, database, autoscaling and
            observability pieces working together.
          </p>
        </div>
        <button className="refresh" type="button" onClick={() => void refresh()}>
          Refresh
        </button>
      </header>

      <StatsBar stats={stats} />

      {error && (
        <div className="banner" role="alert">
          {error}
        </div>
      )}

      <main className="layout">
        <section className="card">
          <h2>Send a pulse</h2>
          <PulseForm onCreate={handleCreate} />
        </section>

        <section className="card feed">
          <div className="feed-head">
            <h2>Latest pulses</h2>
            <span>{loading ? "Loading…" : `${pulses.length} shown`}</span>
          </div>
          <PulseList pulses={pulses} />
        </section>
      </main>

      <footer>
        MatchPulse · check <code>/api/stats</code> and <code>/healthz</code> while learning
        the deployment
      </footer>
    </div>
  );
}
