<?php

require_once __DIR__ . '/../src/CollectionMethod.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) {
        echo "ok  $message\n";
        return;
    }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

check(CollectionMethod::forWalkIn(null) === 'pay_at_venue', 'an omitted method is pay at venue');
check(CollectionMethod::forWalkIn(' cash ') === 'cash', 'cash is kept');
check(CollectionMethod::forWalkIn('external_upi') === 'external_upi', 'external UPI is kept');
check(CollectionMethod::forWalkIn('card') === false, 'an unknown method is rejected');

check(CollectionMethod::playerPaysAtVenue(true, ['pay_at_venue' => 1]) === true, 'a player can pay at a venue that allows it');
check(CollectionMethod::playerPaysAtVenue(true, ['pay_at_venue' => '0']) === false, 'a venue without pay-at-venue still needs checkout');
check(CollectionMethod::playerPaysAtVenue(false, ['pay_at_venue' => 1]) === false, 'only when the player asks for it');
check(CollectionMethod::playerPaysAtVenue(true, null) === false, 'no venue, no skip');

check(CollectionMethod::nothingPaid('pay_at_venue') === true, 'an uncollected pay-at-venue booking has nothing to refund');
check(CollectionMethod::nothingPaid('cash') === false, 'cash taken at the desk was paid');
check(CollectionMethod::nothingPaid(null) === false, 'an online booking was paid');

if ($failed > 0) {
    fwrite(STDERR, "$failed failed\n");
    exit(1);
}
echo "all passed\n";
