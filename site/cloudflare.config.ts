import { bindings, defineConfig } from "cf/config";

export default defineConfig({
  worker: {
    name: "hotrepl-site",
    compatibilityDate: "2026-05-23",
    compatibilityFlags: ["nodejs_compat"],
    workersDev: false,
    domains: ["hotrepl.glockyco.com"],
    env: { ASSETS: bindings.assets() },
  },
});
