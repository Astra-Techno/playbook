<?php

// The admin dashboard's rules that need no database: who may do what, and where a business stands.

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}

require_once __DIR__ . '/../src/AdminAccess.php';
require_once __DIR__ . '/../src/AdminDashboard.php';

// Who may do what.
$admin = ['id' => 1, 'role' => 'admin'];
check(AdminAccess::can($admin, 'refunds') && AdminAccess::can($admin, 'staff'), 'a full admin may do everything, adding staff included');
check(AdminAccess::permissions(['id' => 2, 'role' => 'user']) === [], 'a customer or owner has no dashboard access');
$staff = ['id' => 3, 'role' => 'admin_staff', 'admin_permissions' => 'businesses,bookings'];
check(AdminAccess::permissions($staff) === ['view', 'businesses', 'bookings'], 'staff may do what they were given, and may always look');
check(!AdminAccess::can($staff, 'refunds') && !AdminAccess::can($staff, 'staff'), 'staff cannot refund or add staff unless given it');
check(AdminAccess::permissions(['id' => 4, 'role' => 'admin_staff', 'admin_permissions' => 'staff,root, ,refunds']) === ['view', 'refunds'],
    'unknown and admin-only permissions in the stored list are ignored');
check(AdminAccess::permissions(['id' => 5, 'role' => 'admin_staff', 'admin_permissions' => null]) === [], 'staff with nothing given have no access');
check(AdminAccess::clean(['users', 'staff', 'view', 'bogus']) === 'view,users', 'a saved list keeps known permissions in a fixed order');

// Where a business stands. Electricians need a licence; sports venues do not.
$today = '2026-12-26';
$live = ['publication_state' => 'live', 'claim_status' => null, 'suspended_at' => null, 'category' => 'sports', 'licence_until' => null, 'accepting_bookings' => 1];
$status = fn(array $change) => AdminDashboard::status($change + $live, $today);
check($status([]) === 'live', 'a public venue taking bookings is live');
check($status(['publication_state' => null]) === 'live', 'a venue from before the review states is live');
check($status(['accepting_bookings' => 0]) === 'paused', 'a public venue that stopped taking bookings is paused');
check($status(['suspended_at' => '2026-12-20 10:00:00']) === 'suspended', 'a venue hidden by KoCourt shows as hidden, whatever else is true');
check($status(['claim_status' => 'pending']) === 'claim', 'an unapproved claim keeps a venue off the app');
check($status(['publication_state' => 'pending_review']) === 'pending_review', 'a venue waiting for review says so');
check($status(['publication_state' => 'draft']) === 'draft', 'a draft is a draft');
check($status(['category' => 'electrician']) === 'licence', 'an electrician without a licence waits for it');
check($status(['category' => 'electrician', 'licence_until' => '2027-03-31']) === 'live', 'an electrician with a licence in date is live');
check($status(['category' => 'electrician', 'licence_until' => '2026-12-25']) === 'licence', 'a licence that ran out hides the business again');
foreach (['live', 'paused', 'licence', 'pending_review', 'draft', 'claim', 'suspended'] as $k) {
    if (!isset(AdminDashboard::STATUSES[$k])) check(false, "every status has words: $k");
}

exit($failed ? 1 : 0);
