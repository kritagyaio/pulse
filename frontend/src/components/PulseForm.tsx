import { useState, type FormEvent } from "react";
import type { PulseInput } from "../types";

interface Props {
  onCreate: (input: PulseInput) => Promise<void>;
}

const MAX_MESSAGE = 280;

export function PulseForm({ onCreate }: Props) {
  const [author, setAuthor] = useState("");
  const [message, setMessage] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setError(null);
    setSubmitting(true);
    try {
      await onCreate({ author, message });
      setMessage("");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not send pulse");
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <form className="pulse-form" onSubmit={handleSubmit}>
      <div className="field-row">
        <label htmlFor="author">Your name</label>
        <input
          id="author"
          value={author}
          maxLength={60}
          placeholder="Ada Lovelace"
          onChange={(event) => setAuthor(event.target.value)}
          required
        />
      </div>

      <div className="field-row">
        <label htmlFor="message">Send a pulse</label>
        <textarea
          id="message"
          value={message}
          maxLength={MAX_MESSAGE}
          placeholder="What is happening right now?"
          rows={3}
          onChange={(event) => setMessage(event.target.value)}
          required
        />
        <span className="counter">
          {message.length}/{MAX_MESSAGE}
        </span>
      </div>

      {error && <p className="error">{error}</p>}

      <button type="submit" disabled={submitting}>
        {submitting ? "Sending..." : "Send pulse"}
      </button>
    </form>
  );
}
