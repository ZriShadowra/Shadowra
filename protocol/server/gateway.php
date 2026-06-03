<?php
declare(strict_types=1);

/**
 * Shadowra Gateway — resolves and proxies shadowra:// URIs for web clients.
 *
 * GET /gateway?uri=shadowra://shadowra.de/api/users/42
 *
 * Requires PHP 8.0+, ext-curl.
 */

const SHADOWRA_GW_VERSION = '1.0.0';

// ---------------------------------------------------------------------------
// CORS — open so any developer site can call this gateway
// ---------------------------------------------------------------------------
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, OPTIONS');
header('Access-Control-Allow-Headers: Authorization, X-Requested-With');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

header('Content-Type: application/json; charset=utf-8');

// ---------------------------------------------------------------------------
// Config
// ---------------------------------------------------------------------------
function sra_load_conf(): array
{
    $path = getenv('SHADOWRA_CONF') ?: '/etc/shadowra/shadowra-protocol.conf';
    $defaults = ['port' => 7700, 'tls' => true, 'timeout' => 15];
    if (!is_readable($path)) {
        return $defaults;
    }
    $ini = @parse_ini_file($path, true, INI_SCANNER_TYPED);
    if (!$ini) {
        return $defaults;
    }
    return [
        'port'    => (int)  ($ini['network']['default_port'] ?? 7700),
        'tls'     => (bool) ($ini['tls']['enabled'] ?? true),
        'timeout' => (int) (((int)($ini['network']['timeout_ms'] ?? 15000)) / 1000),
    ];
}

// ---------------------------------------------------------------------------
// Auth — prefer caller's Bearer token, fall back to server token file
// ---------------------------------------------------------------------------
function sra_token(): string
{
    $auth = $_SERVER['HTTP_AUTHORIZATION'] ?? '';
    if (str_starts_with($auth, 'Bearer ')) {
        return substr($auth, 7);
    }
    $home = $_SERVER['HOME'] ?? posix_getpwuid(posix_getuid())['dir'] ?? '/root';
    $file = $home . '/.shadowra/auth_token';
    return is_readable($file) ? trim((string) file_get_contents($file)) : '';
}

// ---------------------------------------------------------------------------
// URI parser — shadowra://host/namespace[/resource][?query][#fragment]
// ---------------------------------------------------------------------------
function sra_parse(string $uri): ?array
{
    $ok = preg_match(
        '~^shadowra://([^/?#]+)(?:/([^/?#]*)(?:/([^?#]*))?)?(?:\?([^#]*))?(?:#(.*))?$~',
        $uri,
        $m
    );
    if (!$ok) {
        return null;
    }
    return [
        'host'      => $m[1],
        'namespace' => $m[2] ?: 'app',
        'resource'  => $m[3] ?? '',
        'query'     => $m[4] ?? '',
        'fragment'  => $m[5] ?? '',
    ];
}

// ---------------------------------------------------------------------------
// HTTP proxy
// ---------------------------------------------------------------------------
function sra_proxy(string $url, string $token, int $timeout): array
{
    $ch = curl_init();
    $headers = ['User-Agent: shadowra-gateway/' . SHADOWRA_GW_VERSION];
    if ($token !== '') {
        $headers[] = "Authorization: Bearer {$token}";
    }
    curl_setopt_array($ch, [
        CURLOPT_URL            => $url,
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT        => $timeout,
        CURLOPT_FOLLOWLOCATION => true,
        CURLOPT_MAXREDIRS      => 3,
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_HTTPHEADER     => $headers,
    ]);
    $body   = (string) curl_exec($ch);
    $status = (int)    curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $error  = curl_error($ch);
    curl_close($ch);
    return ['status' => $status, 'body' => $body, 'error' => $error];
}

// ---------------------------------------------------------------------------
// Response helpers
// ---------------------------------------------------------------------------
function respond(array $payload, int $status = 200): void
{
    http_response_code($status);
    echo json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    exit;
}

function gw_error(string $msg, int $status = 400): void
{
    respond(['error' => $msg], $status);
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
$raw = trim($_GET['uri'] ?? '');
if ($raw === '') {
    gw_error('missing ?uri= parameter');
}

$p = sra_parse($raw);
if ($p === null) {
    gw_error('invalid shadowra:// URI');
}

$allowed_ns = ['app', 'api', 'stream', 'file', 'node', 'mesh'];
if (!in_array($p['namespace'], $allowed_ns, true)) {
    gw_error("unknown namespace: {$p['namespace']}");
}

$conf   = sra_load_conf();
$token  = sra_token();
$scheme = $conf['tls'] ? 'https' : 'http';
$port   = $conf['port'];

// Build the resolved HTTP/WS URL
$path = '/' . $p['namespace'];
if ($p['resource'] !== '') {
    $path .= '/' . $p['resource'];
}
$base_url = "{$scheme}://{$p['host']}:{$port}{$path}";
if ($p['query'] !== '') {
    $base_url .= '?' . $p['query'];
}

switch ($p['namespace']) {
    case 'app':
        // JS client will navigate the browser to this URL
        respond(['type' => 'redirect', 'url' => $base_url]);
        break;

    case 'file':
        // JS client triggers download from this URL
        respond(['type' => 'file', 'url' => $base_url]);
        break;

    case 'stream':
        // Return the WebSocket endpoint; JS client connects with its own WS client
        $ws_scheme = $conf['tls'] ? 'wss' : 'ws';
        $ws_url = "{$ws_scheme}://{$p['host']}:{$port}/stream";
        if ($p['resource'] !== '') {
            $ws_url .= '/' . $p['resource'];
        }
        if ($p['query'] !== '') {
            $ws_url .= '?' . $p['query'];
        }
        respond(['type' => 'stream', 'url' => $ws_url]);
        break;

    case 'api':
    case 'node':
    case 'mesh':
        $result = sra_proxy($base_url, $token, $conf['timeout']);
        if ($result['error'] !== '') {
            respond([
                'type'  => $p['namespace'],
                'url'   => $base_url,
                'error' => $result['error'],
            ], 502);
            break;
        }
        $data = json_decode($result['body'], true) ?? $result['body'];
        respond([
            'type'   => $p['namespace'],
            'url'    => $base_url,
            'status' => $result['status'],
            'data'   => $data,
        ]);
        break;
}
