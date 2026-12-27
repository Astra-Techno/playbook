<?php

/**
 * Auth helper — validates Bearer token from Authorization header.
 *
 * Roles: 'admin' (full access) and 'user' (default).
 * Venue ownership is determined by courts.owner_id, not user role.
 * Staff access is via the court_staff table.
 *
 * Usage:
 *   $user = Auth::user();          // returns user row or null
 *   Auth::require();               // halts with 401 if not authenticated
 *   Auth::requireAdmin();          // halts with 401/403 if not admin
 *   Auth::requireSelf(int $id);    // halts unless token belongs to $id or admin
 */
class Auth
{
    private static ?array $resolved = null; // cache per request

    /** Return the authenticated user row (or null if no/invalid token). */
    public static function user(): ?array
    {
        if (self::$resolved !== null) return self::$resolved ?: null;

        $token = self::bearerToken();
        if ($token === '') {
            self::$resolved = [];
            return null;
        }

        $db  = Database::getConnection();
        $row = null;
        // One token per signed-in device (v42). Falls back to users.auth_token,
        // which holds tokens issued before user_sessions existed.
        try {
            $stmt = $db->prepare(
                "SELECT u.id, u.name, u.phone, u.role, u.avatar_url, s.last_used_at
                 FROM user_sessions s JOIN users u ON u.id = s.user_id
                 WHERE s.token = ? LIMIT 1"
            );
            $stmt->execute([$token]);
            $row = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
            if ($row) {
                // Touch at most hourly to keep reads cheap.
                $last = $row['last_used_at'] ? strtotime($row['last_used_at']) : 0;
                if ($last < time() - 3600) {
                    $db->prepare("UPDATE user_sessions SET last_used_at = NOW() WHERE token = ?")->execute([$token]);
                }
                unset($row['last_used_at']);
            }
        } catch (\PDOException $e) {
            $row = null; // table not migrated yet
        }
        if (!$row) {
            $stmt = $db->prepare(
                "SELECT id, name, phone, role, avatar_url FROM users WHERE auth_token = ? LIMIT 1"
            );
            $stmt->execute([$token]);
            $row = $stmt->fetch(PDO::FETCH_ASSOC) ?: null;
        }

        // A blocked account is signed out everywhere when blocked; this also stops any token left.
        if ($row) {
            try {
                $s = $db->prepare('SELECT suspended_at FROM users WHERE id = ?');
                $s->execute([(int)$row['id']]);
                if ($s->fetchColumn()) $row = null;
            } catch (\PDOException $e) { /* before v58 */ }
        }

        self::$resolved = $row ?? [];
        return $row;
    }

    /** Most devices one account stays signed in on; the oldest sign-in goes first. */
    public const MAX_SESSIONS = 10;

    /**
     * Start a session for a new sign-in and return its token. Earlier devices stay
     * signed in. users.auth_token also gets the newest token, for older code paths.
     */
    public static function issue(\PDO $db, int $userId): string
    {
        $token = bin2hex(random_bytes(32)); // 64-char hex token
        try {
            // Keep a token issued before v42 working on the device that holds it.
            $db->prepare("INSERT IGNORE INTO user_sessions (user_id, token, created_at)
                          SELECT id, auth_token, NOW() FROM users WHERE id = ? AND auth_token IS NOT NULL AND CHAR_LENGTH(auth_token) = 64")
               ->execute([$userId]);
            $db->prepare("INSERT INTO user_sessions (user_id, token, created_at, last_used_at) VALUES (?, ?, NOW(), NOW())")
               ->execute([$userId, $token]);
            $ids = $db->prepare("SELECT id FROM user_sessions WHERE user_id = ? ORDER BY COALESCE(last_used_at, created_at) DESC, id DESC");
            $ids->execute([$userId]);
            $old = array_slice($ids->fetchAll(\PDO::FETCH_COLUMN), self::MAX_SESSIONS);
            if ($old) {
                $in = implode(',', array_fill(0, count($old), '?'));
                $db->prepare("DELETE FROM user_sessions WHERE id IN ($in)")->execute(array_map('intval', $old));
            }
        } catch (\PDOException $e) {
            // Before the v42 migration: single token on users, as before.
        }
        $db->prepare("UPDATE users SET auth_token = ? WHERE id = ?")->execute([$token, $userId]);
        return $token;
    }

    /** Sign out this device only. Other devices stay signed in. */
    public static function revokeCurrent(\PDO $db, int $userId): void
    {
        $token = self::bearerToken();
        try {
            $db->prepare("DELETE FROM user_sessions WHERE user_id = ? AND token = ?")->execute([$userId, $token]);
        } catch (\PDOException $e) {
        }
        $db->prepare("UPDATE users SET auth_token = NULL WHERE id = ? AND auth_token = ?")->execute([$userId, $token]);
        self::$resolved = null;
    }

    /** Sign out every device (account deletion). */
    public static function revokeAll(\PDO $db, int $userId): void
    {
        try {
            $db->prepare("DELETE FROM user_sessions WHERE user_id = ?")->execute([$userId]);
        } catch (\PDOException $e) {
        }
        $db->prepare("UPDATE users SET auth_token = NULL WHERE id = ?")->execute([$userId]);
    }

    /** Bearer token from the headers Apache and LiteSpeed actually keep. */
    private static function bearerToken(): string
    {
        $candidates = [
            $_SERVER['HTTP_AUTHORIZATION'] ?? '',
            $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ?? '',
            $_SERVER['Authorization'] ?? '',
            getenv('HTTP_AUTHORIZATION') ?: '',
            getenv('REDIRECT_HTTP_AUTHORIZATION') ?: '',
            $_SERVER['HTTP_X_AUTHORIZATION'] ?? '',
            $_SERVER['REDIRECT_HTTP_X_AUTHORIZATION'] ?? '',
            getenv('HTTP_X_AUTHORIZATION') ?: '',
            getenv('REDIRECT_HTTP_X_AUTHORIZATION') ?: '',
            $_SERVER['HTTP_X_AUTH_TOKEN'] ?? '',
            $_SERVER['REDIRECT_HTTP_X_AUTH_TOKEN'] ?? '',
            getenv('HTTP_X_AUTH_TOKEN') ?: '',
            getenv('REDIRECT_HTTP_X_AUTH_TOKEN') ?: '',
        ];
        if (function_exists('getallheaders')) {
            foreach (getallheaders() ?: [] as $name => $value) {
                if (strcasecmp((string) $name, 'Authorization') === 0
                    || strcasecmp((string) $name, 'X-Authorization') === 0
                    || strcasecmp((string) $name, 'X-Auth-Token') === 0) {
                    $candidates[] = (string) $value;
                }
            }
        }
        if (function_exists('apache_request_headers')) {
            foreach (apache_request_headers() ?: [] as $name => $value) {
                if (strcasecmp((string) $name, 'Authorization') === 0
                    || strcasecmp((string) $name, 'X-Authorization') === 0
                    || strcasecmp((string) $name, 'X-Auth-Token') === 0) {
                    $candidates[] = (string) $value;
                }
            }
        }
        foreach ($candidates as $header) {
            $header = trim((string) $header);
            if (preg_match('/Bearer\s+(\S+)/i', $header, $match)) {
                return $match[1];
            }
            if ($header !== '' && !str_contains($header, ' ')) {
                return $header;
            }
        }
        return '';
    }

    /** Halt with 401 if not authenticated. Returns user row. */
    public static function require(): array
    {
        $user = self::user();
        if (!$user) {
            http_response_code(401);
            // Both keys: Flutter reads message then error; older clients read error.
            echo json_encode(['error' => 'Unauthenticated', 'message' => 'Please sign in again.']);
            exit();
        }
        return $user;
    }

    /**
     * @deprecated Use Auth::require() instead. Any authenticated user can manage venues.
     * Kept as alias to avoid breaking existing calls during migration.
     */
    public static function requireOwner(): array
    {
        return self::require();
    }

    /** Halt unless authenticated user is admin. Returns user row. */
    public static function requireAdmin(): array
    {
        $user = self::require();
        if ($user['role'] !== 'admin') {
            http_response_code(403);
            echo json_encode(['error' => 'Admin access required']);
            exit();
        }
        return $user;
    }

    /**
     * Halt unless the token belongs to $userId or is an admin.
     * Prevents one user from modifying another user's data.
     */
    public static function requireSelf(int $userId): array
    {
        $user = self::require();
        if ((int)$user['id'] !== $userId && $user['role'] !== 'admin') {
            http_response_code(403);
            echo json_encode(['error' => 'Forbidden']);
            exit();
        }
        return $user;
    }
}
