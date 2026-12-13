import http from "k6/http";
import { check, sleep } from "k6";

// Ramp up, hold load, then ramp down. The CPU-heavy /api/compute endpoint is
// what pushes the backend past its HPA threshold; the normal read/write
// traffic keeps the database and nginx in the path too.
export const options = {
  stages: [
    { duration: "30s", target: 20 },
    { duration: "90s", target: 80 },
    { duration: "30s", target: 0 },
  ],
  thresholds: {
    http_req_failed: ["rate<0.05"],
    http_req_duration: ["p(95)<1500"],
  },
};

const BASE_URL = __ENV.BASE_URL || "http://localhost:8080";

export default function () {
  const compute = http.get(`${BASE_URL}/api/compute?iterations=120000`);
  check(compute, {
    "compute returns 200": (response) => response.status === 200,
  });

  const list = http.get(`${BASE_URL}/api/pulses?limit=10`);
  check(list, {
    "list returns 200": (response) => response.status === 200,
  });

  // A little write traffic so the database is exercised too.
  if (Math.random() < 0.2) {
    const created = http.post(
      `${BASE_URL}/api/pulses`,
      JSON.stringify({
        author: "load-test",
        message: `Synthetic pulse at ${new Date().toISOString()}`,
      }),
      { headers: { "Content-Type": "application/json" } },
    );
    check(created, {
      "create returns 201": (response) => response.status === 201,
    });
  }

  sleep(0.2);
}
