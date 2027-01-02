<?php

/**
 * Push notifications through Firebase Cloud Messaging, HTTP v1 API.
 * (The legacy server-key API this used to call was switched off by Google in 2024.)
 *
 * Set FCM_SERVICE_ACCOUNT_FILE in .env to the path of the Firebase service-account JSON
 * (Firebase console > Project settings > Service accounts). Keep that file out of git
 * and out of the web root. With no file configured, sending quietly does nothing.
 */
class Push {

    /** Send to one device token. Returns false when the token is dead (app removed). */
    public static function send(string $fcmToken, string $title, string $body, array $data = []): bool {
        if ($fcmToken === '') return true;
        $account = self::account();
        if (!$account) return true;
        $access = self::accessToken($account);
        if (!$access) return true;

        $payload = json_encode(['message' => self::message($fcmToken, $title, $body, $data)]);
        $ch = curl_init('https://fcm.googleapis.com/v1/projects/' . rawurlencode($account['project_id']) . '/messages:send');
        curl_setopt_array($ch, [
            CURLOPT_POST           => true,
            CURLOPT_HTTPHEADER     => ['Authorization: Bearer ' . $access, 'Content-Type: application/json'],
            CURLOPT_POSTFIELDS     => $payload,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT        => 5,
        ]);
        $response = (string)curl_exec($ch);
        $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);
        return !self::tokenIsDead($status, $response);
    }

    /**
     * Send to every phone and browser the user signed in on, in the app the notice belongs to:
     * the business app for notices to a business's owner or staff, the customer app for the rest,
     * and the website for both. $data['app'] ('customer', 'business' or 'all') overrides the choice.
     * Dead tokens are removed.
     */
    public static function sendToUser(int $userId, string $title, string $body, array $data = []): void {
        if (!$userId || !self::account()) return;
        try {
            $db = Database::getConnection();
            $app = self::appFor($db, $userId, $data);
            unset($data['app']);
            // Which side it is for, so the website (which serves both) opens the right page.
            if ($app !== 'all') $data['for'] = $app;
            foreach (self::tokens($db, $userId, $app) as $token) {
                if (!self::send($token, $title, $body, $data)) self::forget($db, $userId, $token);
            }
        } catch (\Throwable $e) { /* a failed push must never break the request that sent it */ }
    }

    /** 'customer', 'business' or 'all'. */
    public static function appFor(PDO $db, int $userId, array $data): string {
        $asked = (string)($data['app'] ?? '');
        if (in_array($asked, ['customer', 'business', 'all'], true)) return $asked;
        $courtId = (int)($data['court_id'] ?? 0);
        if ($courtId > 0) {
            $stmt = $db->prepare('SELECT 1 FROM courts WHERE id = ? AND owner_id = ?
                                  UNION SELECT 1 FROM court_staff WHERE court_id = ? AND user_id = ? LIMIT 1');
            $stmt->execute([$courtId, $userId, $courtId, $userId]);
            if ($stmt->fetchColumn()) return 'business';
        }
        return 'customer';
    }

    /** The device tokens to send to. A user with no saved devices still has the old single token. */
    public static function tokens(PDO $db, int $userId, string $app): array {
        $tokens = [];
        try {
            $sql = 'SELECT token FROM push_devices WHERE user_id = ?' . ($app === 'all' ? '' : " AND app IN (?, 'web')");
            $stmt = $db->prepare($sql);
            $stmt->execute($app === 'all' ? [$userId] : [$userId, $app]);
            $tokens = $stmt->fetchAll(PDO::FETCH_COLUMN);
            $any = $db->prepare('SELECT 1 FROM push_devices WHERE user_id = ? LIMIT 1');
            $any->execute([$userId]);
            if ($any->fetchColumn()) return array_values(array_unique(array_map('strval', $tokens)));
        } catch (PDOException $e) { /* table not made yet: fall back to the old token */ }
        if ($app === 'business') return [];
        $stmt = $db->prepare('SELECT fcm_token FROM users WHERE id = ? AND fcm_token IS NOT NULL LIMIT 1');
        $stmt->execute([$userId]);
        $old = (string)$stmt->fetchColumn();
        return $old !== '' ? [$old] : [];
    }

    /** Remember a device for this user (a phone signed in to another account moves over). */
    public static function remember(PDO $db, int $userId, string $token, string $app, string $platform): void {
        $app = in_array($app, ['customer', 'business', 'web'], true) ? $app : 'customer';
        $platform = in_array($platform, ['android', 'ios', 'web'], true) ? $platform : 'android';
        $db->prepare('INSERT INTO push_devices (token, user_id, app, platform) VALUES (?,?,?,?)
                      ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), app = VALUES(app), platform = VALUES(platform), updated_at = NOW()')
           ->execute([$token, $userId, $app, $platform]);
        // The old single-token column now only serves users who have no saved devices.
        $db->prepare('UPDATE users SET fcm_token = NULL WHERE fcm_token = ?')->execute([$token]);
    }

    /** Stop sending to a device: signed out there, or the app was removed. */
    public static function forget(PDO $db, int $userId, string $token): void {
        try { $db->prepare('DELETE FROM push_devices WHERE user_id = ? AND token = ?')->execute([$userId, $token]); } catch (PDOException $e) {}
        $db->prepare('UPDATE users SET fcm_token = NULL WHERE id = ? AND fcm_token = ?')->execute([$userId, $token]);
    }

    /** FCM v1 message body. Data values must all be strings. */
    public static function message(string $token, string $title, string $body, array $data): array {
        $strings = [];
        foreach ($data as $key => $value) {
            if ($value !== null) $strings[(string)$key] = is_scalar($value) ? (string)$value : json_encode($value);
        }
        $message = [
            'token'        => $token,
            'notification' => ['title' => $title, 'body' => $body],
            'android'      => ['priority' => 'HIGH', 'notification' => ['sound' => 'default', 'notification_priority' => 'PRIORITY_HIGH']
                + (($data['for'] ?? '') === 'business' ? ['channel_id' => 'new_orders'] : [])],
            'apns'         => ['payload' => ['aps' => ['sound' => 'default']]],
        ];
        if ($strings) $message['data'] = $strings;
        return $message;
    }

    /** 404 UNREGISTERED / 400 bad token: the app was removed or the token is stale. */
    public static function tokenIsDead(int $status, string $response): bool {
        if ($status === 404) return true;
        return $status === 400 && (str_contains($response, 'UNREGISTERED') || str_contains($response, 'registration token is not a valid'));
    }

    private static ?array $accountCache = null;

    private static function account(): ?array {
        if (self::$accountCache !== null) return self::$accountCache ?: null;
        $path = getenv('FCM_SERVICE_ACCOUNT_FILE') ?: '';
        $json = $path !== '' && is_readable($path) ? json_decode((string)file_get_contents($path), true) : null;
        $ok = is_array($json) && !empty($json['project_id']) && !empty($json['client_email']) && !empty($json['private_key']);
        self::$accountCache = $ok ? $json : [];
        return $ok ? $json : null;
    }

    /** OAuth access token from a signed JWT, cached on disk for its hour of life. */
    private static function accessToken(array $account): ?string {
        $cache = sys_get_temp_dir() . '/kocourt_fcm_' . md5($account['client_email']) . '.json';
        $saved = is_readable($cache) ? json_decode((string)file_get_contents($cache), true) : null;
        if (is_array($saved) && ($saved['expires'] ?? 0) > time() + 60) return $saved['token'];

        $now = time();
        $b64 = fn(string $raw) => rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
        $unsigned = $b64(json_encode(['alg' => 'RS256', 'typ' => 'JWT'])) . '.' . $b64(json_encode([
            'iss'   => $account['client_email'],
            'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
            'aud'   => 'https://oauth2.googleapis.com/token',
            'iat'   => $now,
            'exp'   => $now + 3600,
        ]));
        if (!openssl_sign($unsigned, $signature, $account['private_key'], OPENSSL_ALGO_SHA256)) return null;

        $ch = curl_init('https://oauth2.googleapis.com/token');
        curl_setopt_array($ch, [
            CURLOPT_POST           => true,
            CURLOPT_POSTFIELDS     => http_build_query([
                'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
                'assertion'  => $unsigned . '.' . $b64($signature),
            ]),
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT        => 5,
        ]);
        $reply = json_decode((string)curl_exec($ch), true);
        curl_close($ch);
        $token = is_array($reply) ? ($reply['access_token'] ?? null) : null;
        if (!$token) return null;
        @file_put_contents($cache, json_encode(['token' => $token, 'expires' => $now + (int)($reply['expires_in'] ?? 3600)]), LOCK_EX);
        @chmod($cache, 0600);
        return $token;
    }
}
