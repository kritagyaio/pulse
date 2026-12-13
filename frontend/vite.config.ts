import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// During local development Vite serves the UI and proxies API calls to the
// backend on :8080. In production, nginx does the same proxying (see nginx/).
export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      "/api": "http://localhost:8080",
      "/healthz": "http://localhost:8080",
      "/readyz": "http://localhost:8080",
    },
  },
  preview: {
    port: 4173,
  },
});
