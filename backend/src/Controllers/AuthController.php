<?php

require_once __DIR__ . '/../Models/User.php';
require_once __DIR__ . '/../../config/ping4sms.php';

class AuthController {

    // ── Private helpers ────────────────────────────────────────────────────────

    /** Strip non-digits, return 10-digit number (drop leading 91 if present) */
    private function normalizePhone(string $phone): string {
        $clean = preg_replace('/\D/', '', $phone);
        if (strlen($clean) === 12 && substr($clean, 0, 2) === '91') {
            return substr($clean, 2);
        }
        return $clean;
    }

    private const OTP_RESEND_SECONDS = 25;  // the apps count down 30 s before Resend
    private const OTP_SENDS_PER_HOUR = 5;

    /**
     * Seconds until this phone may get another SMS code, or null if it may now.
     * Each SMS costs money and a fresh code resets the 5-wrong-tries limit, so
     * unlimited sends would allow SMS flooding and guessing a 4-digit code.
     */
    private function otpSendWait(string $phone): ?int {
        $db = Database::getConnection();
        $db->prepare("DELETE FROM otp_sends WHERE sent_at < DATE_SUB(NOW(), INTERVAL 1 HOUR)")->execute();
        $stmt = $db->prepare("SELECT COUNT(*) AS n,
                TIMESTAMPDIFF(SECOND, MAX(sent_at), NOW()) AS since_last,
                TIMESTAMPDIFF(SECOND, NOW(), DATE_ADD(MIN(sent_at), INTERVAL 1 HOUR)) AS window_left
            FROM otp_sends WHERE phone = ?");
        $stmt->execute([$phone]);
        $row = $stmt->fetch(PDO::FETCH_ASSOC);
        if ((int)$row['n'] >= self::OTP_SENDS_PER_HOUR) return max(1, (int)$row['window_left']);
        if ((int)$row['n'] > 0 && (int)$row['since_last'] < self::OTP_RESEND_SECONDS) {
            return self::OTP_RESEND_SECONDS - (int)$row['since_last'];
        }
        $db->prepare("INSERT INTO otp_sends (phone) VALUES (?)")->execute([$phone]);
        return null;
    }

    private static function smsMissing(): bool { return !PING4SMS_KEY || !PING4SMS_TEMPLATE_ID; }

    /**
     * Demo sign-in (no SMS, code 1234) is for local copies and CI only: the SMS settings are
     * missing AND .env says APP_DEBUG=true. On any other server a missing setting refuses
     * sign-in instead of letting 1234 open every account.
     */
    private static function demoOtp(): bool
    {
        return self::smsMissing() && strtolower((string)getenv('APP_DEBUG')) === 'true';
    }

    /** Generate a 4-digit OTP, store in otp_tokens, send via ping4sms.
     *  Returns true on success, false on SMS failure. Demo mode skips sending. */
    private function generateAndSendOtp(string $phone): bool {
        $otp     = str_pad((string)random_int(1000, 9999), 4, '0', STR_PAD_LEFT);

        $db = Database::getConnection();
        // Delete any old tokens for this phone, then insert new one
        $db->prepare("DELETE FROM otp_tokens WHERE phone = ?")->execute([$phone]);
        // Expiry uses the database clock, the one verifyOtpFromDB() compares with NOW():
        // a PHP timestamp would drift by the gap between PHP's and MySQL's time zones.
        $db->prepare("INSERT INTO otp_tokens (phone, otp, expires_at) VALUES (?, ?, DATE_ADD(NOW(), INTERVAL 15 MINUTE))")
           ->execute([$phone, $otp]);

        // Demo mode — no ping4sms key configured
        if (!PING4SMS_KEY || !PING4SMS_TEMPLATE_ID) {
            return true; // OTP stored as 4-digit random; caller returns demo=true
        }

        $number  = $this->normalizePhone($phone);
        $message = 'Dear User, your OTP to login to KoCourt is ' . $otp
                 . '. This OTP is valid for 15 minutes. Do not share this OTP. - KoCourt';
        $url = PING4SMS_BASE_URL . '?' . http_build_query([
            'key'        => PING4SMS_KEY,
            'route'      => PING4SMS_ROUTE,
            'sender'     => PING4SMS_SENDER,
            'number'     => $number,
            'sms'        => $message,
            'templateid' => PING4SMS_TEMPLATE_ID,
        ]);

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_SSL_VERIFYPEER => true,
            CURLOPT_TIMEOUT        => 10,
        ]);
        curl_exec($ch);
        $httpCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);

        return $httpCode === 200;
    }

    /** Check OTP against otp_tokens table without consuming it. */
    private function verifyOtpFromDB(string $phone, string $otp): bool {
        $db   = Database::getConnection();
        $stmt = $db->prepare(
            "SELECT id FROM otp_tokens WHERE phone = ? AND otp = ? AND expires_at > NOW() LIMIT 1"
        );
        $stmt->execute([$phone, $otp]);
        return (bool)$stmt->fetch();
    }

    /** Consume (delete) the OTP token after successful login/register. */
    private function consumeOtp(string $phone): void {
        Database::getConnection()
            ->prepare("DELETE FROM otp_tokens WHERE phone = ?")
            ->execute([$phone]);
    }

    // POST /api/auth/send-otp { "phone": "9876543210" }
    public function sendOtp() {
        $data = json_decode(file_get_contents("php://input"));
        if (empty($data->phone)) {
            http_response_code(400);
            echo json_encode(["message" => "Phone number required"]);
            return;
        }
        if (!preg_match('/^\d{10}$/', (string)$data->phone)) {
            http_response_code(422);
            echo json_encode(["message" => "Enter your 10-digit mobile number"]);
            return;
        }

        $demo = self::demoOtp();
        if (!$demo && self::smsMissing()) {
            // A live server without its SMS settings must not fall back to the demo code.
            error_log('[Reservd] OTP refused: PING4SMS_KEY or PING4SMS_TEMPLATE_ID is not set and APP_DEBUG is not true');
            http_response_code(503);
            echo json_encode(["message" => "Sign-in is unavailable right now. Please try again later."]);
            return;
        }
        if (!$demo && ($wait = $this->otpSendWait((string)$data->phone)) !== null) {
            http_response_code(429);
            header('Retry-After: ' . $wait);
            echo json_encode(["message" => $wait > 60
                ? "Too many codes requested for this number. Try again in " . ceil($wait / 60) . " minutes."
                : "Wait $wait seconds before asking for a new code."]);
            return;
        }
        $sent = $this->generateAndSendOtp($data->phone);

        if ($sent) {
            http_response_code(200);
            echo json_encode(array_filter(["message" => "OTP sent", "demo" => $demo ?: null]));
        } else {
            http_response_code(502);
            echo json_encode(["message" => "Failed to send OTP. Please try again."]);
        }
    }

    // Check if phone exists - to decide whether to show "Enter Name" fields
    // POST /api/auth/check-phone { "phone": "123" }
    public function checkPhone() {
        $data = json_decode(file_get_contents("php://input"));
        
        if(!empty($data->phone)) {
            $user = new User();
            $user->phone = $data->phone;
            $exists = $user->phoneExists();
            
            http_response_code(200);
            echo json_encode(["exists" => $exists]);
        } else {
            http_response_code(400);
            echo json_encode(["message" => "Phone number required"]);
        }
    }

    // Verify OTP and Login/Register
    // POST /api/auth/verify-otp { "phone": "123", "otp": "1234", "name": "Optional", "role": "Optional" }
    public function verifyOtp() {
        $data = json_decode(file_get_contents("php://input"));

        if(empty($data->phone) || empty($data->otp)) {
            http_response_code(400);
            echo json_encode(["message" => "Phone and OTP required"]);
            return;
        }

        // OTP verification — check otp_tokens table (set by send-otp)
        // Demo fallback: if no SMS key configured, also accept "1234"
        $demo = self::demoOtp();
        $valid = $this->verifyOtpFromDB($data->phone, $data->otp);
        if (!$valid && $demo && $data->otp === '1234') $valid = true;
        if (!$valid) {
            // A 4-digit code must not be guessable: each wrong try takes 3 minutes off its
            // 15-minute life, so a code dies after 5 wrong tries.
            // shortcut: no attempts column; add one if the window or the try count needs tuning.
            Database::getConnection()
                ->prepare("UPDATE otp_tokens SET expires_at = DATE_SUB(expires_at, INTERVAL 3 MINUTE) WHERE phone = ?")
                ->execute([(string)$data->phone]);
            http_response_code(401);
            echo json_encode(["message" => "Invalid or expired OTP"]);
            return;
        }

        $user = new User();
        $user->phone = $data->phone;

        if($user->phoneExists()) {
            try {
                $blocked = Database::getConnection()->prepare('SELECT suspended_at FROM users WHERE id = ?');
                $blocked->execute([(int)$user->id]);
                if ($blocked->fetchColumn()) {
                    $this->consumeOtp($data->phone);
                    http_response_code(403);
                    echo json_encode(["message" => "This account has been blocked by Reservd. Write to support if you think this is a mistake.", "blocked" => true]);
                    return;
                }
            } catch (PDOException $e) { /* before v58 */ }
            // Login existing user — consume the OTP token now
            $this->consumeOtp($data->phone);
            $this->sendTokenResponse($user);
        } else {
            // Register new user
            if(empty($data->name)) {
                // Don't consume the OTP yet — user still needs to submit their name (step 3)
                http_response_code(404);
                echo json_encode(["new_user" => true, "message" => "New user — name required."]);
                return;
            }

            $user->name = $data->name;
            $user->role = 'user'; // all new users default to 'user'

            try {
                if($user->create()) {
                    // Fetch the new user's ID and data, then consume the OTP
                    $user->phoneExists();
                    $this->consumeOtp($data->phone);
                    $this->sendTokenResponse($user);
                } else {
                    http_response_code(503);
                    echo json_encode(["message" => "Unable to create user."]);
                }
            } catch (Exception $e) {
                http_response_code(503);
                echo json_encode(["message" => "Unable to create user: " . $e->getMessage()]);
            }
        }
    }

    // PUT /api/auth/profile  { name?, avatar_url?, bio?, skill_level?, sport_preferences? }
    public function updateProfile() {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $data     = json_decode(file_get_contents("php://input"));
        $db     = Database::getConnection();
        $fields = []; $vals = [];
        if (!empty($data->name))       { $fields[] = "name=?";               $vals[] = trim($data->name); }
        if (!empty($data->avatar_url)) { $fields[] = "avatar_url=?";         $vals[] = trim($data->avatar_url); }
        if (isset($data->bio))         { $fields[] = "bio=?";                $vals[] = htmlspecialchars(strip_tags(trim($data->bio))); }
        if (isset($data->skill_level)) { $fields[] = "skill_level=?";        $vals[] = $data->skill_level; }
        if (isset($data->sport_preferences)) { $fields[] = "sport_preferences=?"; $vals[] = json_encode($data->sport_preferences); }
        if ($fields) {
            $vals[] = $user_id;
            $db->prepare("UPDATE users SET " . implode(', ', $fields) . " WHERE id=?")->execute($vals);
        }
        $uStmt = $db->prepare("SELECT id, name, phone, role, avatar_url, bio, skill_level, sport_preferences FROM users WHERE id=?");
        $uStmt->execute([$user_id]);
        $user = $uStmt->fetch(PDO::FETCH_ASSOC);
        if ($user && $user['sport_preferences']) $user['sport_preferences'] = json_decode($user['sport_preferences']);
        http_response_code(200);
        echo json_encode(['message' => 'Profile updated', 'user' => $user]);
    }

    // GET /api/auth/profile
    public function getProfile() {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $db    = Database::getConnection();
        $uStmt = $db->prepare("SELECT id, name, phone, role, avatar_url, bio, skill_level, sport_preferences FROM users WHERE id=?");
        $uStmt->execute([$user_id]);
        $user = $uStmt->fetch(PDO::FETCH_ASSOC);
        if (!$user) { http_response_code(404); echo json_encode(['message' => 'User not found']); return; }
        if ($user['sport_preferences']) $user['sport_preferences'] = json_decode($user['sport_preferences']);
        echo json_encode(['user' => $user]);
    }

    // POST /auth/fcm-token  { token, app: customer|business|web, platform: android|ios|web }
    // Each app on each phone keeps its own token, so a person gets pushes on all of them.
    public function saveFcmToken() {
        $authUser = Auth::require();
        $data     = json_decode(file_get_contents("php://input"));
        $token    = trim((string)($data->token ?? ''));
        if ($token === '' || strlen($token) > 255) { http_response_code(400); echo json_encode(['message' => 'token required']); return; }
        // Apps from before this change send no app name: they are the customer app.
        Push::remember(Database::getConnection(), (int)$authUser['id'], $token, (string)($data->app ?? 'customer'), (string)($data->platform ?? 'android'));
        echo json_encode(['success' => true]);
    }

    private function sendTokenResponse($user) {
        $db    = Database::getConnection();
        $idRow = $db->prepare("SELECT id FROM users WHERE phone = ? LIMIT 1");
        $idRow->execute([$user->phone]);
        // One token per device: a sign-in here leaves other devices signed in.
        $token = \Auth::issue($db, (int)$idRow->fetchColumn());
        $stmt  = $db->prepare("SELECT id, name, phone, role, avatar_url, bio, skill_level, sport_preferences FROM users WHERE phone = ?");
        $stmt->execute([$user->phone]);
        $row = $stmt->fetch(\PDO::FETCH_ASSOC) ?: [];
        if ($row && $row['sport_preferences']) $row['sport_preferences'] = json_decode($row['sport_preferences']);
        http_response_code(200);
        echo json_encode([
            "message" => "Success",
            "token"   => $token,
            "user"    => $row,
        ]);
    }
}
