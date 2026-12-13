export interface PulseInput {
  author: string;
  message: string;
}

export type ValidationResult =
  | { ok: true; value: PulseInput }
  | { ok: false; errors: string[] };

/**
 * Pure function: keeps request validation testable without a database.
 */
export function validatePulse(body: unknown): ValidationResult {
  const errors: string[] = [];
  const input = (body ?? {}) as Record<string, unknown>;

  const author = typeof input.author === "string" ? input.author.trim() : "";
  const message = typeof input.message === "string" ? input.message.trim() : "";

  if (author.length < 2 || author.length > 60) {
    errors.push("author must be between 2 and 60 characters");
  }

  if (message.length < 1 || message.length > 280) {
    errors.push("message must be between 1 and 280 characters");
  }

  if (errors.length > 0) {
    return { ok: false, errors };
  }

  return { ok: true, value: { author, message } };
}
