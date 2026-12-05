<?php

require_once __DIR__ . '/../src/AccountDeletion.php';

function expect_deletion($label, $condition) {
    if (!$condition) {
        fwrite(STDERR, "FAIL $label\n");
        exit(1);
    }
    echo "PASS $label\n";
}

expect_deletion('a plain player can delete', AccountDeletion::blockReason(0, 0, 0) === null);
expect_deletion('a venue owner is sent to support', str_contains(AccountDeletion::blockReason(1, 0, 0), 'support'));
expect_deletion('upcoming bookings must be cancelled first', AccountDeletion::blockReason(0, 2, 0) === 'Cancel your upcoming bookings first.');
expect_deletion('an active membership must be cancelled first', str_contains(AccountDeletion::blockReason(0, 0, 1), 'membership'));
expect_deletion('a paid event entry still to come blocks deletion', str_contains(AccountDeletion::blockReason(0, 0, 0, 1), 'paid event entry'));

echo "account deletion ok\n";
