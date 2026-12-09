import { bindings, defineConfig } from "cf/config";

export default defineConfig({
  worker: {
    name: "pasternak",
    compatibilityDate: "2026-12-01",
    entrypoint: "./src/worker.ts",
    domains: ["pasternak.app", "www.pasternak.app"],
    workersDev: false,
    previewUrls: false,
    // Only the counted redirects run code; every other request is a static file.
    assets: { htmlHandling: "auto-trailing-slash", notFoundHandling: "404-page", runWorkerFirst: ["/download", "/download/", "/github", "/github/"] },
    env: {
      ASSETS: bindings.assets(),
      CLICKS: bindings.analyticsEngineDataset({ name: "pasternak_clicks" }),
    },
  },
});
