// pasternak.app: static pages from docs/, plus two counted redirects.
//   /download → the latest DMG on GitHub Releases
//   /github   → the repository
// Each click is one Analytics Engine data point: which link, UTM source/medium/campaign, the referring
// site and the country. No cookies, no IP addresses, nothing per person. UTM tags come from the link
// itself (/download?utm_source=…) or, for clicks on the site, from the page the visitor landed on
// (the browser sends that page as the Referer on same-site clicks).

interface Env {
  ASSETS: Fetcher;
  CLICKS: AnalyticsEngineDataset;
}

const targets: Record<string, string> = {
  "/download": "https://github.com/Pickausernaame/pasternak/releases/latest/download/Pasternak.dmg",
  "/github": "https://github.com/Pickausernaame/pasternak",
};

const utmKeys = ["utm_source", "utm_medium", "utm_campaign"] as const;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";
    const target = targets[path];
    if (!target) return env.ASSETS.fetch(request);

    let referrer: URL | null = null;
    try { referrer = new URL(request.headers.get("Referer") ?? ""); } catch {}
    const sameSite = referrer?.hostname.endsWith("pasternak.app") ?? false;
    const utm = utmKeys.map(k => (url.searchParams.get(k) ?? (sameSite ? referrer!.searchParams.get(k) : null) ?? "").slice(0, 100));
    const from = referrer && !sameSite ? referrer.hostname : sameSite ? "pasternak.app" : "";
    const country = (request as { cf?: { country?: string } }).cf?.country ?? "";

    // Bots and link previews follow links too; count them apart rather than not at all.
    const agent = request.headers.get("User-Agent") ?? "";
    const bot = /bot|crawl|spider|preview|slurp|facebookexternalhit|curl|wget/i.test(agent) ? "bot" : "human";

    try {
      env.CLICKS.writeDataPoint({ indexes: [path.slice(1)], blobs: [path.slice(1), ...utm, from, country, bot], doubles: [1] });
    } catch {}
    return Response.redirect(target, 302);
  },
} satisfies ExportedHandler<Env>;
