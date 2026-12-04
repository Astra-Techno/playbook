<?php

require_once __DIR__ . '/../src/PayoutDetails.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

$bank = ['account_type' => 'bank_account', 'account_holder' => 'Test Owner', 'account_number' => '123456789012', 'ifsc_code' => 'sbin0001234'];
$ok = PayoutDetails::check($bank, false);
check($ok['error'] === null, 'valid bank details pass');
check($ok['values']['ifsc_code'] === 'SBIN0001234', 'IFSC is upper-cased');
check(PayoutDetails::check(['ifsc_code' => 'SBIN123'] + $bank, false)['error'] !== null, 'malformed IFSC refused');
check(PayoutDetails::check(['account_number' => '12AB'] + $bank, false)['error'] !== null, 'malformed account number refused');
check(PayoutDetails::check(['account_number' => ''] + $bank, false)['error'] !== null, 'account number needed when none saved');
check(PayoutDetails::check(['account_number' => ''] + $bank, true)['error'] === null, 'blank account number keeps the saved one');

$upi = ['account_type' => 'upi', 'account_holder' => 'Test Owner', 'upi_vpa' => 'name@okaxis'];
check(PayoutDetails::check($upi, false)['error'] === null, 'valid UPI ID passes');
check(PayoutDetails::check(['upi_vpa' => 'nameokaxis'] + $upi, false)['error'] !== null, 'UPI ID without @ refused');
check(PayoutDetails::check(['upi_vpa' => 'a@1'] + $upi, false)['error'] !== null, 'UPI handle must start with a letter');
check(PayoutDetails::check(['pan_number' => 'ABCDE1234F'] + $upi, false)['error'] === null, 'valid PAN passes');
check(PayoutDetails::check(['pan_number' => 'AB****4F'] + $upi, false)['error'] !== null, 'masked PAN refused, never saved');
check(PayoutDetails::check(['account_holder' => ''] + $upi, false)['error'] !== null, 'holder name required');

exit($failed ? 1 : 0);
