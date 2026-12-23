# GymFeed download metrics

The static page keeps its two store links. The local script sends small same-origin POSTs to /download/count.php. A first-party counter stores aggregates in .gymfeed-download alongside public_html. The legacy daily files are read separately. Use PHP 8.1+ with permission to write there. The site upload includes the download directory. Do not put the data directory, authentication material or sample counts in public_html or Git.

## Private report

Serve /download/report.php over HTTPS. Provision a random 32-byte key encoded as 64 hexadecimal characters through a secure channel. Put only the SHA-256 digest of the exact hexadecimal text, without a newline in the hash input, in .gymfeed-download/access.sha256. Use permissions 0700 on the directory and 0600 on the file. Missing or invalid configuration denies access. The report accepts the key via a POST form only. Rotate by replacing the digest. The readout covers the past 30 days by Belgrade date. Older daily totals remain outside the web root.

## Server redirects (dual2)

The two buttons use /download/go.php with a fixed store name. GET requests redirect even if the private aggregate file cannot be updated. The report reads out-YYYY-MM-DD.json files separately from client events and merges only non-overlapping metric names by hour. Repeated requests count again. Do not sum server redirects with first clicks. Requests can include automation. The Sec-Fetch-User signal is optional. HEAD, known preview and prefetch requests, DNT, GPC and explicit opt-outs are excluded from these counters.

For TikTok Promote use https://gymfeed.io/download/?utm_source=tiktok&utm_medium=paid_social and keep organic links separate. Nonempty ttclid or a TikTok source with paid_social, paid or cpc indicates an ad-tagged link. A tagged link can be shared. Only the coarse category reaches go.php. The Play referrer passes fixed campaign labels (gymfeed_tiktok_ads for ad-tagged traffic, gymfeed_download for other known sources). App Store links are unchanged. Neither counter can identify an installed app or connect an account to an ad. No historic visits are reclassified.

## Version 2

- The dual2 marker and versioned script URL separate new loads from dual1 and unmarked HTML. Old scripts keep using legacy counts. Earlier measurement combined layouts and cannot be split retroactively. Change the HTML marker and server allowlist together on a future redesign.
- One snapshot includes the first full-button pair in the visual viewport, cumulative milestones and a random per-document key. A snapshot can arrive out of order or more than once. The server merges signals under a lock, attributes them to the first received hour in Belgrade and preserves only the first store choice. No cross-load IDs, cookies, full URLs, IPs or raw user agents are stored by the counter.
- The page stops sending after one hour. The private funnel-v2.json holds the last 30 reporting days and a replay cache of digests and flags for the current and previous clock hour, pruned on writes. New page loads are capped at 10,000 per hour. Prior rollups move to v2-YYYY-MM-DD.json on the next active day. Only grouped counts reach the report. Hosting logs are separate.
- Every measured opening has one initial state (both buttons fully in frame, one, neither, or missing geometry). This is layout data, not proof a person saw the page. Later samples also check scroll, resize and font loading. Input records a trusted pointer or key event. A hidden page after a click and a later return can also result from tab switching. They do not establish a store opening or installation.
- Source tags and detected app browser are separate filters. Test traffic uses utm_source=gymfeed_check and stays out of all other views. Select the earlier measurement explicitly for legacy data.

## Reading the results

- Compare visible page loads with button visibility and the first store tap per page load. Filter by device first. Scrolling back, double-tapping and resuming the same document do not create additional first taps. Reloading creates a new page load.
- Five seconds means visible time before any store selection. Home and help clicks can overlap other events.
- The optional query parameter utm_source=tiktok or presence of ttclid identifies tagged links. Other TikTok traffic is inferred from the referring site or in-app browser. Stale links and missing source signals prevent exact paid attribution. Use a dedicated tagged URL for future ads and a separate URL for organic posts.
- The counters ignore hidden pages, DNT and GPC. Delivery is best effort. Automated traffic and blocked beacons can skew counts.
- Compare taps with store listings and first app launches separately. This report cannot confirm store openings, installs or unique users.

## Verification

Run node --test website/test/*.test.mjs with PHP on PATH or set PHP_BIN to the PHP executable. The tests use temporary files and a loopback listener. Verify the deployed page with both /download and /download/, confirm a 204 from count.php on a real page view, and compare the private report before and after one known click.

## Publishing the download page alone

A single push limited to this page, its tests and this website workflow deploys only download files. A manual run can select download_only. Configure GYMFEED_DOWNLOAD_REPORT_SHA256 on the production environment with the lowercase hex digest only. The original report key stays with the operator. Test with /download?utm_source=gymfeed_check and select Provera merenja in the report. These events are excluded from normal reports.
