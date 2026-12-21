<?php
declare(strict_types=1);

// Fixed-size aggregate counters only. No visitor IDs, click IDs, URLs or raw user agents.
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
if ((int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 256) finish(413);
$data = json_decode(file_get_contents('php://input', false, null, 0, 257), true);
if (!is_array($data) || count($data) !== 4 || !isset($data['event'], $data['source'], $data['device'], $data['day'])) finish(400);
$event = $data['event'];
$source = $data['source'];
$device = $data['device'];
if (!in_array($event, ['view','seen_apple','seen_play','five_seconds','play','apple','home','help'], true)
    || !in_array($source, ['tagged','tiktok','referral','unknown','test'], true)
    || !in_array($device, ['ios','android','other'], true)) finish(400);

$day = $data['day'] === date('Y-m-d', strtotime('yesterday')) ? $data['day'] : date('Y-m-d');
umask(0077);
$dir = dirname(__DIR__, 2) . '/.gymfeed-download';
if (!is_dir($dir) && !@mkdir($dir, 0700) && !is_dir($dir)) finish(503);
$path = "$dir/$day.json";
$lock = fopen("$dir/write.lock", 'c');
if (!$lock || !flock($lock, LOCK_EX)) finish(503);
$counts = is_file($path) ? json_decode(file_get_contents($path), true) : [];
if (!is_array($counts)) finish(503);
$counts[$source][$device][$event] = 1 + ($counts[$source][$device][$event] ?? 0);
$json = json_encode($counts);
if (file_put_contents("$path.tmp", $json) !== strlen($json) || !rename("$path.tmp", $path)) finish(503);
fclose($lock);
finish(204);
