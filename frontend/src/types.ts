export interface Pulse {
  id: number;
  author: string;
  message: string;
  created_at: string;
}

export interface PulseInput {
  author: string;
  message: string;
}

export interface Stats {
  totalPulses: number;
  uptimeSeconds: number;
  version: string;
}
