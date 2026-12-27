<?php
// The demo sign-in code (1234, no SMS) is for local copies and CI only. A server whose
// SMS settings are missing must refuse sign-in unless its .env says APP_DEBUG=true.
putenv('PING4SMS_KEY');
putenv('PING4SMS_TEMPLATE_ID');
require_once __DIR__ . '/../src/Controllers/AuthController.php';

function expect_demo($label, $condition) {
    if (!$condition) { fwrite(STDERR, "FAIL $label\n"); exit(1); }
    echo "PASS $label\n";
}

$demo = new ReflectionMethod('AuthController', 'demoOtp');
$demo->setAccessible(true);
$missing = new ReflectionMethod('AuthController', 'smsMissing');
$missing->setAccessible(true);

expect_demo('SMS settings are missing in this test', $missing->invoke(null) === true);

putenv('APP_DEBUG');
expect_demo('no APP_DEBUG: no demo code', $demo->invoke(null) === false);
putenv('APP_DEBUG=false');
expect_demo('APP_DEBUG=false: no demo code', $demo->invoke(null) === false);
putenv('APP_DEBUG=1');
expect_demo('APP_DEBUG=1 is not true: no demo code', $demo->invoke(null) === false);
putenv('APP_DEBUG=true');
expect_demo('APP_DEBUG=true: demo code allowed', $demo->invoke(null) === true);
putenv('APP_DEBUG=TRUE');
expect_demo('APP_DEBUG=TRUE: demo code allowed', $demo->invoke(null) === true);

echo "demo otp guard ok\n";
