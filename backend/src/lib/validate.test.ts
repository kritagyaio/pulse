import assert from "node:assert/strict";
import { test } from "node:test";
import { validatePulse } from "./validate.js";

test("accepts a valid pulse and trims whitespace", () => {
  const result = validatePulse({ author: "  Ada  ", message: "  first pulse  " });
  assert.equal(result.ok, true);
  if (result.ok) {
    assert.equal(result.value.author, "Ada");
    assert.equal(result.value.message, "first pulse");
  }
});

test("rejects a too-short author", () => {
  const result = validatePulse({ author: "A", message: "hello" });
  assert.equal(result.ok, false);
  if (!result.ok) {
    assert.match(result.errors.join(" "), /author/);
  }
});

test("rejects an empty message", () => {
  const result = validatePulse({ author: "Ada", message: "   " });
  assert.equal(result.ok, false);
  if (!result.ok) {
    assert.match(result.errors.join(" "), /message/);
  }
});

test("rejects a non-object body", () => {
  const result = validatePulse(null);
  assert.equal(result.ok, false);
});
