<?php

require_once __DIR__ . '/../McpServer.php';

/**
 * POST /mcp: KoCourt for AI assistants (McpServer). JSON-RPC 2.0 in, JSON out; a notification gets
 * 202 with no body. No sign-in; each caller is rate-limited like the booking assistant.
 */
class McpController
{
    public function handle(): void
    {
        header('Content-Type: application/json');
        header('Cache-Control: no-store');
        if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
            // No server-sent stream: every answer comes back on the POST itself.
            http_response_code(405);
            header('Allow: POST');
            echo json_encode(['message' => 'POST JSON-RPC messages to this address.']);
            return;
        }
        if (!BookingAssist::allow('mcp|' . (string)($_SERVER['REMOTE_ADDR'] ?? ''), time())) {
            http_response_code(429);
            echo json_encode(['jsonrpc' => '2.0', 'id' => null, 'error' => ['code' => -32000, 'message' => 'Too many requests. Try again in a few minutes.']]);
            return;
        }
        $raw = (string)file_get_contents('php://input', false, null, 0, 65536);
        $msg = json_decode($raw, true);
        if (!is_array($msg)) {
            http_response_code(400);
            echo json_encode(['jsonrpc' => '2.0', 'id' => null, 'error' => ['code' => -32700, 'message' => 'Parse error']]);
            return;
        }
        $site = rtrim((string)(getenv('SITE_URL') ?: 'https://www.kocourt.com'), '/');
        $server = new McpServer(Database::getConnection(), DayBooking::now(), $site);
        // A batch (a list of messages) is answered with a list; notifications are left out of it.
        $batch = array_is_list($msg) && $msg !== [];
        $replies = array_values(array_filter(array_map(fn($m) => $server->handle($m), $batch ? $msg : [$msg])));
        if (!$replies) { http_response_code(202); return; }
        echo json_encode($batch ? $replies : $replies[0], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    }
}
