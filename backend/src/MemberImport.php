<?php

require_once __DIR__ . '/OnboardingCase.php';
require_once __DIR__ . '/OnboardingSetup.php';
require_once __DIR__ . '/AccountLookup.php';

/**
 * Bringing members over from the ledger (plan section 6A, PR 4).
 *
 * The executive types one short row per member: name, phone (optional), the ledger's plan word,
 * paid on or ends on, and still owes (optional). Rows are checked as they are typed; plan words
 * are matched to the venue's plans once per batch; nothing touches the venue until the owner
 * confirms the setup on their own phone. Then, in the same transaction:
 *
 *   - a member with a phone joins their KoCourt account, or gets one with that name;
 *   - a member without a phone becomes a name-only member of this venue (no sign-in, no messages);
 *   - the membership keeps the ledger's dates; a term that ended in the last 30 days comes in as
 *     expired so the owner can call them; an older finished term is set aside;
 *   - "still owes" becomes an opening balance; old payments never count as income;
 *   - nobody is messaged until the owner turns reminders on.
 *
 * The owner can undo the whole import for 24 hours. Undo removes only members nobody has touched.
 */
final class MemberImport
{
    public const MAX_ROWS = 500;
    public const RECENT_DAYS = 30;
    public const UNDO_HOURS = 24;

    /** Renewal and dues reminders skip imported members until the owner's switch, and never reach name-only members. */
    public const REMINDER_FILTER = 'us.reminders_paused = 0 AND u.placeholder_court_id IS NULL';

    // ── Batch and rows (before the owner confirms) ──────────────────────────

    public static function batchFor(PDO $db, int $caseId, bool $create = false, int $actorId = 0): ?array
    {
        $stmt = $db->prepare("SELECT * FROM import_batches WHERE case_id = ? AND kind = 'members'");
        $stmt->execute([$caseId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if ($row || !$create) return $row ?: null;
        $now = OnboardingCase::now();
        $db->prepare("INSERT INTO import_batches (case_id, kind, status, revision, plan_map, created_by, created_at, updated_at) VALUES (?, 'members', 'draft', 1, '{}', ?, ?, ?)")
           ->execute([$caseId, $actorId, $now, $now]);
        return self::batchFor($db, $caseId);
    }

    /** Replaces the batch's rows with the grid as typed. Only before the owner confirms. */
    public static function saveRows(PDO $db, array $user, int $caseId, array $rows): array
    {
        $case = OnboardingCase::loadFor($db, $caseId, $user);
        self::assertEditable($db, $case, $user);
        if (!array_is_list($rows)) OnboardingCase::fail(422, 'ROWS_INVALID', 'Rows must be a list.');
        if (count($rows) > self::MAX_ROWS) OnboardingCase::fail(422, 'ROWS_INVALID', 'At most ' . self::MAX_ROWS . ' members in one import.');
        $batch = self::batchFor($db, $caseId, true, (int)$user['id']);
        $db->beginTransaction();
        try {
            $db->prepare('DELETE FROM import_rows WHERE batch_id = ?')->execute([(int)$batch['id']]);
            $ins = $db->prepare("INSERT INTO import_rows (batch_id, row_no, data_json, fingerprint, result) VALUES (?, ?, ?, ?, 'draft')");
            foreach (array_values($rows) as $i => $raw) {
                $clean = self::clean(is_array($raw) ? $raw : []);
                if (self::blank($clean)) continue;
                $ins->execute([(int)$batch['id'], $i + 1, json_encode($clean, JSON_UNESCAPED_UNICODE), self::fingerprint($clean)]);
            }
            $db->prepare('UPDATE import_batches SET revision = revision + 1, updated_at = ? WHERE id = ?')->execute([OnboardingCase::now(), (int)$batch['id']]);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        OnboardingCase::event($db, $caseId, (int)$user['id'], 'members_saved', (int)$case['revision'], ['rows' => count($rows)]);
        return self::review($db, OnboardingCase::load($db, $caseId));
    }

    /** Matches each plan word from the ledger to one of the setup's plans: { word: plan client_id }. */
    public static function savePlanMap(PDO $db, array $user, int $caseId, array $map): array
    {
        $case = OnboardingCase::loadFor($db, $caseId, $user);
        self::assertEditable($db, $case, $user);
        $plans = array_column(OnboardingCase::draft($case)['plans'] ?? [], null, 'client_id');
        $clean = [];
        foreach ($map as $word => $clientId) {
            $key = self::planKey((string)$word);
            if ($key === '') continue;
            if ($clientId === null || $clientId === '') continue;
            if (!isset($plans[(string)$clientId])) OnboardingCase::fail(422, 'PLAN_NOT_FOUND', 'Pick one of this venue’s plans, or add the plan first.');
            $clean[$key] = (string)$clientId;
        }
        $batch = self::batchFor($db, $caseId, true, (int)$user['id']);
        $db->prepare('UPDATE import_batches SET plan_map = ?, revision = revision + 1, updated_at = ? WHERE id = ?')
           ->execute([json_encode($clean, JSON_UNESCAPED_UNICODE), OnboardingCase::now(), (int)$batch['id']]);
        return self::review($db, OnboardingCase::load($db, $caseId));
    }

    private static function assertEditable(PDO $db, array $case, array $user): void
    {
        if (!empty($case['accepted_at'])) OnboardingCase::fail(409, 'ALREADY_ACCEPTED', 'The owner has already confirmed this venue.');
        if (!empty($case['cancelled_at'])) OnboardingCase::fail(409, 'CANCELLED', 'This setup was cancelled.');
        $role = OnboardingCase::roleFor($db, $case, $user);
        if ($role === 'owner' && $case['source'] !== 'self') OnboardingCase::fail(403, 'FORBIDDEN', 'The KoCourt executive types the members; you confirm them.');
    }

    // ── Checking rows ───────────────────────────────────────────────────────

    /** Trims and keeps only the known columns. */
    public static function clean(array $r): array
    {
        $s = fn($k, $n = 120) => OnboardingCase::cut(trim((string)($r[$k] ?? '')), $n);
        return [
            'name' => $s('name'),
            'phone' => $s('phone', 20),
            'plan' => $s('plan', 60),
            'paid_on' => $s('paid_on', 10),
            'ends_on' => $s('ends_on', 10),
            'still_owes' => $s('still_owes', 12),
            'price' => $s('price', 12),
            'set_aside' => !empty($r['set_aside']),
            'keep_both' => !empty($r['keep_both']),
        ];
    }

    private static function blank(array $c): bool
    {
        return $c['name'] === '' && $c['phone'] === '' && $c['plan'] === '' && $c['paid_on'] === '' && $c['ends_on'] === '' && $c['still_owes'] === '';
    }

    public static function fingerprint(array $c): string
    {
        $who = AccountLookup::normalize($c['phone']) ?: OnboardingSetup::fold($c['name']);
        return hash('sha256', implode('|', [$who, self::planKey($c['plan']), $c['paid_on'], $c['ends_on']]));
    }

    /**
     * A plan word's grouping key: lower case, no spaces or punctuation, and for Latin words the
     * vowels after the first letter dropped and doubled letters collapsed, so "Morning",
     * "morning." and "Mrng" make one decision. Tamil words fold by case and spacing only.
     */
    public static function planKey(string $word): string
    {
        $f = OnboardingSetup::fold($word);
        if ($f === '' || !preg_match('/^[a-z0-9]+$/', $f)) return $f;
        $skeleton = $f[0] . preg_replace('/[aeiou]/', '', substr($f, 1));
        return preg_replace('/(.)\1+/', '$1', $skeleton);
    }

    /** "2027-01-04", "04-01-2027", "4/1/2027" → "2027-01-04"; null when unreadable. */
    public static function date(string $s): ?string
    {
        $s = trim($s);
        if ($s === '') return null;
        if (preg_match('/^(\d{4})-(\d{1,2})-(\d{1,2})$/', $s, $m)) [$y, $mo, $d] = [(int)$m[1], (int)$m[2], (int)$m[3]];
        elseif (preg_match('#^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})$#', $s, $m)) [$d, $mo, $y] = [(int)$m[1], (int)$m[2], (int)$m[3] < 100 ? 2000 + (int)$m[3] : (int)$m[3]];
        else return null;
        if (!checkdate($mo, $d, $y)) return null;
        return sprintf('%04d-%02d-%02d', $y, $mo, $d);
    }

    private static function plusDays(string $date, int $days): string
    {
        return (new DateTimeImmutable($date))->modify(($days >= 0 ? '+' : '') . $days . ' days')->format('Y-m-d');
    }

    /**
     * Checks every row against the plan map and today's date.
     * Each row gets result ready | needs_fix | set_aside, reasons (English and Tamil), and the
     * dates, plan and paise it would import with.
     *
     * @param array<string,string> $planMap planKey => plan client_id
     * @param array<string,array> $plans client_id => plan (duration_days, price, name)
     */
    public static function evaluate(array $rows, array $planMap, array $plans, string $today): array
    {
        // The first row for a person is kept; a later row with the same phone, or the same name
        // when neither has a phone, is the one that asks "appears twice, keep both?".
        $seenPhones = [];
        $seenNames = [];
        $out = [];
        foreach ($rows as $r) {
            $c = $r['data'];
            $reasons = [];
            $result = 'ready';
            $phone = $c['phone'] === '' ? '' : AccountLookup::normalize($c['phone']);
            $digits = strlen(preg_replace('/\D/', '', $c['phone']) ?? '');
            $planId = $planMap[self::planKey($c['plan'])] ?? null;
            $plan = $planId !== null ? ($plans[$planId] ?? null) : null;
            $paid = self::date($c['paid_on']);
            $ends = self::date($c['ends_on']);
            $owes = $c['still_owes'] === '' ? 0.0 : OnboardingSetup::rupees($c['still_owes']);
            $price = $c['price'] === '' ? null : OnboardingSetup::rupees($c['price']);
            $start = null;
            $end = null;

            if ($c['name'] === '') $reasons[] = self::reason('NAME', 'Name is missing', 'பெயர் இல்லை');
            if ($c['phone'] !== '' && $phone === '') $reasons[] = self::reason('PHONE', "Phone has $digits digits", "தொலைபேசியில் $digits இலக்கங்கள் உள்ளன");
            if ($c['plan'] === '') $reasons[] = self::reason('PLAN', 'Plan is missing', 'திட்டம் இல்லை');
            elseif (!$plan) $reasons[] = self::reason('PLAN_UNMAPPED', "Match “{$c['plan']}” to a plan", "“{$c['plan']}” ஐ ஒரு திட்டத்துடன் இணைக்கவும்");
            if ($c['paid_on'] !== '' && !$paid) $reasons[] = self::reason('DATE', 'Paid-on date is not a date', 'பணம் செலுத்திய தேதி சரியில்லை');
            if ($c['ends_on'] !== '' && !$ends) $reasons[] = self::reason('DATE', 'End date is not a date', 'முடியும் தேதி சரியில்லை');
            if ($c['paid_on'] === '' && $c['ends_on'] === '') $reasons[] = self::reason('NO_DATE', 'No end date', 'முடியும் தேதி இல்லை');
            if ($owes === null || $owes < 0) $reasons[] = self::reason('OWES', 'Still owes is not an amount', 'நிலுவைத் தொகை சரியில்லை');
            if ($price === null && $c['price'] !== '') $reasons[] = self::reason('PRICE', 'Price is not an amount', 'விலை சரியில்லை');
            if (!$c['set_aside']) {
                $nameKey = OnboardingSetup::fold($c['name']);
                if ($phone !== '') {
                    if (isset($seenPhones[$phone])) {
                        $reasons[] = self::reason('DUPLICATE_PHONE', "{$c['name']} has the same phone as row {$seenPhones[$phone]}; set one aside", "{$c['name']} — வரிசை {$seenPhones[$phone]} இன் அதே தொலைபேசி எண்; ஒன்றை ஒதுக்கவும்");
                    } else {
                        $seenPhones[$phone] = (int)$r['row_no'];
                    }
                } elseif ($nameKey !== '') {
                    if (isset($seenNames[$nameKey]) && !$c['keep_both']) {
                        $reasons[] = self::reason('DUPLICATE_NAME', "{$c['name']} appears twice, keep both?", "{$c['name']} இரண்டு முறை உள்ளது, இரண்டையும் வைக்கவா?");
                    }
                    $seenNames[$nameKey] ??= (int)$r['row_no'];
                }
            }

            if ($plan && ($paid || $ends)) {
                $days = (int)$plan['duration_days'];
                $start = $paid ?? self::plusDays($ends, -$days);
                $end = $ends ?? self::plusDays($paid, $days);
                if ($end < $start) $reasons[] = self::reason('DATE_ORDER', 'Ends before it was paid', 'செலுத்தும் முன்பே முடிகிறது');
            }
            $status = 'active';
            if ($c['set_aside']) {
                $result = 'set_aside';
                $reasons = [self::reason('SET_ASIDE', 'Set aside, not imported', 'ஒதுக்கி வைக்கப்பட்டது, சேர்க்கப்படவில்லை')];
            } elseif ($reasons) {
                $result = 'needs_fix';
            } elseif ($end !== null && $end < self::plusDays($today, -self::RECENT_DAYS)) {
                $result = 'set_aside';
                $reasons = [self::reason('OLD_TERM', 'Term ended more than 30 days ago; left in the ledger', 'காலம் 30 நாட்களுக்கு முன்பே முடிந்தது; பதிவேட்டில் விடப்பட்டது')];
            } elseif ($end !== null && $end < $today) {
                $status = 'expired';
            }
            $out[] = [
                'row_no' => (int)$r['row_no'],
                'id' => (int)($r['id'] ?? 0),
                'data' => $c,
                'result' => $result,
                'reasons' => $reasons,
                'status' => $status,
                'phone' => $phone,
                'plan_client_id' => $planId,
                'start_date' => $start,
                'end_date' => $end,
                'owes_paise' => $owes === null ? 0 : (int)round($owes * 100),
                'agreed_paise' => $price === null ? null : (int)round($price * 100),
            ];
        }
        return $out;
    }

    private static function reason(string $code, string $en, string $ta): array
    {
        return ['code' => $code, 'en' => $en, 'ta' => $ta];
    }

    /** Plan words found in the rows, grouped, with how many rows each has and what it maps to. */
    public static function planWords(array $rows, array $planMap, array $plans): array
    {
        $groups = [];
        foreach ($rows as $r) {
            $word = $r['data']['plan'];
            $key = self::planKey($word);
            if ($key === '' || $r['data']['set_aside']) continue;
            if (!isset($groups[$key])) {
                $groups[$key] = ['key' => $key, 'words' => [], 'members' => 0, 'plan_client_id' => $planMap[$key] ?? self::suggest($key, $plans)];
            }
            $groups[$key]['words'][$word] = true;
            $groups[$key]['members']++;
        }
        return array_values(array_map(function ($g) {
            $g['words'] = array_keys($g['words']);
            $g['mapped'] = $g['plan_client_id'] !== null;
            return $g;
        }, $groups));
    }

    /** A plan whose own name has the same key, offered as the default choice. */
    private static function suggest(string $key, array $plans): ?string
    {
        foreach ($plans as $id => $p) {
            if (self::planKey((string)$p['name']) === $key) return (string)$id;
        }
        return null;
    }

    /** Rows, plan words and the big counts for the review screen and the summary card. */
    public static function review(PDO $db, array $case, ?string $today = null): array
    {
        $today ??= substr(OnboardingCase::now(), 0, 10);
        $batch = self::batchFor($db, (int)$case['id']);
        if (!$batch) return ['batch_id' => null, 'rows' => [], 'plan_words' => [], 'counts' => null];
        $plans = array_column(OnboardingCase::draft($case)['plans'] ?? [], null, 'client_id');
        $map = self::effectiveMap($batch, $plans, self::loadRows($db, (int)$batch['id']));
        $rows = self::loadRows($db, (int)$batch['id']);
        $checked = self::evaluate($rows, $map, $plans, $today);
        return [
            'batch_id' => (int)$batch['id'],
            'status' => $batch['status'],
            'rows' => $checked,
            'plan_words' => self::planWords($rows, $map, $plans),
            'counts' => self::counts($checked, $today),
        ];
    }

    /** Saved choices plus suggestions for words nobody has decided yet. */
    private static function effectiveMap(array $batch, array $plans, array $rows): array
    {
        $map = json_decode((string)($batch['plan_map'] ?? '{}'), true) ?: [];
        foreach (self::planWords($rows, $map, $plans) as $g) {
            if (!isset($map[$g['key']]) && $g['plan_client_id'] !== null) $map[$g['key']] = $g['plan_client_id'];
        }
        return $map;
    }

    public static function counts(array $checked, string $today): array
    {
        $week = self::plusDays($today, 7);
        $c = ['total' => count($checked), 'ready' => 0, 'needs_fix' => 0, 'set_aside' => 0, 'ending_this_week' => 0, 'owing' => 0, 'total_owed' => 0.0, 'expired' => 0, 'no_phone' => 0, 'unmapped_plans' => []];
        foreach ($checked as $r) {
            $c[$r['result']]++;
            if ($r['result'] !== 'ready') {
                foreach ($r['reasons'] as $why) {
                    if ($why['code'] === 'PLAN_UNMAPPED') $c['unmapped_plans'][$r['data']['plan']] = true;
                }
                continue;
            }
            if ($r['status'] === 'expired') $c['expired']++;
            if ($r['status'] === 'active' && $r['end_date'] !== null && $r['end_date'] <= $week) $c['ending_this_week']++;
            if ($r['owes_paise'] > 0) { $c['owing']++; $c['total_owed'] += $r['owes_paise'] / 100; }
            if ($r['phone'] === '') $c['no_phone']++;
        }
        $c['unmapped_plans'] = array_keys($c['unmapped_plans']);
        return $c;
    }

    private static function loadRows(PDO $db, int $batchId): array
    {
        $stmt = $db->prepare('SELECT id, row_no, data_json, result, target_type, target_id FROM import_rows WHERE batch_id = ? ORDER BY row_no');
        $stmt->execute([$batchId]);
        return array_map(function ($r) {
            $r['data'] = self::clean(json_decode((string)$r['data_json'], true) ?: []);
            return $r;
        }, $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    // ── Commit at the owner's confirm ───────────────────────────────────────

    /**
     * Imports every ready row into the new venue. Runs inside the acceptance transaction.
     * Each row is claimed with a conditional update first, so a retried confirm imports it once.
     *
     * @param array<string,int> $planIds plan client_id => real plan id (from OnboardingSetup::materialize)
     */
    public static function commit(PDO $db, array $case, int $ownerId, int $courtId, array $planIds, ?string $today = null): array
    {
        $today ??= substr(OnboardingCase::now(), 0, 10);
        $batch = self::batchFor($db, (int)$case['id']);
        if (!$batch) return ['imported' => 0, 'set_aside' => 0];
        $plans = array_column(OnboardingCase::draft($case)['plans'] ?? [], null, 'client_id');
        $rows = self::loadRows($db, (int)$batch['id']);
        $checked = self::evaluate($rows, self::effectiveMap($batch, $plans, $rows), $plans, $today);
        foreach ($checked as $r) {
            if ($r['result'] === 'needs_fix') OnboardingCase::fail(422, 'MEMBERS_NEED_FIX', 'Some member rows need a fix or need to be set aside.');
        }
        $now = OnboardingCase::now();
        $claim = $db->prepare("UPDATE import_rows SET result = ? WHERE id = ? AND result = 'draft'");
        $target = $db->prepare('UPDATE import_rows SET target_type = ?, target_id = ?, reasons = ? WHERE id = ?');
        $imported = 0;
        $setAside = 0;
        foreach ($checked as $r) {
            if ($r['result'] === 'set_aside') {
                $claim->execute(['set_aside', $r['id']]);
                $target->execute([null, null, json_encode($r['reasons'], JSON_UNESCAPED_UNICODE), $r['id']]);
                $setAside++;
                continue;
            }
            $claim->execute(['imported', $r['id']]);
            if ($claim->rowCount() !== 1) continue; // already imported by an earlier confirm
            $planId = $planIds[$r['plan_client_id']] ?? null;
            if (!$planId) OnboardingCase::fail(422, 'MEMBER_PLANS_UNMAPPED', 'A member’s plan was not created.');
            [$userId, $created] = self::member($db, $r, $courtId, $now);
            $plan = $plans[$r['plan_client_id']];
            $db->prepare("INSERT INTO user_subscriptions (user_id, plan_id, court_id, slot_type, start_date, end_date, status, source, import_row_id, reminders_paused, imported_paid_on, agreed_paise)
                          VALUES (?, ?, ?, ?, ?, ?, ?, 'import', ?, 1, ?, ?)")
               ->execute([$userId, $planId, $courtId, $plan['slot_type'] ?? 'unlimited', $r['start_date'], $r['end_date'], $r['status'], $r['id'],
                   self::date($r['data']['paid_on']), $r['agreed_paise']]);
            $subId = (int)$db->lastInsertId();
            if ($r['owes_paise'] > 0) {
                $db->prepare("INSERT INTO opening_balances (court_id, user_id, subscription_id, source_row_id, kind, amount_paise, as_of, created_at) VALUES (?, ?, ?, ?, 'member_due', ?, ?, ?)")
                   ->execute([$courtId, $userId, $subId, $r['id'], $r['owes_paise'], $today, $now]);
            }
            $target->execute([$created ? 'subscription+new_user' : 'subscription', $subId, null, $r['id']]);
            $imported++;
        }
        $db->prepare("UPDATE import_batches SET status = 'committed', court_id = ?, approved_by = ?, committed_at = ?, updated_at = ? WHERE id = ?")
           ->execute([$courtId, $ownerId, $now, $now, (int)$batch['id']]);
        return ['imported' => $imported, 'set_aside' => $setAside];
    }

    /** The member's account: found by phone, created with that phone, or a name-only member. */
    private static function member(PDO $db, array $r, int $courtId, string $now): array
    {
        $name = htmlspecialchars(strip_tags($r['data']['name']));
        if ($r['phone'] !== '') {
            $existing = self::userByPhone($db, $r['phone']);
            if ($existing) return [$existing, false];
            $db->prepare("INSERT INTO users (name, email, phone, role) VALUES (?, ?, ?, 'user')")
               ->execute([$name, $r['phone'] . '@playbook.local', $r['phone']]);
            return [(int)$db->lastInsertId(), true];
        }
        $db->prepare("INSERT INTO users (name, email, phone, role, placeholder_court_id) VALUES (?, ?, NULL, 'user', ?)")
           ->execute([$name, 'member-' . $courtId . '-' . bin2hex(random_bytes(6)) . '@placeholder.local', $courtId]);
        return [(int)$db->lastInsertId(), true];
    }

    public static function userByPhone(PDO $db, string $phone): ?int
    {
        $keys = AccountLookup::keys($phone);
        if (!$keys) return null;
        $marks = implode(',', array_fill(0, count($keys), '?'));
        $stmt = $db->prepare("SELECT id FROM users WHERE phone IN ($marks) LIMIT 1");
        $stmt->execute($keys);
        $id = $stmt->fetchColumn();
        if ($id) return (int)$id;
        if ($db->getAttribute(PDO::ATTR_DRIVER_NAME) === 'mysql') {
            $row = AccountLookup::byPhone($db, $phone);
            if ($row) return (int)$row['id'];
        }
        return null;
    }

    // ── After go-live: owes, add phone, reminders, undo ─────────────────────

    /** Paise the member still owes at this venue (dues minus collections). */
    public static function owed(PDO $db, int $courtId, int $userId): int
    {
        $stmt = $db->prepare('SELECT COALESCE(SUM(amount_paise), 0) FROM opening_balances WHERE court_id = ? AND user_id = ?');
        $stmt->execute([$courtId, $userId]);
        return max(0, (int)$stmt->fetchColumn());
    }

    /** The desk collects some or all of what a member owes. It counts in that day's income. */
    public static function collect(PDO $db, int $courtId, int $userId, int $paise, string $method, int $byUserId): array
    {
        if (!in_array($method, ['cash', 'external_upi'], true)) OnboardingCase::fail(422, 'METHOD_INVALID', 'Choose cash or UPI.');
        $owed = self::owed($db, $courtId, $userId);
        if ($owed <= 0) OnboardingCase::fail(409, 'NOTHING_OWED', 'This member owes nothing.');
        if ($paise <= 0 || $paise > $owed) OnboardingCase::fail(422, 'AMOUNT_INVALID', 'The amount must be more than zero and at most ' . number_format($owed / 100, 2) . '.');
        $now = OnboardingCase::now();
        $db->prepare("INSERT INTO opening_balances (court_id, user_id, kind, amount_paise, method, collected_at, collected_by, as_of, created_at) VALUES (?, ?, 'collection', ?, ?, ?, ?, ?, ?)")
           ->execute([$courtId, $userId, -$paise, $method, $now, $byUserId, substr($now, 0, 10), $now]);
        return ['collected_paise' => $paise, 'owed_paise' => $owed - $paise];
    }

    /**
     * Adds a phone to a name-only member. A number with no account fills in this row; a number
     * that already has an account moves the memberships, balances and visits onto that account
     * in one transaction and retires the name-only row. Names are never matched.
     */
    public static function addPhone(PDO $db, int $courtId, int $placeholderId, string $phone): array
    {
        $mobile = AccountLookup::normalize($phone);
        if ($mobile === '') OnboardingCase::fail(422, 'PHONE_INVALID', 'Enter a 10-digit mobile number.');
        $stmt = $db->prepare('SELECT id, placeholder_court_id FROM users WHERE id = ?');
        $stmt->execute([$placeholderId]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$row || (int)$row['placeholder_court_id'] !== $courtId) OnboardingCase::fail(404, 'NOT_FOUND', 'Member not found.');
        $existing = self::userByPhone($db, $mobile);
        $db->beginTransaction();
        try {
            if ($existing === null) {
                $db->prepare('UPDATE users SET phone = ?, email = ?, placeholder_court_id = NULL WHERE id = ?')
                   ->execute([$mobile, $mobile . '@playbook.local', $placeholderId]);
                $db->commit();
                return ['user_id' => $placeholderId, 'merged' => false];
            }
            foreach (['user_subscriptions', 'opening_balances', 'member_visits'] as $table) {
                try {
                    $db->prepare("UPDATE $table SET user_id = ? WHERE user_id = ? AND court_id = ?")->execute([$existing, $placeholderId, $courtId]);
                } catch (PDOException $e) {
                    if ($table !== 'member_visits') throw $e; // visits table arrives with v38
                }
            }
            $db->prepare('DELETE FROM users WHERE id = ? AND placeholder_court_id = ?')->execute([$placeholderId, $courtId]);
            $db->commit();
            return ['user_id' => $existing, 'merged' => true];
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
    }

    /** The owner's switch: renewal and dues reminders for imported members, on or off. */
    public static function setReminders(PDO $db, int $courtId, bool $on): int
    {
        $stmt = $db->prepare("UPDATE user_subscriptions SET reminders_paused = ? WHERE court_id = ? AND source = 'import'");
        $stmt->execute([$on ? 0 : 1, $courtId]);
        $db->prepare('UPDATE courts SET import_reminders_on = ? WHERE id = ?')->execute([$on ? 1 : 0, $courtId]);
        return $stmt->rowCount();
    }

    /**
     * Within 24 hours of the confirm, removes every imported member nobody has touched since:
     * no check-in, renewal, payment, collection, freeze or added phone. Touched members are
     * listed for a person to decide. $dryRun only reports.
     */
    public static function undo(PDO $db, int $courtId, bool $dryRun = false, ?string $now = null): array
    {
        $now ??= OnboardingCase::now();
        $stmt = $db->prepare("SELECT * FROM import_batches WHERE court_id = ? AND kind = 'members' AND status = 'committed' ORDER BY id DESC LIMIT 1");
        $stmt->execute([$courtId]);
        $batch = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$batch) OnboardingCase::fail(404, 'NOTHING_TO_UNDO', 'There is no member import to undo.');
        $limit = (new DateTimeImmutable((string)$batch['committed_at']))->modify('+' . self::UNDO_HOURS . ' hours')->format('Y-m-d H:i:s');
        if ($now > $limit) OnboardingCase::fail(409, 'UNDO_EXPIRED', 'Undo is only possible for 24 hours after confirming.');

        $subs = $db->prepare("SELECT us.*, ir.target_type, ir.data_json, u.placeholder_court_id FROM import_rows ir
                              JOIN user_subscriptions us ON us.id = ir.target_id
                              JOIN users u ON u.id = us.user_id
                              WHERE ir.batch_id = ? AND ir.result = 'imported'");
        $subs->execute([(int)$batch['id']]);
        $removable = [];
        $touched = [];
        foreach ($subs->fetchAll(PDO::FETCH_ASSOC) as $s) {
            $why = self::touched($db, $s, (string)$batch['committed_at']);
            if ($why) {
                $name = $db->prepare('SELECT name FROM users WHERE id = ?');
                $name->execute([(int)$s['user_id']]);
                $touched[] = ['subscription_id' => (int)$s['id'], 'user_id' => (int)$s['user_id'], 'name' => (string)$name->fetchColumn(), 'why' => $why];
            } else {
                $removable[] = $s;
            }
        }
        if ($dryRun) return ['would_remove' => count($removable), 'touched' => $touched];

        $db->beginTransaction();
        try {
            foreach ($removable as $s) {
                $db->prepare("DELETE FROM opening_balances WHERE subscription_id = ? AND kind = 'member_due'")->execute([(int)$s['id']]);
                $db->prepare('DELETE FROM user_subscriptions WHERE id = ?')->execute([(int)$s['id']]);
                $db->prepare("UPDATE import_rows SET result = 'undone' WHERE id = ?")->execute([(int)$s['import_row_id']]);
                if (str_contains((string)$s['target_type'], 'new_user')) self::removeUnusedImportedUser($db, (int)$s['user_id']);
            }
            $db->prepare('UPDATE import_batches SET status = ?, undone_at = ?, updated_at = ? WHERE id = ?')
               ->execute([$touched ? 'partly_undone' : 'undone', $now, $now, (int)$batch['id']]);
            $db->commit();
        } catch (Throwable $e) {
            if ($db->inTransaction()) $db->rollBack();
            throw $e;
        }
        return ['removed' => count($removable), 'touched' => $touched];
    }

    /** Why an imported membership must stay, or null when nobody has touched it. */
    private static function touched(PDO $db, array $s, string $since): ?string
    {
        $q = function (string $sql, array $args) use ($db): bool {
            try { $st = $db->prepare($sql); $st->execute($args); return (bool)$st->fetchColumn(); }
            catch (PDOException $e) { return false; }
        };
        if ($q('SELECT 1 FROM member_visits WHERE subscription_id = ?', [(int)$s['id']])) return 'checked in';
        if (!empty($s['frozen_from'])) return 'frozen';
        if (!empty($s['desk_amount'])) return 'paid at the desk';
        if ($q("SELECT 1 FROM opening_balances WHERE court_id = ? AND user_id = ? AND kind = 'collection'", [(int)$s['court_id'], (int)$s['user_id']])) return 'paid what they owed';
        if ($q("SELECT 1 FROM user_subscriptions WHERE court_id = ? AND user_id = ? AND id <> ? AND (source IS NULL OR source <> 'import')", [(int)$s['court_id'], (int)$s['user_id'], (int)$s['id']])) return 'renewed';
        if ($s['status'] === 'cancelled') return 'edited';
        $typedPhone = trim((string)(json_decode((string)($s['data_json'] ?? ''), true)['phone'] ?? ''));
        if ($typedPhone === '' && $s['placeholder_court_id'] === null) return 'phone added';
        return null;
    }

    /** An account the import created is removed only if it was never used for anything else. */
    private static function removeUnusedImportedUser(PDO $db, int $userId): void
    {
        $used = function (string $sql) use ($db, $userId): bool {
            try { $st = $db->prepare($sql); $st->execute([$userId]); return (bool)$st->fetchColumn(); }
            catch (PDOException $e) { return false; }
        };
        if ($used('SELECT 1 FROM user_subscriptions WHERE user_id = ?')) return;
        if ($used('SELECT 1 FROM bookings WHERE user_id = ?')) return;
        if ($used('SELECT 1 FROM user_sessions WHERE user_id = ?')) return;
        if ($used('SELECT 1 FROM users WHERE id = ? AND auth_token IS NOT NULL')) return;
        $db->prepare('DELETE FROM opening_balances WHERE user_id = ?')->execute([$userId]);
        $db->prepare('DELETE FROM users WHERE id = ?')->execute([$userId]);
    }
}
