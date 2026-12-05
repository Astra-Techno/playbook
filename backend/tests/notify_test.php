<?php

require_once __DIR__ . '/../src/Notify.php';

function expect_notify($label, $condition) {
    if (!$condition) {
        fwrite(STDERR, "FAIL $label\n");
        exit(1);
    }
    echo "PASS $label\n";
}

$invite = Notify::withData(['id' => 1, 'type' => 'booking_invite', 'court_id' => 4, 'data_json' => '{"booking_id":42}']);
expect_notify('a booking invite row carries its booking id', $invite['booking_id'] === 42);
expect_notify('data_json itself is not sent', !array_key_exists('data_json', $invite));
expect_notify('data never overwrites a column', Notify::withData(['court_id' => 4, 'data_json' => '{"court_id":9}'])['court_id'] === 4);
expect_notify('an old row without data is unchanged', Notify::withData(['id' => 2, 'type' => 'chat']) === ['id' => 2, 'type' => 'chat']);
expect_notify('broken json is ignored', Notify::withData(['id' => 3, 'data_json' => '{oops']) === ['id' => 3]);
expect_notify('nested values are dropped', !isset(Notify::withData(['data_json' => '{"group_id":{"x":1}}'])['group_id']));

echo "notify ok\n";
