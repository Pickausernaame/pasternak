import { defineConfig } from "cf/config";

export default defineConfig({
  worker: {
    name: "pasternak",
    compatibilityDate: "2026-12-01",
    domains: ["pasternak.app", "www.pasternak.app"],
    workersDev: false,
    previewUrls: false,
    assets: { htmlHandling: "auto-trailing-slash", notFoundHandling: "404-page" },
  },
});
