<?php

// KoCourt for AI assistants (McpServer): the JSON-RPC handshake, the tool list, errors, the confirm
// link's query and how words find kinds of business. The tools that read the database are tried
// against the local server by hand; none of them books or charges.

require_once __DIR__ . '/../src/McpServer.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$mcp = new McpServer(new PDO('sqlite::memory:'), '2027-01-02 10:00:00', 'https://example.test');

$init = $mcp->handle(['jsonrpc' => '2.0', 'id' => 1, 'method' => 'initialize', 'params' => ['protocolVersion' => '2025-03-26']]);
check($init['id'] === 1 && $init['result']['protocolVersion'] === '2025-03-26', 'initialize answers in the version the assistant asked for');
check(isset($init['result']['capabilities']['tools']) && $init['result']['serverInfo']['name'] === 'kocourt', 'it offers tools, as kocourt');
check(str_contains($init['result']['instructions'], 'cannot book'), 'the instructions say an assistant cannot book or pay');
check($mcp->handle(['jsonrpc' => '2.0', 'method' => 'notifications/initialized']) === null, 'a notification gets no reply');
check(($mcp->handle(['jsonrpc' => '2.0', 'id' => 'p', 'method' => 'ping'])['result'] ?? null) == new stdClass(), 'ping');

$tools = $mcp->handle(['jsonrpc' => '2.0', 'id' => 2, 'method' => 'tools/list'])['result']['tools'];
check(array_column($tools, 'name') === ['find_places', 'place_menu', 'free_times', 'prepare_booking'], 'four tools');
check(!array_filter($tools, fn($t) => ($t['annotations']['readOnlyHint'] ?? false) !== true), 'every tool is read-only: nothing books or charges');
check(!array_filter($tools, fn($t) => preg_match('/phone|address/i', json_encode($t['inputSchema']))), 'no tool asks for a phone number or address');
check(str_contains(json_encode($tools), 'prepare_booking') && str_contains($tools[3]['description'], 'Nothing is booked'), 'prepare_booking says nothing is booked');

$err = $mcp->handle(['jsonrpc' => '2.0', 'id' => 3, 'method' => 'resources/list']);
check(($err['error']['code'] ?? 0) === -32601, 'an unknown method is "Method not found"');
check(($mcp->handle(['id' => 4, 'method' => 'ping'])['error']['code'] ?? 0) === -32600, 'a message without jsonrpc 2.0 is invalid');
$call = $mcp->handle(['jsonrpc' => '2.0', 'id' => 5, 'method' => 'tools/call', 'params' => ['name' => 'book_now', 'arguments' => []]]);
check(($call['error']['code'] ?? 0) === -32602, 'an unknown tool is refused');
$call = $mcp->handle(['jsonrpc' => '2.0', 'id' => 6, 'method' => 'tools/call', 'params' => ['name' => 'place_menu', 'arguments' => []]]);
check(($call['result']['isError'] ?? false) === true && str_contains($call['result']['content'][0]['text'], 'place_id'), 'a missing place_id is an error the assistant can read');
$call = $mcp->handle(['jsonrpc' => '2.0', 'id' => 7, 'method' => 'tools/call', 'params' => ['name' => 'find_places', 'arguments' => ['what' => '  ']]]);
check(($call['result']['isError'] ?? false) === true, 'find_places needs a word');

// The confirm link carries the exact choices, never the words.
check(McpServer::linkQuery(['services' => [1, 2], 'date' => '2027-01-03', 'time' => '16:00']) === ['s' => '1,2', 'day' => '2027-01-03', 'at' => '16:00'], 'a salon link: services, day and time');
check(McpServer::linkQuery(['date' => '2027-01-03', 'window' => 'urgent']) === ['day' => '2027-01-03', 'at' => 'urgent'], 'a home visit right away');
check(McpServer::linkQuery(['function' => 'Wedding', 'date' => '2027-01-27', 'meals' => ['lunch', 'dinner'], 'guests' => 300])
    === ['day' => '2027-01-27', 'fn' => 'Wedding', 'meals' => 'lunch,dinner', 'guests' => 300], 'a caterer link: function, day, meals and guests');
check(McpServer::linkQuery([]) === [], 'nothing understood, nothing in the link');

// Words to kinds of business.
check(in_array('salon', McpServer::kindsFor('haircut'), true) && in_array('salon', McpServer::kindsFor('Salon'), true), 'haircut and salon find salons');
check(in_array('caterer', McpServer::kindsFor('wedding catering'), true), 'catering finds caterers');
check(McpServer::kindsFor('Style Zone') === [], 'a business name is not a kind (searched by name instead)');

if ($failed) { fwrite(STDERR, "$failed failed\n"); exit(1); }
echo "all passed\n";
