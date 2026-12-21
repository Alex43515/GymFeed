# GymFeed download metrics

The static page keeps its two store links. The local script sends small same-origin POSTs to /download/count.php. A first-party counter stores one daily file under .gymfeed-download alongside public_html. Use PHP 8.1+ with permission to write there. The site upload includes the download directory. Do not put the data directory, authentication material or sample counts in public_html or Git.

## Private report

Serve /download/report.php over HTTPS. Provision a random 32-byte key encoded as 64 hexadecimal characters through a secure channel. Put only the SHA-256 digest of the exact hexadecimal text, without a newline in the hash input, in .gymfeed-download/access.sha256. Use permissions 0700 on the directory and 0600 on the file. Missing or invalid configuration denies access. The report accepts the key via a POST form only. Rotate by replacing the digest. The readout covers the past 30 days by Belgrade date. Older daily totals remain outside the web root.

## Reading the results

- Compare visible page loads with full store-name visibility and the first store tap per page load. Filter by device first. Scrolling back, double-tapping and resuming the same document do not create additional first taps. Reloading creates a new page load.
- Five seconds means visible time before any store selection. Home and help clicks can overlap other events.
- The optional query parameter utm_source=tiktok or presence of ttclid identifies tagged links. Other TikTok traffic is inferred from the referring site or in-app browser. Stale links and missing source signals prevent exact paid attribution. Use a dedicated tagged URL for future ads and a separate URL for organic posts.
- Requests contain only a date, a device group, a source group and an event name. No cookies or visitor identifiers are created. Hosting logs are separate. The counters ignore hidden pages, DNT and GPC. Delivery is best effort. Automated traffic and blocked beacons can skew counts.
- Compare taps with store listings and first app launches separately. This report cannot confirm store openings, installs or unique users.

## Verification

Run node --test website/test/*.test.mjs with PHP on PATH or set PHP_BIN to the PHP executable. The tests use temporary files and a loopback listener. Verify the deployed page with both /download and /download/, confirm a 204 from count.php on a real page view, and compare the private report before and after one known click.

## Publishing the download page alone

A single push limited to this page, its tests and this website workflow deploys only download files. A manual run can select download_only. Configure GYMFEED_DOWNLOAD_REPORT_SHA256 on the production environment with the lowercase hex digest only. The original report key stays with the operator. Test with /download?utm_source=gymfeed_check and select Provera merenja in the report. These events are excluded from normal reports.
