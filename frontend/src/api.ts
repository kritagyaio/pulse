import type { Pulse, PulseInput, Stats } from "./types";

// Empty by default: requests go to the same origin ("/api/...") and are
// proxied to the backend by Vite (dev) or nginx (production container).
const API_BASE = import.meta.env.VITE_API_BASE_URL ?? "";

async function request<T>(path: string, init?: RequestInit): Promise<T> {
  const response = await fetch(`${API_BASE}${path}`, {
    headers: { "Content-Type": "application/json" },
    ...init,
  });

  if (!response.ok) {
    const body = (await response.json().catch(() => null)) as { error?: string; errors?: string[] } | null;
    const detail = body?.errors?.join(", ") ?? body?.error ?? response.statusText;
    throw new Error(detail || `Request failed with status ${response.status}`);
  }

  return (await response.json()) as T;
}

export function fetchPulses(): Promise<{ pulses: Pulse[] }> {
  return request<{ pulses: Pulse[] }>("/api/pulses?limit=50");
}

export function fetchStats(): Promise<Stats> {
  return request<Stats>("/api/stats");
}

export function createPulse(input: PulseInput): Promise<{ pulse: Pulse }> {
  return request<{ pulse: Pulse }>("/api/pulses", {
    method: "POST",
    body: JSON.stringify(input),
  });
}
