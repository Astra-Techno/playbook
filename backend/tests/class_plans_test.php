<?php

// Gym plans by months, freezing and trial days (ClassPlans): the rules alone, no database.
require_once __DIR__ . '/../src/ClassBatch.php';

$failed = 0;
function check(bool $ok, string $message): void
{
    global $failed;
    if ($ok) { echo "ok  $message\n"; return; }
    $failed++;
    fwrite(STDERR, "FAIL $message\n");
}
function refused(callable $fn): ?string
{
    try { $fn(); return null; } catch (InvalidArgumentException $e) { return $e->getMessage(); }
}

check(ClassPlans::parse('6:600000,3:330000,1:100,x') === [3 => 330000, 6 => 600000], 'plans stored as months:paise, only 3, 6 and 12');
check(ClassPlans::store([6 => 600000, 3 => 330000]) === '3:330000,6:600000', 'and stored back in order');
$c = ClassPlans::cleanBatch(['plans' => [['months' => 3, 'fee' => 3300], ['months' => 12, 'fee' => 11000]], 'freeze_days' => 15, 'trial' => ['fee' => 0]], null);
check($c === ['plans' => [3 => 330000, 12 => 1100000], 'freeze_days' => 15, 'trial_fee_paise' => 0], '3 and 12 months, 15 freeze days, a free trial');
check(ClassPlans::cleanBatch(['name' => 'x'], ['plans' => '3:330000', 'freeze_days' => 7, 'trial_fee_paise' => 10000]) === ['plans' => [3 => 330000], 'freeze_days' => 7, 'trial_fee_paise' => 10000], 'left out: kept as it was');
check(ClassPlans::cleanBatch(['trial' => null, 'plans' => []], ['plans' => '3:330000', 'trial_fee_paise' => 0])['trial_fee_paise'] === null, 'the trial can be turned off');
check(refused(fn() => ClassPlans::cleanBatch(['plans' => [['months' => 2, 'fee' => 2000]]], null)) === 'Plans are for 3, 6 or 12 months', 'not 2 months');
check(refused(fn() => ClassPlans::cleanBatch(['plans' => [['months' => 3, 'fee' => 3000], ['months' => 3, 'fee' => 2900]]], null)) !== null, 'not the same months twice');
check(refused(fn() => ClassPlans::cleanBatch(['freeze_days' => 120], null)) !== null, 'freeze up to 90 days');
check(refused(fn() => ClassPlans::cleanBatch(['trial' => ['fee' => 5000]], null)) !== null, 'a trial up to ₹2000');
$v = ClassPlans::batchView(['plans' => '3:330000,12:1100000', 'freeze_days' => 15, 'trial_fee_paise' => 10000]);
check($v['plans'] === [['months' => 3, 'fee' => 3300, 'per_month' => 1100], ['months' => 12, 'fee' => 11000, 'per_month' => 917]] && $v['trial'] === ['fee' => 100], 'the batch shows each plan and its price a month');
check(ClassPlans::cleanPlan(null, [3 => 1]) === 1 && ClassPlans::cleanPlan('3', [3 => 1]) === 3, 'monthly, or a plan sold');
check(refused(fn() => ClassPlans::cleanPlan(6, [3 => 1])) !== null, 'not a plan the batch does not sell');
check(ClassPlans::feeFor(['plan_months' => 3, 'plans' => '3:330000', 'fee_paise' => 120000]) === 330000 && ClassPlans::feeFor(['plan_months' => 1, 'fee_paise' => 120000]) === 120000, 'a payment is the plan price or the monthly fee');
check(ClassPlans::monthsAfter('2027-01-31', 1) === '2027-02-28' && ClassPlans::monthsAfter('2027-01-10', 3) === '2027-04-10' && ClassPlans::monthsAfter('2027-11-05', 12) === '2028-11-05', 'months on, the same day of the month');

$paid = ['state' => 'active', 'freeze_days' => 15, 'freeze_used' => 0, 'paid_until' => '2027-02-10', 'frozen_from' => null, 'frozen_until' => null];
$today = '2027-01-20';
check(ClassPlans::freezeRefusal($paid, '2027-01-22', 10, $today) === null, 'a paid member can freeze 10 days');
check(ClassPlans::freezeRefusal($paid, '2027-01-22', 16, $today) === 'Freeze for 1 to 15 days', 'not more than allowed');
check(ClassPlans::freezeRefusal(['paid_until' => null] + $paid, $today, 5, $today) === 'Pay the fee first; a paid membership can be frozen', 'not before paying');
check(ClassPlans::freezeRefusal(['freeze_days' => 0] + $paid, $today, 5, $today) === 'This batch does not allow freezing', 'not when the batch does not allow it');
check(ClassPlans::freezeRefusal($paid, '2027-01-19', 5, $today) !== null && ClassPlans::freezeRefusal($paid, '2027-02-10', 5, $today) !== null, 'from today, before the paid-until day');
check(str_starts_with((string)ClassPlans::freezeRefusal(['frozen_from' => '2027-01-18', 'frozen_until' => '2027-01-25'] + $paid, $today, 2, $today), 'Already frozen until 25 Jan'), 'not twice at once');
check(ClassPlans::freezeRefusal(['freeze_used' => 15] + $paid, $today, 1, $today) === 'No freeze days left until the next payment', 'used up');
$f = ClassPlans::freezeOf(['frozen_from' => '2027-01-18', 'frozen_until' => '2027-01-25', 'freeze_used' => 8] + $paid, $today);
check($f === ['days' => 15, 'left' => 7, 'from' => '2027-01-18', 'until' => '2027-01-25', 'on' => true], 'frozen now, with 7 days left');
check(ClassPlans::freezeOf(['frozen_from' => '2027-01-01', 'frozen_until' => '2027-01-05', 'freeze_used' => 5] + $paid, $today)['until'] === null, 'a freeze that has ended is not shown');

// 2027-01-20 is a Wednesday. Mon, Wed, Fri at 6 AM.
$days = ClassPlans::trialDays([1, 3, 5], '06:00', null, '2027-01-20 05:00:00');
check($days[0] === '2027-01-20' && $days[1] === '2027-01-22' && count($days) === 7 && end($days) === '2027-02-03', 'trial days: class days in the next two weeks');
check(ClassPlans::trialDays([1, 3, 5], '06:00', null, '2027-01-20 06:00:00')[0] === '2027-01-22', 'not today once the class has started');
check(ClassPlans::trialDays([1, 3, 5], '06:00', '2027-01-27', '2027-01-20 05:00:00')[0] === '2027-01-27', 'not before the batch starts');

echo $failed ? "\n$failed failed\n" : "\nall passed\n";
exit($failed ? 1 : 0);
