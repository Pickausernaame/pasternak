#!/bin/bash
# Clicks on pasternak.app/download and /github (site/src/worker.ts), from Workers Analytics Engine via cf.
#   scripts/site-stats.sh          last 30 days, by link and UTM source/medium/campaign and referring site
#   scripts/site-stats.sh 7        last 7 days
#   scripts/site-stats.sh 30 day   last 30 days, by link and day
# Bots and link previews are left out. Needs `cf auth login` (no tokens in the repo).
set -euo pipefail
cd "$(dirname "$0")/../site"
DAYS="${1:-30}"
[[ "$DAYS" =~ ^[0-9]+$ ]] || { echo "usage: $0 [days] [day]" >&2; exit 1; }
if [ "${2:-}" = "day" ]; then
    SQL="SELECT toDate(timestamp) AS day, blob1 AS link, SUM(_sample_interval) AS clicks
FROM pasternak_clicks WHERE timestamp > NOW() - INTERVAL '$DAYS' DAY AND blob7 = 'human'
GROUP BY day, link ORDER BY day DESC, link FORMAT TabSeparatedWithNames"
else
    SQL="SELECT blob1 AS link, blob2 AS source, blob3 AS medium, blob4 AS campaign, blob5 AS referrer,
SUM(_sample_interval) AS clicks
FROM pasternak_clicks WHERE timestamp > NOW() - INTERVAL '$DAYS' DAY AND blob7 = 'human'
GROUP BY link, source, medium, campaign, referrer ORDER BY link, clicks DESC FORMAT TabSeparatedWithNames"
fi
npx cf analytics-engine sql query --body "$SQL" | column -t -s $'\t'
