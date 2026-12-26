<?php

require_once __DIR__ . '/BusinessCategory.php';
require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/Notify.php';

/**
 * Licence checks (docs/services/LICENCES.md). Kinds marked 'licence' in BusinessCategory
 * (electricians, pest control, health care) stay hidden from customers until a KoCourt admin
 * has approved the business's licence or registration, and hide again when it runs out.
 *
 * The business sends the number, the name on it, who issued it, its end date and a photo or PDF
 * of the certificate. The certificate is private: only the owner and admins can open it.
 * courts.licence_until holds the approved licence's end date (NO_END when it has none), so the
 * visibility rule (VenuePublicationPolicy) needs no join.
 */
final class LicenceCheck
{
    public const PENDING = 'pending';
    public const APPROVED = 'approved';
    public const REJECTED = 'rejected';
    public const REPLACED = 'replaced'; // a newer one was sent or approved
    public const REVOKED = 'revoked';   // an admin took an approval back

    /** End date stored for a licence with none (some registrations are for life). */
    public const NO_END = '9999-12-31';
    public const MAX_BYTES = 5 * 1024 * 1024;
    public const TYPES = ['image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp', 'application/pdf' => 'pdf'];
    /** Days before the end date that the owner is reminded. */
    public const REMIND_DAYS = [30, 7];

    /**
     * What each kind shows, in India first (Tamil Nadu bodies). The admin checks the certificate
     * against this; issued_by is only a suggestion the business can change.
     */
    public const DOCS = [
        'electrician' => ['doc' => 'Electrical contractor licence or wireman permit', 'issued_by' => 'Tamil Nadu Electrical Licensing Board'],
        'pest_control' => ['doc' => 'Pest control operator licence (Insecticides Act)', 'issued_by' => 'Department of Agriculture, Tamil Nadu'],
        'clinic' => ['doc' => "Doctor's registration", 'issued_by' => 'Tamil Nadu Medical Council'],
        'dentist' => ['doc' => "Dentist's registration", 'issued_by' => 'Tamil Nadu State Dental Council'],
        'lab_test' => ['doc' => 'Clinical establishment registration', 'issued_by' => 'Directorate of Public Health, Tamil Nadu'],
        'siddha' => ['doc' => 'Registration as a Siddha or Ayurveda doctor', 'issued_by' => 'Tamil Nadu Board of Indian Medicine'],
        'physiotherapy' => ['doc' => "Physiotherapist's registration", 'issued_by' => 'Tamil Nadu State Council for Physiotherapy'],
        'termite_control' => ['doc' => "Pest control operator licence (Insecticides Act)", 'issued_by' => 'Department of Agriculture, Tamil Nadu'],
        'eye_clinic' => ['doc' => "Doctor's or optometrist's registration", 'issued_by' => 'Tamil Nadu Medical Council'],
        'vet_clinic' => ['doc' => "Veterinary practitioner registration", 'issued_by' => 'Tamil Nadu State Veterinary Council'],
    ];

    /** Whether a kind must show a licence before customers can find it. */
    public static function needed(?string $category): bool
    {
        return $category !== null && !empty(BusinessCategory::ALL[$category]['licence']);
    }

    /** @return list<string> every kind that needs a licence */
    public static function kinds(): array
    {
        return array_values(array_filter(array_keys(BusinessCategory::ALL), [self::class, 'needed']));
    }

    public static function today(): string
    {
        return substr(DayBooking::now(), 0, 10);
    }

    /** Whether a place can be shown: its kind needs no licence, or its approved licence is in date. */
    public static function cleared(array $court, ?string $today = null): bool
    {
        if (!self::needed($court['category'] ?? null)) return true;
        $until = $court['licence_until'] ?? null; // a row read without the column stays hidden
        return $until !== null && $until !== '' && substr((string)$until, 0, 10) >= ($today ?? self::today());
    }

    /** SQL for the same rule. $alias is the courts table alias. */
    public static function clearedSql(string $alias = 'c', ?string $today = null): string
    {
        $a = preg_replace('/[^A-Za-z0-9_]/', '', $alias) ?: 'c';
        $kinds = implode(',', array_map(fn($k) => "'" . preg_replace('/[^a-z_]/', '', $k) . "'", self::kinds()));
        $day = preg_replace('/[^0-9-]/', '', $today ?? self::today());
        return "($a.category IS NULL OR $a.category NOT IN ($kinds) OR $a.licence_until >= '$day')";
    }

    // ── Rules (no database) ────────────────────────────────────────────────

    /**
     * The fields a business sends, cleaned. Throws InvalidArgumentException with words for the form.
     * @return array{number:string, holder_name:string, issued_by:string, valid_until:?string}
     */
    public static function clean(string $category, array $b, ?string $today = null): array
    {
        if (!self::needed($category)) throw new InvalidArgumentException('This kind of business needs no licence check');
        $number = strtoupper(trim(preg_replace('/\s+/', ' ', (string)($b['number'] ?? ''))));
        if ($number === '') throw new InvalidArgumentException('Enter the licence or registration number');
        if (strlen($number) < 3 || strlen($number) > 40 || !preg_match('#^[A-Z0-9][A-Z0-9 ./-]*$#', $number)) {
            throw new InvalidArgumentException('Enter the number as it is on the certificate: letters, digits, / . or -');
        }
        $holder = trim(preg_replace('/\s+/', ' ', (string)($b['holder_name'] ?? '')));
        if (mb_strlen($holder) < 2 || mb_strlen($holder) > 80) throw new InvalidArgumentException('Enter the name on the certificate');
        $issuedBy = trim(preg_replace('/\s+/', ' ', (string)($b['issued_by'] ?? '')));
        if ($issuedBy === '') $issuedBy = self::DOCS[$category]['issued_by'] ?? '';
        if (mb_strlen($issuedBy) < 2 || mb_strlen($issuedBy) > 120) throw new InvalidArgumentException('Say who issued it');
        $noEnd = filter_var($b['no_end_date'] ?? false, FILTER_VALIDATE_BOOLEAN);
        $until = trim((string)($b['valid_until'] ?? ''));
        if ($noEnd) {
            $until = null;
        } else {
            if ($until === '') throw new InvalidArgumentException('Enter the date it is valid until, or choose "No end date"');
            $d = DateTimeImmutable::createFromFormat('!Y-m-d', $until);
            if (!$d || $d->format('Y-m-d') !== $until) throw new InvalidArgumentException('Enter the end date as on the certificate');
            if ($until < ($today ?? self::today())) throw new InvalidArgumentException('This licence has already run out. Renew it first, then send the new one.');
        }
        return ['number' => $number, 'holder_name' => $holder, 'issued_by' => $issuedBy, 'valid_until' => $until];
    }

    /** The certificate's type from its bytes, or an error. @return string the file extension */
    public static function fileType(string $mime, int $bytes): string
    {
        if ($bytes <= 0) throw new InvalidArgumentException('Add a photo or PDF of the certificate');
        if ($bytes > self::MAX_BYTES) throw new InvalidArgumentException('The file is over 5 MB. Take a smaller photo, or send a PDF.');
        if (!isset(self::TYPES[$mime])) throw new InvalidArgumentException('Send a photo (JPG, PNG, WebP) or a PDF of the certificate');
        return self::TYPES[$mime];
    }

    /**
     * Where a place stands, for the business: none, pending, approved, expiring (within 30 days),
     * expired, rejected (the latest one sent was refused and nothing is approved).
     */
    public static function state(?array $approved, ?array $pending, ?array $rejected, ?string $today = null): string
    {
        $today ??= self::today();
        if ($pending) return self::PENDING;
        if ($approved) {
            $until = $approved['valid_until'] ?? null;
            if ($until !== null && $until < $today) return $rejected && $rejected['id'] > $approved['id'] ? self::REJECTED : 'expired';
            if ($until !== null && $until <= date('Y-m-d', strtotime("$today +30 days"))) return 'expiring';
            return self::APPROVED;
        }
        return $rejected ? self::REJECTED : 'none';
    }

    // ── With the database ──────────────────────────────────────────────────

    /**
     * Where certificates are kept, first choice first: LICENCE_DIR, else beside the web root
     * (public_html/backend/src → ~/kocourt_private/licences, which the web server never serves),
     * else backend/private/licences, which only its .htaccess keeps private.
     * @return list<string>
     */
    public static function dirs(): array
    {
        $env = getenv('LICENCE_DIR');
        return array_values(array_filter([$env ?: null, dirname(__DIR__, 3) . '/kocourt_private/licences', dirname(__DIR__) . '/private/licences']));
    }

    /** The folder new certificates go in: the first that can be written. */
    public static function dir(): string
    {
        foreach (self::dirs() as $dir) {
            if (!is_dir($dir)) @mkdir($dir, 0750, true);
            if (is_dir($dir) && is_writable($dir)) return rtrim($dir, '/');
        }
        throw new RuntimeException('No folder to keep licence files in');
    }

    /**
     * A business sends its licence. Any earlier one still waiting is replaced; an approved one stays
     * in force until the new one is approved, so a renewal never hides the business.
     * @param array{tmp_name:string, size:int, error:int} $file
     */
    public static function submit(PDO $db, array $court, array $user, array $b, ?array $file, bool $moveUploaded = true): array
    {
        $category = (string)($court['category'] ?? '');
        $clean = self::clean($category, $b);
        if (!$file || (int)($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) throw new InvalidArgumentException('Add a photo or PDF of the certificate');
        $finfo = finfo_open(FILEINFO_MIME_TYPE);
        $mime = (string)finfo_file($finfo, $file['tmp_name']);
        finfo_close($finfo);
        $ext = self::fileType($mime, (int)$file['size']);
        $name = 'lic_' . (int)$court['id'] . '_' . bin2hex(random_bytes(12)) . '.' . $ext;
        $path = self::dir() . '/' . $name;
        $ok = $moveUploaded ? move_uploaded_file($file['tmp_name'], $path) : copy($file['tmp_name'], $path);
        if (!$ok) throw new RuntimeException('Could not save the file');
        $db->beginTransaction();
        try {
            $db->prepare("UPDATE place_licences SET status = ? WHERE court_id = ? AND status = ?")->execute([self::REPLACED, (int)$court['id'], self::PENDING]);
            $db->prepare('INSERT INTO place_licences (court_id, category, number, holder_name, issued_by, valid_until, file_name, file_type, status, submitted_by, created_at)
                VALUES (?,?,?,?,?,?,?,?,?,?,?)')->execute([
                (int)$court['id'], $category, $clean['number'], $clean['holder_name'], $clean['issued_by'], $clean['valid_until'],
                $name, $mime, self::PENDING, (int)$user['id'], DayBooking::now(),
            ]);
            $db->commit();
        } catch (Throwable $e) {
            $db->rollBack();
            @unlink($path);
            throw $e;
        }
        return self::forOwner($db, $court);
    }

    /** What the business sees: what to send, and where its check stands. */
    public static function forOwner(PDO $db, array $court): array
    {
        $category = (string)($court['category'] ?? '');
        $rows = self::rows($db, (int)$court['id'], $category);
        $approved = $rows[self::APPROVED] ?? null;
        $pending = $rows[self::PENDING] ?? null;
        $rejected = $rows[self::REJECTED] ?? null;
        // A refusal older than what came after it is history, not news.
        if ($rejected && (($pending && $pending['id'] > $rejected['id']) || ($approved && $approved['id'] > $rejected['id']))) $rejected = null;
        return [
            'needed' => self::needed($category),
            'doc' => self::needed($category) ? self::DOCS[$category] ?? ['doc' => 'Licence or registration', 'issued_by' => ''] : null,
            'state' => self::needed($category) ? self::state($approved, $pending, $rejected) : 'none',
            'approved' => $approved ? self::view($approved, true) : null,
            'pending' => $pending ? self::view($pending, true) : null,
            'rejected' => $rejected ? self::view($rejected, true) : null,
        ];
    }

    /** The latest licence of each status for a place's current kind. @return array<string, array> */
    private static function rows(PDO $db, int $courtId, string $category): array
    {
        $stmt = $db->prepare('SELECT * FROM place_licences WHERE court_id = ? AND category = ? AND status IN (?,?,?) ORDER BY id DESC');
        $stmt->execute([$courtId, $category, self::APPROVED, self::PENDING, self::REJECTED]);
        $out = [];
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $r) $out[$r['status']] ??= $r;
        return $out;
    }

    /** One licence. The business and admins see the review; customers see only what proves it. */
    public static function view(array $r, bool $full): array
    {
        $out = [
            'number' => $r['number'], 'holder_name' => $r['holder_name'], 'issued_by' => $r['issued_by'],
            'valid_until' => $r['valid_until'],
        ];
        if (!$full) return $out;
        return ['id' => (int)$r['id'], 'category' => $r['category'], 'status' => $r['status'], 'reason' => $r['reason'],
            'file_type' => $r['file_type'], 'sent_at' => $r['created_at'], 'reviewed_at' => $r['reviewed_at']] + $out;
    }

    /** For a place's public page: the approved licence that is in date, or null. */
    public static function shown(PDO $db, array $court): ?array
    {
        if (!self::needed($court['category'] ?? null) || !self::cleared($court)) return null;
        $stmt = $db->prepare('SELECT * FROM place_licences WHERE court_id = ? AND category = ? AND status = ? ORDER BY id DESC LIMIT 1');
        $stmt->execute([(int)$court['id'], (string)$court['category'], self::APPROVED]);
        $r = $stmt->fetch(PDO::FETCH_ASSOC);
        return $r ? self::view($r, false) + ['checked' => true] : null;
    }

    /** After a change of kind: the place is cleared only by an approved licence for its new kind. */
    public static function sync(PDO $db, int $courtId, string $category): void
    {
        $until = null;
        if (self::needed($category)) {
            $stmt = $db->prepare('SELECT valid_until FROM place_licences WHERE court_id = ? AND category = ? AND status = ? ORDER BY id DESC LIMIT 1');
            $stmt->execute([$courtId, $category, self::APPROVED]);
            $v = $stmt->fetch(PDO::FETCH_ASSOC);
            if ($v) $until = $v['valid_until'] ?? self::NO_END;
        }
        $db->prepare('UPDATE courts SET licence_until = ? WHERE id = ?')->execute([$until, $courtId]);
    }

    public static function find(PDO $db, int $id): ?array
    {
        $stmt = $db->prepare('SELECT l.*, c.name AS place, c.owner_id, c.category AS place_category FROM place_licences l JOIN courts c ON c.id = l.court_id WHERE l.id = ?');
        $stmt->execute([$id]);
        return $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
    }

    /** The file path of a licence's certificate, when it is still there. */
    public static function filePath(array $r): ?string
    {
        $name = basename((string)$r['file_name']);
        if (!preg_match('/^lic_\d+_[0-9a-f]{24}\.(jpg|png|webp|pdf)$/', $name)) return null;
        foreach (self::dirs() as $dir) if (is_file("$dir/$name")) return "$dir/$name";
        return null;
    }

    // ── Admin review ───────────────────────────────────────────────────────

    /** Licences waiting for review (oldest first), or recent ones of another status. */
    public static function queue(PDO $db, string $status = self::PENDING): array
    {
        if (!in_array($status, [self::PENDING, self::APPROVED, self::REJECTED, self::REVOKED], true)) throw new InvalidArgumentException('Unknown status');
        $order = $status === self::PENDING ? 'l.id ASC' : 'l.reviewed_at DESC, l.id DESC';
        $stmt = $db->prepare("SELECT l.*, c.name AS place, c.location, c.category AS place_category, u.name AS owner_name, u.phone AS owner_phone
            FROM place_licences l JOIN courts c ON c.id = l.court_id LEFT JOIN users u ON u.id = c.owner_id
            WHERE l.status = ? ORDER BY $order LIMIT 200");
        $stmt->execute([$status]);
        return array_map(fn($r) => self::view($r, true) + [
            'place' => ['id' => (int)$r['court_id'], 'name' => $r['place'], 'location' => $r['location']],
            'kind' => BusinessCategory::ALL[$r['category']]['label'] ?? $r['category'],
            'doc' => self::DOCS[$r['category']]['doc'] ?? 'Licence or registration',
            'owner' => ['name' => $r['owner_name'], 'phone' => $r['owner_phone']],
            // A licence for a kind the place has since left can't be approved.
            'current_kind' => $r['category'] === $r['place_category'],
        ], $stmt->fetchAll(PDO::FETCH_ASSOC));
    }

    /**
     * An admin approves, rejects or takes back a licence. approve may correct the end date
     * (valid_until, or no_end_date); reject and revoke need a reason the business will read.
     */
    public static function review(PDO $db, int $id, array $admin, string $action, array $b): array
    {
        $r = self::find($db, $id);
        if (!$r) throw new DomainException('Licence not found', 404);
        $reason = trim(preg_replace('/\s+/', ' ', (string)($b['reason'] ?? '')));
        $now = DayBooking::now();
        $courtId = (int)$r['court_id'];
        if ($action === 'approve') {
            if ($r['status'] !== self::PENDING) throw new DomainException('Only a licence waiting for review can be approved', 409);
            if ($r['category'] !== $r['place_category']) throw new DomainException('The business changed its kind since it sent this. Reject it, so they send the right one.', 409);
            $until = $r['valid_until'];
            if (array_key_exists('valid_until', $b) || array_key_exists('no_end_date', $b)) {
                $until = self::clean($r['category'], ['number' => $r['number'], 'holder_name' => $r['holder_name'], 'issued_by' => $r['issued_by']] + $b)['valid_until'];
            } elseif ($until !== null && $until < self::today()) {
                throw new InvalidArgumentException('This licence has run out. Reject it and ask for the renewed one.');
            }
            $db->beginTransaction();
            try {
                $db->prepare('UPDATE place_licences SET status = ? WHERE court_id = ? AND category = ? AND status = ?')->execute([self::REPLACED, $courtId, $r['category'], self::APPROVED]);
                $db->prepare('UPDATE place_licences SET status = ?, valid_until = ?, reason = NULL, reviewed_by = ?, reviewed_at = ? WHERE id = ?')
                    ->execute([self::APPROVED, $until, (int)$admin['id'], $now, $id]);
                $db->prepare('UPDATE courts SET licence_until = ? WHERE id = ?')->execute([$until ?? self::NO_END, $courtId]);
                $db->commit();
            } catch (Throwable $e) {
                $db->rollBack();
                throw $e;
            }
            Notify::once($db, (int)$r['owner_id'], 'licence', 'Licence approved',
                "{$r['place']} can now be found and booked on KoCourt. Customers see that your licence was checked.", $courtId, "licence-approved:$id", ['court_id' => (string)$courtId]);
        } elseif ($action === 'reject' || $action === 'revoke') {
            if ($reason === '' || mb_strlen($reason) > 300) throw new InvalidArgumentException('Say what is wrong, so the business can fix it (up to 300 letters)');
            $from = $action === 'reject' ? self::PENDING : self::APPROVED;
            if ($r['status'] !== $from) throw new DomainException($action === 'reject' ? 'Only a licence waiting for review can be rejected' : 'Only an approved licence can be taken back', 409);
            $db->beginTransaction();
            try {
                $db->prepare('UPDATE place_licences SET status = ?, reason = ?, reviewed_by = ?, reviewed_at = ? WHERE id = ?')
                    ->execute([$action === 'reject' ? self::REJECTED : self::REVOKED, $reason, (int)$admin['id'], $now, $id]);
                if ($action === 'revoke') $db->prepare('UPDATE courts SET licence_until = NULL WHERE id = ?')->execute([$courtId]);
                $db->commit();
            } catch (Throwable $e) {
                $db->rollBack();
                throw $e;
            }
            $title = $action === 'reject' ? 'Licence not approved' : 'Licence check withdrawn';
            $body = $action === 'reject'
                ? "We could not approve the licence for {$r['place']}: $reason Send it again from Business setup."
                : "{$r['place']} is hidden from customers: $reason Send a valid licence from Business setup.";
            Notify::once($db, (int)$r['owner_id'], 'licence', $title, $body, $courtId, "licence-$action:$id", ['court_id' => (string)$courtId]);
        } else {
            throw new InvalidArgumentException('Choose approve, reject or revoke');
        }
        $after = self::find($db, $id);
        return self::view($after, true);
    }

    // ── Reminders (hourly script) ──────────────────────────────────────────

    /**
     * Reminds owners 30 and 7 days before an approved licence ends, and tells them on the day it
     * has run out (the place is hidden by then). Each message is sent once.
     * @return int messages sent
     */
    public static function reminders(PDO $db, ?string $today = null): int
    {
        $today ??= self::today();
        $stmt = $db->prepare("SELECT l.id, l.valid_until, l.court_id, c.name AS place, c.owner_id FROM place_licences l
            JOIN courts c ON c.id = l.court_id AND c.category = l.category
            WHERE l.status = ? AND l.valid_until IS NOT NULL AND l.valid_until <= ? AND l.valid_until >= ?");
        $stmt->execute([self::APPROVED, date('Y-m-d', strtotime("$today +30 days")), date('Y-m-d', strtotime("$today -7 days"))]);
        $sent = 0;
        foreach ($stmt->fetchAll(PDO::FETCH_ASSOC) as $l) {
            $which = self::reminderFor((string)$l['valid_until'], $today);
            if ($which === null) continue;
            $day = date('j M Y', strtotime($l['valid_until']));
            [$title, $body] = $which === 'expired'
                ? ['Licence ran out', "{$l['place']} is hidden from customers: its licence ended on $day. Send the renewed one from Business setup."]
                : ['Licence ends soon', "The licence for {$l['place']} ends on $day. Send the renewed one from Business setup, so customers can still find you."];
            if (Notify::once($db, (int)$l['owner_id'], 'licence', $title, $body, (int)$l['court_id'], "licence-$which:{$l['id']}", ['court_id' => (string)$l['court_id']])) $sent++;
        }
        return $sent;
    }

    /** Which reminder is due for a licence ending on $until: '30', '7', 'expired' or none. */
    public static function reminderFor(string $until, string $today): ?string
    {
        if ($until < $today) return 'expired';
        $days = (int)((strtotime($until) - strtotime($today)) / 86400);
        foreach ([7, 30] as $d) if ($days <= $d) return (string)$d;
        return null;
    }
}
