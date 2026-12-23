<?php
declare(strict_types=1);

// Store navigation must work without JavaScript or a writable counter.
ini_set('display_errors', '0');
date_default_timezone_set('Europe/Belgrade');
header('Cache-Control: private, no-store');
header('Referrer-Policy: no-referrer');
header('X-Robots-Tag: noindex, nofollow');
$method = $_SERVER['REQUEST_METHOD'];
if (!in_array($method, ['GET','HEAD'], true)) {
    header('Allow: GET, HEAD');
    http_response_code(405);
    exit;
}
$targets = [
    'play' => 'https://play.google.com/store/apps/details?id=com.flutterflow.gymfeedofficial',
    'apple' => 'https://apps.apple.com/app/id6480524639',
];
$store = $_GET['store'] ?? '';
if (!is_string($store) || !isset($targets[$store])) {
    http_response_code(400);
    exit;
}
$url = $targets[$store];
$src = $_GET['src'] ?? '';
$ua = $_SERVER['HTTP_USER_AGENT'] ?? '';
$browser = preg_match('~tiktok|musical_ly|bytedancewebview|trill/~i', $ua) ? 'tt'
    : (preg_match('~Instagram|FBAN|FBAV~i', $ua) ? 'meta' : 'other');
if (!in_array($src, ['tt_ad','tagged','tiktok','meta','referral','unknown','test','off'], true)) {
    $src = ['tt'=>'tiktok','meta'=>'meta','other'=>'unknown'][$browser];
}
$private = $src === 'off' || ($_SERVER['HTTP_DNT'] ?? '') === '1' || ($_SERVER['HTTP_SEC_GPC'] ?? '') === '1';
$purpose = ($_SERVER['HTTP_PURPOSE'] ?? '') . ' ' . ($_SERVER['HTTP_SEC_PURPOSE'] ?? '') . ' ' . ($_SERVER['HTTP_X_MOZ'] ?? '');
$probe = preg_match('~prefetch|prerender|preview~i', $purpose) || preg_match('~bot\b|crawler|spider|facebookexternalhit|linkpreview~i', $ua);
if (!$private && $store === 'play' && in_array($src, ['tt_ad','tagged','tiktok','meta','referral'], true)) {
    // Only fixed channel labels. Never pass through click IDs or arbitrary query strings.
    $ref = [
        'utm_source' => in_array($src, ['tt_ad','tagged','tiktok'], true) ? 'tiktok' : $src,
        'utm_campaign' => $src === 'tt_ad' ? 'gymfeed_tiktok_ads' : 'gymfeed_download',
    ];
    if ($src === 'tt_ad') $ref['utm_medium'] = 'paid_social';
    $url .= '&referrer=' . rawurlencode(http_build_query($ref, '', '&'));
}
header('Location: ' . $url, true, 302);
if ($private || $method !== 'GET' || $probe) exit;

function recordRedirect(string $row, string $store): void {
    umask(0077);
    $dir = dirname(__DIR__, 2) . '/.gymfeed-download';
    if (!is_dir($dir) && !@mkdir($dir, 0700) && !is_dir($dir)) return;
    $path = "$dir/out-" . substr($row, 0, 10) . '.json';
    $lock = @fopen("$dir/out.lock", 'c');
    if (!$lock) return;
    try {
        // Bound lock contention on the user-facing path.
        for ($i=0; !flock($lock, LOCK_EX | LOCK_NB); $i++) {
            if ($i >= 4) return;
            usleep(2000);
        }
        $counts = is_file($path) ? json_decode((string)file_get_contents($path), true) : [];
        if (!is_array($counts)) return;
        $metrics = ["server_$store"];
        if (($_SERVER['HTTP_SEC_FETCH_USER'] ?? '') === '?1') $metrics[] = 'server_activated';
        foreach ($metrics as $metric) {
            $counts[$row][$metric] = ($counts[$row][$metric] ?? 0) + 1;
        }
        $json = json_encode($counts);
        if ($json !== false && file_put_contents("$path.tmp", $json) === strlen($json)) rename("$path.tmp", $path);
    } finally {
        fclose($lock);
    }
}
try {
    $device = preg_match('~android~i', $ua) ? 'android' : (preg_match('~iphone|ipad|ipod~i', $ua) ? 'ios' : 'other');
    recordRedirect(date('Y-m-d|H') . "|dual2|$src|$device|$browser", $store);
} catch (Throwable $e) {
    error_log('GymFeed redirect counter unavailable');
}
