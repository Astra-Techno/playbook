<?php
require_once __DIR__ . '/../CommerceSettings.php';

class SettingsController {
    private function scope(): ?int {
        $courtId = isset($_GET['court_id']) ? filter_var($_GET['court_id'], FILTER_VALIDATE_INT) : null;
        if ($courtId !== null && (!$courtId || $courtId < 1)) throw new InvalidArgumentException('Invalid venue');
        if ($courtId) {
            $stmt = Database::getConnection()->prepare('SELECT id FROM courts WHERE id = ?');
            $stmt->execute([$courtId]);
            if (!$stmt->fetchColumn()) throw new InvalidArgumentException('Venue not found');
        }
        return $courtId;
    }

    /** ?category=hall: the settings every venue of that kind starts from. */
    private function category(?int $courtId): ?string {
        if (!isset($_GET['category'])) return null;
        $category = (string)$_GET['category'];
        if ($courtId || !isset(CommerceSettings::CATEGORY_DEFAULTS[$category])) throw new InvalidArgumentException('Invalid venue category');
        return $category;
    }

    public function handle(): void {
        $user = Auth::requireAdmin();
        $db = Database::getConnection();
        try {
            $courtId = $this->scope();
            $category = $this->category($courtId);
            $key = CommerceSettings::KEY . ($courtId ? '.venue.' . $courtId : ($category ? '.category.' . $category : ''));
            if (in_array($_SERVER['REQUEST_METHOD'], ['PUT', 'DELETE'], true)) {
                $reset = $_SERVER['REQUEST_METHOD'] === 'DELETE';
                if ($reset && !$courtId && !$category) throw new InvalidArgumentException('Platform policy cannot be deleted');
                $body = json_decode(file_get_contents('php://input'), true, 512, JSON_THROW_ON_ERROR);
                $values = $reset ? ($category ? [] : ['venue.gst_registered' => false]) : ($body['values'] ?? null);
                if (!is_array($values) || (array_is_list($values) && !($reset && $category))) throw new InvalidArgumentException('values must be a settings object');
                if ($category) {
                    foreach (array_keys($values) as $field) {
                        if (!CommerceSettings::categoryField($field)) throw new InvalidArgumentException('Only booking, cancellation, fee and venue tax rate settings can be set for a kind of venue');
                    }
                }
                if ($courtId) {
                    foreach (array_keys($values) as $field) {
                        if (!str_starts_with($field, 'venue.') && !str_starts_with($field, 'cancellation.') && !str_starts_with($field, 'booking.')) throw new InvalidArgumentException('Only venue tax, booking and cancellation settings can be overridden');
                    }
                }
                // Serialize saves; stale forms fail instead of overwriting newer policy.
                $db->beginTransaction();
                $global = $db->prepare('SELECT `value` FROM config WHERE `key` = ? FOR UPDATE');
                $global->execute([CommerceSettings::KEY]);
                $stmt = $db->prepare('SELECT `value` FROM config WHERE `key` = ? FOR UPDATE');
                $stmt->execute([$key]);
                $old = $stmt->fetchColumn();
                $revision = hash('sha256', json_encode(CommerceSettings::load($db, $courtId, $category)));
                if (!hash_equals($revision, (string)($body['revision'] ?? ''))) {
                    $db->rollBack(); http_response_code(409);
                    echo json_encode(['message' => 'Settings changed. Reload before saving.']); return;
                }
                $merged = CommerceSettings::normalize(array_replace(CommerceSettings::load($db, $courtId, $category), $values));
                if (!$courtId && !$category) {
                    if ($merged['venue.gst_registered'] || $merged['venue.gstin'] !== '') throw new InvalidArgumentException('Configure venue GST registration individually by selecting a venue');
                    $overrides = $db->query("SELECT `value` FROM config WHERE `key` LIKE 'commerce_policy.venue.%'")->fetchAll(PDO::FETCH_COLUMN);
                    foreach ($overrides as $override) CommerceSettings::normalize(array_replace($merged, json_decode($override, true, 512, JSON_THROW_ON_ERROR)));
                }
                $next = ($courtId || $category) ? array_replace(json_decode($old ?: '{}', true), $values) : $merged;
                $json = $reset ? null : json_encode($next, JSON_THROW_ON_ERROR);
                if ($reset) $db->prepare('DELETE FROM config WHERE `key` = ?')->execute([$key]);
                else $db->prepare('INSERT INTO config (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)')->execute([$key, $json]);
                $db->prepare('INSERT INTO config_audit (config_key, old_value, new_value, actor_id) VALUES (?, ?, ?, ?)')->execute([$key, $old ?: null, $json, (int)$user['id']]);
                $db->commit();
            } elseif ($_SERVER['REQUEST_METHOD'] !== 'GET') {
                http_response_code(405); echo json_encode(['message' => 'Method not allowed']); return;
            }
            $values = CommerceSettings::load($db, $courtId, $category);
            $history = $db->prepare('SELECT id, actor_id, created_at FROM config_audit WHERE config_key = ? ORDER BY id DESC LIMIT 10');
            $history->execute([$key]);
            echo json_encode(['values' => $values, 'schema' => CommerceSettings::schema(), 'revision' => hash('sha256', json_encode($values)), 'history' => $history->fetchAll(PDO::FETCH_ASSOC)]);
        } catch (InvalidArgumentException | JsonException $e) {
            if ($db->inTransaction()) $db->rollBack();
            http_response_code(422);             echo json_encode(['message' => $e->getMessage()]);
        }
    }

    /** GET or POST /courts/:id/cancellation — the venue owner sets the refund windows. */
    public function venueCancellation(int $courtId): void {
        $user = Auth::require();
        $db = Database::getConnection();
        $own = $db->prepare('SELECT owner_id FROM courts WHERE id = ?');
        $own->execute([$courtId]);
        $ownerId = $own->fetchColumn();
        if ($ownerId === false) {
            http_response_code(404);
            echo json_encode(['message' => 'Venue not found']);
            return;
        }
        if ((int)$ownerId !== (int)$user['id'] && ($user['role'] ?? '') !== 'admin') {
            http_response_code(403);
            echo json_encode(['message' => 'Forbidden']);
            return;
        }
        $key = CommerceSettings::KEY . '.venue.' . $courtId;
        try {
            if ($_SERVER['REQUEST_METHOD'] === 'POST') {
                $body = json_decode(file_get_contents('php://input'), true, 512, JSON_THROW_ON_ERROR);
                if (!is_array($body)) {
                    throw new InvalidArgumentException('Cancellation terms are required');
                }
                // All four values must be sent as numbers: a blank form must never save as 0/0/0/0
                // (a 0-hour full-refund window means a full refund right up to the start).
                foreach (['full_hours', 'partial_hours', 'partial_percent', 'late_percent'] as $field) {
                    if (!isset($body[$field]) || !is_numeric($body[$field])) {
                        throw new InvalidArgumentException('Fill in all four cancellation values.');
                    }
                }
                $values = [
                    'cancellation.enabled' => true,
                    'cancellation.full_hours' => (float)($body['full_hours'] ?? 0),
                    'cancellation.partial_hours' => (float)($body['partial_hours'] ?? 0),
                    'cancellation.partial_percent' => (float)($body['partial_percent'] ?? 0),
                    'cancellation.late_percent' => (float)($body['late_percent'] ?? 0),
                ];
                $merged = CommerceSettings::normalize(array_replace(CommerceSettings::load($db, $courtId), $values));
                $stored = json_decode($this->configValue($db, $key) ?: '{}', true, 512, JSON_THROW_ON_ERROR);
                if (!is_array($stored)) {
                    $stored = [];
                }
                foreach ($values as $field => $_) {
                    $stored[$field] = $merged[$field];
                }
                $json = json_encode($stored, JSON_THROW_ON_ERROR);
                $old = $this->configValue($db, $key);
                $db->prepare('INSERT INTO config (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = VALUES(`value`)')->execute([$key, $json]);
                $db->prepare('INSERT INTO config_audit (config_key, old_value, new_value, actor_id) VALUES (?, ?, ?, ?)')->execute([$key, $old ?: null, $json, (int)$user['id']]);
            } elseif ($_SERVER['REQUEST_METHOD'] !== 'GET') {
                http_response_code(405);
                echo json_encode(['message' => 'Method not allowed']);
                return;
            }
            $loaded = CommerceSettings::load($db, $courtId);
            echo json_encode([
                'full_hours' => $loaded['cancellation.full_hours'],
                'partial_hours' => $loaded['cancellation.partial_hours'],
                'partial_percent' => $loaded['cancellation.partial_percent'],
                'late_percent' => $loaded['cancellation.late_percent'],
            ]);
        } catch (InvalidArgumentException | JsonException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }

    private function configValue(PDO $db, string $key): mixed {
        $stmt = $db->prepare('SELECT `value` FROM config WHERE `key` = ?');
        $stmt->execute([$key]);
        return $stmt->fetchColumn();
    }
}
