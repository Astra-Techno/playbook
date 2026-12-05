<?php
require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../PostBody.php';
require_once __DIR__ . '/../PostVisibility.php';

class PostController {
    private $db;
    public function __construct() {
        $this->db = Database::getConnection();
        // Auto-create tables if missing
        $this->db->exec("CREATE TABLE IF NOT EXISTS posts (
            id INT AUTO_INCREMENT PRIMARY KEY,
            user_id INT NOT NULL,
            content TEXT NOT NULL,
            image_url VARCHAR(255),
            images TEXT,
            court_id INT,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        )");
        // Migrate: add images + tags columns to existing installs
        try { $this->db->exec("ALTER TABLE posts ADD COLUMN images TEXT"); } catch (\PDOException $e) {}
        try { $this->db->exec("ALTER TABLE posts ADD COLUMN tags TEXT"); } catch (\PDOException $e) {}
        try { $this->db->exec("ALTER TABLE posts ADD COLUMN visibility VARCHAR(20) NOT NULL DEFAULT 'public'"); } catch (\PDOException $e) {}
        try { $this->db->exec("ALTER TABLE posts ADD COLUMN booking_id INT DEFAULT NULL"); } catch (\PDOException $e) {}
        $this->db->exec("CREATE TABLE IF NOT EXISTS post_likes (
            id INT AUTO_INCREMENT PRIMARY KEY,
            post_id INT NOT NULL,
            user_id INT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY unique_like (post_id, user_id),
            FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        )");
        $this->db->exec("CREATE TABLE IF NOT EXISTS post_comments (
            id INT AUTO_INCREMENT PRIMARY KEY,
            post_id INT NOT NULL,
            user_id INT NOT NULL,
            content TEXT NOT NULL,
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        )");
        // Players report posts; a reported post leaves the reporter's feed, and everyone's at HIDE_AFTER reports.
        $this->db->exec("CREATE TABLE IF NOT EXISTS post_reports (
            id INT AUTO_INCREMENT PRIMARY KEY,
            post_id INT NOT NULL,
            user_id INT NOT NULL,
            reason VARCHAR(40) NOT NULL DEFAULT 'other',
            created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
            UNIQUE KEY unique_report (post_id, user_id),
            FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE,
            FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
        )");
    }

    const HIDE_AFTER = PostVisibility::HIDE_AFTER;
    const REPORT_REASONS = ['spam', 'abuse', 'inappropriate', 'other'];

    /** True when the viewer may see (and so like or comment on) the post; else answers 404. */
    private function visibleOr404(int $id, int $viewerId): bool {
        $stmt = $this->db->prepare("SELECT user_id, visibility, tags FROM posts WHERE id = ?");
        $stmt->execute([$id]);
        $post = $stmt->fetch(PDO::FETCH_ASSOC);
        if ($post) {
            $r = $this->db->prepare('SELECT COUNT(*) AS total, COALESCE(SUM(user_id = ?), 0) AS mine FROM post_reports WHERE post_id = ?');
            $r->execute([$viewerId, $id]);
            $reports = $r->fetch(PDO::FETCH_ASSOC);
            if (PostVisibility::canSee($post, $viewerId, (int)$reports['total'], (int)$reports['mine'] > 0)) return true;
        }
        http_response_code(404);
        echo json_encode(['message' => 'Post not found']);
        return false;
    }

    // POST /posts/:id/report  { reason }
    public function report($id) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $data     = json_decode(file_get_contents('php://input'), true) ?: [];
        $reason   = in_array($data['reason'] ?? '', self::REPORT_REASONS, true) ? $data['reason'] : 'other';
        $owner = $this->db->prepare('SELECT user_id FROM posts WHERE id = ?');
        $owner->execute([(int)$id]);
        $author = $owner->fetchColumn();
        if ($author === false) { http_response_code(404); echo json_encode(['message' => 'Post not found']); return; }
        if ((int)$author === $userId) { http_response_code(422); echo json_encode(['message' => 'You can delete your own post instead.']); return; }
        $this->db->prepare('INSERT IGNORE INTO post_reports (post_id, user_id, reason) VALUES (?, ?, ?)')->execute([(int)$id, $userId, $reason]);
        echo json_encode(['message' => "Thanks for reporting. You won't see this post again."]);
    }

    // GET /posts  (viewer_id for is_liked check, from token if logged in)
    public function index() {
        $authUser  = Auth::user();
        $viewer_id = $authUser ? (int)$authUser['id'] : 0;
        // Visibility filter:
        //   public   → all viewers
        //   only_me  → author only
        //   tagged   → author + users whose id appears in the tags JSON
        $stmt = $this->db->prepare("
            SELECT p.id, p.content, p.image_url, p.images, p.court_id, p.created_at,
                   p.visibility, p.booking_id, p.tags,
                   u.id AS user_id, u.name AS user_name, u.avatar_url, c.name AS court_name,
                   (SELECT COUNT(*) FROM post_likes WHERE post_id = p.id) AS likes_count,
                   (SELECT COUNT(*) FROM post_comments WHERE post_id = p.id) AS comment_count,
                   (SELECT COUNT(*) > 0 FROM post_likes WHERE post_id = p.id AND user_id = :viewer_liked) AS is_liked
            FROM posts p
            JOIN users u ON u.id = p.user_id
            LEFT JOIN courts c ON c.id = p.court_id
            WHERE (
                COALESCE(p.visibility,'public') = 'public'
                OR p.user_id = :viewer_author
                OR (COALESCE(p.visibility,'public') = 'tagged'
                    AND p.tags IS NOT NULL
                    AND p.tags LIKE :tag_pattern)
            )
            AND (p.user_id = :viewer_self OR (
                NOT EXISTS (SELECT 1 FROM post_reports r WHERE r.post_id = p.id AND r.user_id = :viewer_report)
                AND (SELECT COUNT(*) FROM post_reports r2 WHERE r2.post_id = p.id) < " . self::HIDE_AFTER . "
            ))
            ORDER BY p.created_at DESC
            LIMIT 50
        ");
        $tagPattern = '%\"id\":' . $viewer_id . '%';
        $stmt->execute([
            ':viewer_liked' => $viewer_id,
            ':viewer_author' => $viewer_id,
            ':tag_pattern' => $tagPattern,
            ':viewer_self' => $viewer_id,
            ':viewer_report' => $viewer_id,
        ]);
        // The LIKE above is a loose prefilter (user 5 also matches user 50 or a court tag 5).
        $posts = array_values(array_filter($stmt->fetchAll(PDO::FETCH_ASSOC), function ($p) use ($viewer_id) {
            return ($p['visibility'] ?? 'public') !== 'tagged' || PostVisibility::canSee($p, $viewer_id, 0, false);
        }));
        foreach ($posts as &$p) {
            unset($p['tags']);
            $p['likes_count'] = (int)$p['likes_count'];
            $p['is_liked']    = (bool)$p['is_liked'];
            // Normalise images: prefer `images` JSON array, fall back to legacy image_url
            if (!empty($p['images'])) {
                $p['images'] = json_decode($p['images'], true) ?: [];
            } elseif (!empty($p['image_url'])) {
                $p['images'] = [$p['image_url']];
            } else {
                $p['images'] = [];
            }
            $p['image_url'] = $p['images'][0] ?? null;
        }
        echo json_encode(['records' => $posts]);
    }

    // GET /posts/:id
    public function show($id) {
        $authUser  = Auth::user();
        $viewer_id = $authUser ? (int)$authUser['id'] : 0;
        $stmt = $this->db->prepare("
            SELECT p.id, p.content, p.image_url, p.images, p.court_id, p.created_at,
                   u.id AS user_id, u.name AS user_name, u.avatar_url,
                   (SELECT COUNT(*) FROM post_likes WHERE post_id = p.id) AS likes_count,
                   (SELECT COUNT(*) > 0 FROM post_likes WHERE post_id = p.id AND user_id = :viewer) AS is_liked
            FROM posts p JOIN users u ON u.id = p.user_id
            WHERE p.id = :id
        ");
        if (!$this->visibleOr404((int)$id, $viewer_id)) return;
        $stmt->execute([':id' => $id, ':viewer' => $viewer_id]);
        $p = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$p) { http_response_code(404); echo json_encode(['message' => 'Post not found']); return; }
        $p['likes_count'] = (int)$p['likes_count'];
        $p['is_liked']    = (bool)$p['is_liked'];
        if (!empty($p['images']))    $p['images'] = json_decode($p['images'], true) ?: [];
        elseif (!empty($p['image_url'])) $p['images'] = [$p['image_url']];
        else $p['images'] = [];
        $p['image_url'] = $p['images'][0] ?? null;

        // Fetch comments
        $cStmt = $this->db->prepare("
            SELECT c.id, c.content, c.created_at, u.id AS user_id, u.name AS user_name, u.avatar_url
            FROM post_comments c
            JOIN users u ON u.id = c.user_id
            WHERE c.post_id = ?
            ORDER BY c.created_at ASC
        ");
        $cStmt->execute([$id]);
        $p['comments'] = $cStmt->fetchAll(PDO::FETCH_ASSOC);

        echo json_encode($p);
    }

    // POST /posts  { content, images?, court_id?, booking_id?, visibility?, tags? }
    public function create() {
        $authUser   = Auth::require();
        $data       = json_decode(file_get_contents('php://input'), true);
        if (!is_array($data)) $data = [];
        $user_id    = (int)$authUser['id'];
        $court_id   = !empty($data['court_id'])   ? (int)$data['court_id']   : null;
        $booking_id = !empty($data['booking_id']) ? (int)$data['booking_id'] : null;
        $visibility = in_array($data['visibility'] ?? '', ['public','only_me','tagged'])
                      ? $data['visibility'] : 'public';
        $tagsJson   = !empty($data['tags']) ? json_encode($data['tags']) : null;

        $imgs = PostBody::images($data);
        $content = PostBody::content($data, $imgs);
        $imagesJson = !empty($imgs) ? json_encode($imgs) : null;
        $legacyUrl = PostBody::legacyImageUrl($imgs);

        if (!$content) {
            http_response_code(400);
            echo json_encode(['message' => 'content is required']);
            return;
        }
        $stmt = $this->db->prepare(
            "INSERT INTO posts (user_id, content, images, image_url, court_id, booking_id, visibility, tags)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
        );
        $stmt->bindValue(1, $user_id, PDO::PARAM_INT);
        $stmt->bindValue(2, $content, PDO::PARAM_STR);
        $stmt->bindValue(3, $imagesJson, $imagesJson === null ? PDO::PARAM_NULL : PDO::PARAM_STR);
        $stmt->bindValue(4, $legacyUrl, $legacyUrl === null ? PDO::PARAM_NULL : PDO::PARAM_STR);
        $stmt->bindValue(5, $court_id, $court_id ? PDO::PARAM_INT : PDO::PARAM_NULL);
        $stmt->bindValue(6, $booking_id, $booking_id ? PDO::PARAM_INT : PDO::PARAM_NULL);
        $stmt->bindValue(7, $visibility, PDO::PARAM_STR);
        $stmt->bindValue(8, $tagsJson, $tagsJson === null ? PDO::PARAM_NULL : PDO::PARAM_STR);
        $stmt->execute();
        $id = $this->db->lastInsertId();

        $stmt2 = $this->db->prepare(
            "SELECT p.*, u.name AS user_name, u.avatar_url FROM posts p JOIN users u ON u.id = p.user_id WHERE p.id = ?"
        );
        $stmt2->execute([$id]);
        $post = $stmt2->fetch(PDO::FETCH_ASSOC);
        $post['likes_count'] = 0;
        $post['comment_count'] = 0;
        $post['is_liked']    = false;
        $post['images']      = $imgs;
        $post['image_url']   = $imgs[0] ?? null;
        http_response_code(201);
        echo json_encode($post);
    }

    // DELETE /posts/:id
    public function delete($id) {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        $stmt = $this->db->prepare("DELETE FROM posts WHERE id = ? AND user_id = ?");
        $stmt->execute([$id, $user_id]);
        if ($stmt->rowCount() === 0) {
            http_response_code(403); echo json_encode(['message' => 'Not found or not yours']); return;
        }
        echo json_encode(['message' => 'Deleted']);
    }

    // POST /posts/:id/like
    public function like($id) {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        if (!$this->visibleOr404((int)$id, $user_id)) return;

        // Toggle: try insert, if duplicate — delete
        try {
            $ins = $this->db->prepare("INSERT INTO post_likes (post_id, user_id) VALUES (?, ?)");
            $ins->execute([$id, $user_id]);
            $liked = true;
        } catch (PDOException $e) {
            $del = $this->db->prepare("DELETE FROM post_likes WHERE post_id = ? AND user_id = ?");
            $del->execute([$id, $user_id]);
            $liked = false;
        }
        $cnt = $this->db->prepare("SELECT COUNT(*) FROM post_likes WHERE post_id = ?");
        $cnt->execute([$id]);
        echo json_encode(['liked' => $liked, 'likes_count' => (int)$cnt->fetchColumn()]);
    }

    // POST /posts/:id/comment  { content }
    public function addComment($id) {
        $authUser = Auth::require();
        $user_id  = (int)$authUser['id'];
        if (!$this->visibleOr404((int)$id, $user_id)) return;
        $data     = json_decode(file_get_contents('php://input'), true);
        $content  = trim($data['content'] ?? '');

        if (!$content) {
            http_response_code(400); echo json_encode(['message' => 'content required']); return;
        }

        $stmt = $this->db->prepare("INSERT INTO post_comments (post_id, user_id, content) VALUES (?, ?, ?)");
        $stmt->execute([$id, $user_id, $content]);
        $cid = $this->db->lastInsertId();

        $fetch = $this->db->prepare("
            SELECT c.id, c.content, c.created_at, u.id AS user_id, u.name AS user_name, u.avatar_url
            FROM post_comments c
            JOIN users u ON u.id = c.user_id
            WHERE c.id = ?
        ");
        $fetch->execute([$cid]);
        echo json_encode($fetch->fetch(PDO::FETCH_ASSOC));
    }
}
