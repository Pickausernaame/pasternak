import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig } from "vite";

// The site's pages are docs/ as is; scripts/deploy-site.sh points SITE_DIR at a copy holding only
// git-tracked files, so nothing untracked is ever published.
export default defineConfig({
  publicDir: process.env.SITE_DIR ?? "../docs",
  plugins: [cloudflare()],
});
