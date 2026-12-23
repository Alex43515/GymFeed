<?php
declare(strict_types=1);

// Aggregates only in the report. No IP, raw user agent, URL or visitor ID.
ini_set('display_errors', '0');
date_default_timezone_set('Europe/Belgrade');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
function finish(int $code): void {
    http_response_code($code);
    exit;
}
if ($_SERVER['REQUEST_METHOD'] !== 'POST') finish(405);
if (($_SERVER['HTTP_SEC_FETCH_SITE'] ?? 'same-origin') !== 'same-origin') finish(403);
$origin = $_SERVER['HTTP_ORIGIN'] ?? '';
if ($origin !== 'https://gymfeed.io' &&
    !(PHP_SAPI === 'cli-server' && $origin === 'http://' . $_SERVER['HTTP_HOST'])) finish(403);
if ((int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 512) finish(413);
$raw = file_get_contents('php://input', false, null, 0, 513);
if ($raw === false || strlen($raw) > 512) finish(413);
$data = json_decode($raw, true);
$v2 = ($data['v'] ?? null) === 2;
if (!$v2 && strlen($raw) > 256) finish(413);
if (!is_array($data) || !isset($data['source'], $data['device'])) finish(400);
$source = $data['source'];
$device = $data['device'];
if (!in_array($source, ['tt_ad','tagged','tiktok','meta','referral','unknown','test'], true)
    || !in_array($device, ['ios','android','other'], true)) finish(400);
$allowed = ['seen_apple','seen_play','five_seconds','play','apple','home','help'];
if ($v2) {
    $events = $data['events'] ?? null;
    $first = $data['first'] ?? null;
    $layout = $data['layout'] ?? null;
    $browser = $data['browser'] ?? null;
    $id = $data['id'] ?? null;
    if (count($data) !== 8 || !is_string($id) || !preg_match('/^[0-9a-f]{32}$/D', $id)
        || !in_array($layout, ['dual2','dual1','unmarked'], true)
        || !in_array($first, ['both','play','apple','neither','unknown'], true)
        || !in_array($browser, ['tt','meta','other'], true)
        || !is_array($events) || !array_is_list($events)) finish(400);
    // Append only. Existing masks refer to these positions until their hour expires.
    $allowed = array_merge($allowed, ['both','input','hidden_after','returned',
        'history_load','empty_viewport','empty_targets','layout_fits','recovered','unresolved']);
    if (count($events) > count($allowed)) finish(400);
    foreach ($events as $event) if (!in_array($event, $allowed, true)) finish(400);
    $signals = array_fill_keys($events, true);
    if ($first !== 'unknown' && array_intersect($events, ['empty_viewport','empty_targets','layout_fits','recovered','unresolved'])) finish(400);
    if (isset($signals['layout_fits']) && !isset($signals['empty_viewport'])) finish(400);
    if (isset($signals['unresolved']) && !isset($signals['five_seconds'])) finish(400);
    if ($first === 'both') $signals['both'] = true;
    if (isset($signals['both']) || $first === 'play') $signals['seen_play'] = true;
    if (isset($signals['both']) || $first === 'apple') $signals['seen_apple'] = true;
    if (isset($signals['apple'], $signals['play'])
        || (isset($signals['hidden_after']) && !isset($signals['apple']) && !isset($signals['play']))
        || (isset($signals['returned']) && !isset($signals['hidden_after']))) finish(400);
} else {
    // Older tabs and cached pre-upgrade scripts keep their original daily counters.
    if (count($data) !== 4 || !isset($data['event'],$data['day'])
        || !in_array($data['event'], array_merge(['view'], $allowed), true)) finish(400);
    $day = $data['day'] === date('Y-m-d', strtotime('yesterday')) ? $data['day'] : date('Y-m-d');
}
umask(0077);
$dir = dirname(__DIR__, 2) . '/.gymfeed-download';
if (!is_dir($dir) && !@mkdir($dir, 0700) && !is_dir($dir)) finish(503);
$path = $v2 ? "$dir/funnel-v2.json" : "$dir/$day.json";
$lock = fopen("$dir/write.lock", 'c');
if (!$lock || !flock($lock, LOCK_EX)) finish(503);
$counts = is_file($path) ? json_decode(file_get_contents($path), true) : [];
if (!is_array($counts)) finish(503);
if (!$v2) {
    $event = $data['event'];
    $counts[$source][$device][$event] = 1 + ($counts[$source][$device][$event] ?? 0);
} else {
    // Keep aggregates and replay protection in the same atomic write. Only a digest
    // of the one-load random key and a compact bit mask survive between requests.
    $now = time();
    $hour = intdiv($now, 3600);
    $counts += ['rows'=>[], 'recent'=>[], 'since'=>date('d.m.Y. H:i:s', $now)];
    foreach ($counts['recent'] as $h => $_) if ($h < $hour - 1) unset($counts['recent'][$h]);
    // Keep the live rollup bounded without destroying older aggregates.
    $today = date('Y-m-d', $now);
    if (($counts['swept'] ?? '') !== $today) {
        $cutoff = date('Y-m-d', strtotime('-29 days', $now));
        $archive = [];
        foreach ($counts['rows'] as $bucket=>$values) {
            $date = substr($bucket, 0, 10);
            if ($date >= $cutoff) continue;
            $archive[$date][$bucket] = $values;
            unset($counts['rows'][$bucket]);
        }
        foreach ($archive as $date=>$values) {
            if (!preg_match('/^\d{4}-\d{2}-\d{2}$/D', $date)) finish(503);
            $past = json_encode($values);
            if ($past === false || file_put_contents("$path.archive.tmp", $past) !== strlen($past)
                || !rename("$path.archive.tmp", "$dir/v2-$date.json")) finish(503);
        }
        $counts['swept'] = $today;
    }
    $key = substr(hash('sha256', $id), 0, 32);
    $h = isset($counts['recent'][$hour-1][$key]) ? $hour-1 : $hour;
    $row = date('Y-m-d|H', $h * 3600) . "|$layout|$source|$device|$browser";
    $fingerprint = substr(hash('sha256', "$row|$first"), 0, 12);
    $prior = $counts['recent'][$h][$key] ?? null;
    if ($prior && $prior[0] !== $fingerprint) finish(400);
    if (!$prior && count($counts['recent'][$h] ?? []) >= 10000) finish(429);
    $old = $prior[1] ?? 0;
    $mask = $old;
    foreach ($allowed as $i=>$name) if (isset($signals[$name])) $mask |= 1 << $i;
    if (($mask & (1 << array_search('play',$allowed))) && ($mask & (1 << array_search('apple',$allowed)))) finish(400);
    if ($prior && $mask === $old) finish(204);
    if (!$prior) {
        $counts['rows'][$row]['view'] = ($counts['rows'][$row]['view'] ?? 0) + 1;
        $counts['rows'][$row]["first_$first"] = ($counts['rows'][$row]["first_$first"] ?? 0) + 1;
    }
    foreach ($allowed as $i=>$name) {
        if (($mask ^ $old) & (1 << $i)) {
            $counts['rows'][$row][$name] = ($counts['rows'][$row][$name] ?? 0) + 1;
        }
    }
    $counts['recent'][$h][$key] = [$fingerprint, $mask];
}
$json = json_encode($counts);
if ($json === false || file_put_contents("$path.tmp", $json) !== strlen($json) || !rename("$path.tmp", $path)) finish(503);
fclose($lock);
finish(204);
