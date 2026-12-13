import { timeAgo } from "../format";
import type { Pulse } from "../types";

interface Props {
  pulses: Pulse[];
}

export function PulseList({ pulses }: Props) {
  if (pulses.length === 0) {
    return (
      <div className="empty">
        <p>No pulses yet.</p>
        <span>Be the first to send one.</span>
      </div>
    );
  }

  return (
    <ul className="pulse-list">
      {pulses.map((pulse) => (
        <li key={pulse.id} className="pulse">
          <div className="pulse-meta">
            <span className="author">{pulse.author}</span>
            <span className="time">{timeAgo(pulse.created_at)}</span>
          </div>
          <p className="message">{pulse.message}</p>
        </li>
      ))}
    </ul>
  );
}
