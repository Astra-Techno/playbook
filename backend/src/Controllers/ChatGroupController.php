<?php

require_once __DIR__ . '/../../config/database.php';
require_once __DIR__ . '/../Push.php';
require_once __DIR__ . '/../UserBlocks.php';

class ChatGroupController {

    /**
     * GET /api/chat/groups
     * Returns all chat groups the user is a member of, with last message + unread count.
     */
    public function index() {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        $stmt = $db->prepare("
            SELECT g.id, g.name, g.icon_url, g.description, g.type, g.created_by, g.created_at,
                   cm.role AS my_role, cm.muted,
                   lm.content AS last_message, lm.created_at AS last_message_at,
                   lm_user.name AS last_message_sender,
                   lm.image_url AS last_message_image,
                   COALESCE(unread.cnt, 0) AS unread_count,
                   member_info.member_count
            FROM chat_members cm
            JOIN chat_groups g ON g.id = cm.group_id
            -- Last message
            LEFT JOIN (
                SELECT m1.group_id, m1.content, m1.created_at, m1.sender_id, m1.image_url
                FROM chat_messages m1
                INNER JOIN (
                    SELECT group_id, MAX(id) AS max_id
                    FROM chat_messages
                    GROUP BY group_id
                ) m2 ON m1.id = m2.max_id
            ) lm ON lm.group_id = g.id
            LEFT JOIN users lm_user ON lm_user.id = lm.sender_id
            -- Unread count
            LEFT JOIN (
                SELECT cm2.group_id,
                       COUNT(msg.id) AS cnt
                FROM chat_members cm2
                LEFT JOIN chat_read_status rs ON rs.group_id = cm2.group_id AND rs.user_id = cm2.user_id
                INNER JOIN chat_messages msg ON msg.group_id = cm2.group_id AND msg.id > COALESCE(rs.last_read_msg_id, 0)
                WHERE cm2.user_id = ?
                GROUP BY cm2.group_id
            ) unread ON unread.group_id = g.id
            -- Member count
            LEFT JOIN (
                SELECT group_id, COUNT(*) AS member_count
                FROM chat_members
                GROUP BY group_id
            ) member_info ON member_info.group_id = g.id
            WHERE cm.user_id = ?
            ORDER BY COALESCE(lm.created_at, g.created_at) DESC
            LIMIT 100
        ");
        $stmt->execute([$userId, $userId]);
        $groups = $stmt->fetchAll(PDO::FETCH_ASSOC);

        // For DMs, attach the other user's info
        foreach ($groups as &$group) {
            $group['unread_count'] = (int)$group['unread_count'];
            $group['member_count'] = (int)$group['member_count'];
            if ($group['type'] === 'dm') {
                $other = $db->prepare("
                    SELECT u.id, u.name, u.avatar_url
                    FROM chat_members cm
                    JOIN users u ON u.id = cm.user_id
                    WHERE cm.group_id = ? AND cm.user_id != ?
                    LIMIT 1
                ");
                $other->execute([$group['id'], $userId]);
                $group['dm_user'] = $other->fetch(PDO::FETCH_ASSOC) ?: null;
            }
        }

        echo json_encode(['groups' => $groups]);
    }

    /**
     * POST /api/chat/groups  { name, description?, member_ids: [int,...], type?: 'group'|'dm' }
     * Creates a new group or DM conversation.
     */
    public function create() {
        $authUser  = Auth::require();
        $userId    = (int)$authUser['id'];
        $data      = json_decode(file_get_contents('php://input'), true) ?: [];
        $name      = trim($data['name'] ?? '');
        $desc      = trim($data['description'] ?? '');
        $memberIds = array_map('intval', $data['member_ids'] ?? []);
        $type      = ($data['type'] ?? 'group') === 'dm' ? 'dm' : 'group';

        $db = Database::getConnection();

        if ($type === 'dm') {
            if (count($memberIds) !== 1) {
                http_response_code(400);
                echo json_encode(['message' => 'DM requires exactly one other member_id']);
                return;
            }
            $otherId = $memberIds[0];
            if (UserBlocks::between($db, $userId, $otherId)) {
                http_response_code(403);
                echo json_encode(['message' => UserBlocks::blockedByMe($db, $userId, $otherId)
                    ? 'You blocked this player. Unblock them to send a message.'
                    : 'You cannot message this player.']);
                return;
            }
            // Enforce connection rule
            if (!$this->areConnected($db, $userId, $otherId)) {
                http_response_code(403);
                echo json_encode(['message' => 'You can only message people you are connected with (co-players, venue mates, or post interactions)']);
                return;
            }
            // Check if DM already exists between these two users
            $existing = $db->prepare("
                SELECT g.id FROM chat_groups g
                JOIN chat_members cm1 ON cm1.group_id = g.id AND cm1.user_id = ?
                JOIN chat_members cm2 ON cm2.group_id = g.id AND cm2.user_id = ?
                WHERE g.type = 'dm'
                LIMIT 1
            ");
            $existing->execute([$userId, $otherId]);
            $row = $existing->fetch(PDO::FETCH_ASSOC);
            if ($row) {
                echo json_encode(['group_id' => (int)$row['id'], 'existing' => true]);
                return;
            }
        } else {
            if (!$name) {
                http_response_code(400);
                echo json_encode(['message' => 'Group name is required']);
                return;
            }
            if (count($memberIds) < 1) {
                http_response_code(400);
                echo json_encode(['message' => 'At least one member required']);
                return;
            }
            // Enforce connection rule for all group members
            $connected = $this->getConnectedUserIds($db, $userId);
            $notConnected = array_diff($memberIds, $connected);
            if (!empty($notConnected)) {
                http_response_code(403);
                echo json_encode(['message' => 'You can only add people you are connected with']);
                return;
            }
        }

        $db->beginTransaction();
        try {
            $stmt = $db->prepare("INSERT INTO chat_groups (name, description, type, created_by) VALUES (?,?,?,?)");
            $stmt->execute([$name ?: null, $desc ?: null, $type, $userId]);
            $groupId = (int)$db->lastInsertId();

            // Add creator as admin
            $db->prepare("INSERT INTO chat_members (group_id, user_id, role) VALUES (?,?,'admin')")
               ->execute([$groupId, $userId]);

            // Add other members
            $ins = $db->prepare("INSERT IGNORE INTO chat_members (group_id, user_id, role) VALUES (?,?,'member')");
            foreach ($memberIds as $mid) {
                if ($mid !== $userId) $ins->execute([$groupId, $mid]);
            }

            $db->commit();

            // Notify members
            $senderName = $authUser['name'] ?? 'Someone';
            foreach ($memberIds as $mid) {
                if ($mid === $userId) continue;
                Push::sendToUser($mid, $senderName, $type === 'dm' ? 'Started a conversation with you' : "Added you to $name", ['type' => 'chat_group', 'group_id' => (string)$groupId]);
            }

            http_response_code(201);
            echo json_encode(['group_id' => $groupId]);
        } catch (Exception $e) {
            $db->rollBack();
            http_response_code(500);
            echo json_encode(['message' => 'Failed to create group']);
        }
    }

    /**
     * GET /api/chat/groups/:id
     * Returns group details + members.
     */
    public function show(int $groupId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        // Verify membership
        if (!$this->isMember($db, $groupId, $userId)) {
            http_response_code(403);
            echo json_encode(['message' => 'Not a member']);
            return;
        }

        $stmt = $db->prepare("SELECT * FROM chat_groups WHERE id = ?");
        $stmt->execute([$groupId]);
        $group = $stmt->fetch(PDO::FETCH_ASSOC);
        if (!$group) {
            http_response_code(404);
            echo json_encode(['message' => 'Group not found']);
            return;
        }

        // Members
        $members = $db->prepare("
            SELECT u.id, u.name, u.avatar_url, cm.role, cm.muted, cm.joined_at
            FROM chat_members cm
            JOIN users u ON u.id = cm.user_id
            WHERE cm.group_id = ?
            ORDER BY cm.role DESC, cm.joined_at ASC
        ");
        $members->execute([$groupId]);

        $group['members'] = $members->fetchAll(PDO::FETCH_ASSOC);
        // In a DM, say whether a block stands between the two players.
        $partner = UserBlocks::dmPartner($db, $groupId, $userId);
        if ($partner !== null) {
            $group['blocked_by_me'] = UserBlocks::blockedByMe($db, $userId, $partner);
            $group['blocked'] = UserBlocks::between($db, $userId, $partner);
        }
        echo json_encode(['group' => $group]);
    }

    /**
     * PUT /api/chat/groups/:id  { name?, description?, icon_url? }
     * Update group info (admin only).
     */
    public function update(int $groupId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        if (!$this->isAdmin($db, $groupId, $userId)) {
            http_response_code(403);
            echo json_encode(['message' => 'Only group admins can edit']);
            return;
        }

        $data = json_decode(file_get_contents('php://input'), true) ?: [];
        $sets = [];
        $vals = [];
        foreach (['name', 'description', 'icon_url'] as $field) {
            if (array_key_exists($field, $data)) {
                $sets[] = "$field = ?";
                $vals[] = $data[$field];
            }
        }
        if (empty($sets)) {
            http_response_code(400);
            echo json_encode(['message' => 'Nothing to update']);
            return;
        }
        $vals[] = $groupId;
        $db->prepare("UPDATE chat_groups SET " . implode(', ', $sets) . " WHERE id = ?")->execute($vals);
        echo json_encode(['message' => 'Updated']);
    }

    /**
     * DELETE /api/chat/groups/:id
     * Delete group (admin only).
     */
    public function delete(int $groupId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        if (!$this->isAdmin($db, $groupId, $userId)) {
            http_response_code(403);
            echo json_encode(['message' => 'Only group admins can delete']);
            return;
        }

        $db->prepare("DELETE FROM chat_groups WHERE id = ?")->execute([$groupId]);
        echo json_encode(['message' => 'Group deleted']);
    }

    /**
     * POST /api/chat/groups/:id/members  { user_ids: [int,...] }
     * Add members (admin only).
     */
    public function addMembers(int $groupId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        if (!$this->isAdmin($db, $groupId, $userId)) {
            http_response_code(403);
            echo json_encode(['message' => 'Only admins can add members']);
            return;
        }

        $data    = json_decode(file_get_contents('php://input'), true) ?: [];
        $userIds = array_map('intval', $data['user_ids'] ?? []);
        if (empty($userIds)) {
            http_response_code(400);
            echo json_encode(['message' => 'user_ids required']);
            return;
        }

        // Enforce connection rule
        $connected = $this->getConnectedUserIds($db, $userId);
        $notConnected = array_diff($userIds, $connected);
        if (!empty($notConnected)) {
            http_response_code(403);
            echo json_encode(['message' => 'You can only add people you are connected with']);
            return;
        }

        $group = $db->prepare("SELECT name FROM chat_groups WHERE id = ?");
        $group->execute([$groupId]);
        $groupName = $group->fetchColumn() ?: 'a group';

        $ins  = $db->prepare("INSERT IGNORE INTO chat_members (group_id, user_id, role) VALUES (?,?,'member')");
        $added = 0;
        foreach ($userIds as $uid) {
            $ins->execute([$groupId, $uid]);
            if (!$ins->rowCount()) continue; // already in the group: no second "added you" push
            $added++;
            Push::sendToUser($uid, $authUser['name'] ?? 'Someone', "Added you to $groupName", ['type' => 'chat_group', 'group_id' => (string)$groupId]);
        }
        echo json_encode(['message' => "Added $added member(s)"]);
    }

    /**
     * DELETE /api/chat/groups/:id/members/:userId
     * Remove a member (admin only, or self-leave).
     */
    public function removeMember(int $groupId, int $targetUserId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        $isSelf = ($userId === $targetUserId);
        if (!$isSelf && !$this->isAdmin($db, $groupId, $userId)) {
            http_response_code(403);
            echo json_encode(['message' => 'Only admins can remove members']);
            return;
        }

        $db->prepare("DELETE FROM chat_members WHERE group_id = ? AND user_id = ?")->execute([$groupId, $targetUserId]);
        $db->prepare("DELETE FROM chat_read_status WHERE group_id = ? AND user_id = ?")->execute([$groupId, $targetUserId]);

        // If last admin leaves, promote oldest member to admin
        if ($isSelf) {
            $adminCount = $db->prepare("SELECT COUNT(*) FROM chat_members WHERE group_id = ? AND role = 'admin'");
            $adminCount->execute([$groupId]);
            if ((int)$adminCount->fetchColumn() === 0) {
                $oldest = $db->prepare("SELECT user_id FROM chat_members WHERE group_id = ? ORDER BY joined_at ASC LIMIT 1");
                $oldest->execute([$groupId]);
                $newAdmin = $oldest->fetchColumn();
                if ($newAdmin) {
                    $db->prepare("UPDATE chat_members SET role = 'admin' WHERE group_id = ? AND user_id = ?")
                       ->execute([$groupId, $newAdmin]);
                } else {
                    // No members left — delete group
                    $db->prepare("DELETE FROM chat_groups WHERE id = ?")->execute([$groupId]);
                }
            }
        }

        echo json_encode(['message' => $isSelf ? 'Left group' : 'Member removed']);
    }

    /**
     * PUT /api/chat/groups/:id/mute  { muted: bool }
     * Toggle mute for current user in this group.
     */
    public function toggleMute(int $groupId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        $data  = json_decode(file_get_contents('php://input'), true) ?: [];
        $muted = !empty($data['muted']) ? 1 : 0;

        $db->prepare("UPDATE chat_members SET muted = ? WHERE group_id = ? AND user_id = ?")
           ->execute([$muted, $groupId, $userId]);
        echo json_encode(['muted' => (bool)$muted]);
    }

    /**
     * GET /api/chat/users/search?q=name_or_phone
     * Search users the caller is connected to (co-players, venue mates, post interactions, match partners).
     * Never returns phone numbers: connections include strangers. A known number still finds the person.
     */
    public function searchUsers() {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $q        = trim($_GET['q'] ?? '');
        $db       = Database::getConnection();

        // Build the set of connected user IDs
        $connectedIds = $this->getConnectedUserIds($db, $userId);

        if (empty($connectedIds)) {
            echo json_encode(['users' => []]);
            return;
        }

        $placeholders = implode(',', array_fill(0, count($connectedIds), '?'));
        $params = $connectedIds;

        $where = "u.id IN ($placeholders) AND u.id != ?";
        $params[] = $userId;

        // Optional text filter
        if (strlen($q) >= 2) {
            $where .= " AND (u.name LIKE ? OR u.phone LIKE ?)";
            $like = "%$q%";
            $params[] = $like;
            $params[] = $like;
        }

        $stmt = $db->prepare("
            SELECT u.id, u.name, u.avatar_url
            FROM users u
            WHERE $where
            ORDER BY u.name ASC
            LIMIT 30
        ");
        $stmt->execute($params);
        echo json_encode(['users' => $stmt->fetchAll(PDO::FETCH_ASSOC)]);
    }

    /**
     * Returns an array of user IDs that the given user is connected to.
     * Connections: co-players (shared booking), venue mates (same court subscription),
     * post interactions (liked/commented each other), match partners.
     */
    private function getConnectedUserIds(PDO $db, int $userId): array {
        $ids = [];

        // 1. Co-players: users who booked the same court + overlapping time slot
        $stmt = $db->prepare("
            SELECT DISTINCT b2.user_id
            FROM bookings b1
            JOIN bookings b2 ON b2.court_id = b1.court_id
                AND b2.start_time = b1.start_time
                AND b2.user_id != b1.user_id
            WHERE b1.user_id = ? AND b1.status = 'confirmed' AND b2.status = 'confirmed'
        ");
        $stmt->execute([$userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        // 2. Venue mates: users with active subscriptions at the same court
        $stmt = $db->prepare("
            SELECT DISTINCT us2.user_id
            FROM user_subscriptions us1
            JOIN user_subscriptions us2 ON us2.court_id = us1.court_id
                AND us2.user_id != us1.user_id
                AND us2.end_date >= CURDATE()
            JOIN users mate ON mate.id = us2.user_id AND mate.placeholder_court_id IS NULL
            WHERE us1.user_id = ? AND us1.end_date >= CURDATE()
        ");
        $stmt->execute([$userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        // 3. Court owners of venues I've booked at (and vice versa)
        $stmt = $db->prepare("
            SELECT DISTINCT c.owner_id
            FROM bookings b
            JOIN courts c ON c.id = b.court_id
            WHERE b.user_id = ? AND c.owner_id != ? AND c.owner_id IS NOT NULL
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        // Players who booked at my courts
        $stmt = $db->prepare("
            SELECT DISTINCT b.user_id
            FROM bookings b
            JOIN courts c ON c.id = b.court_id
            WHERE c.owner_id = ? AND b.user_id != ?
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        // Enquiries: a customer and the owner of the place they asked (either way)
        try {
            $stmt = $db->prepare("
                SELECT c.owner_id FROM hall_enquiries e JOIN courts c ON c.id = e.court_id WHERE e.user_id = ? AND c.owner_id <> ?
                UNION SELECT e.user_id FROM hall_enquiries e JOIN courts c ON c.id = e.court_id WHERE c.owner_id = ? AND e.user_id <> ?
            ");
            $stmt->execute([$userId, $userId, $userId, $userId]);
            foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;
        } catch (PDOException $e) { /* before schema v47 */ }

        // 4. Post interactions: people who liked/commented on my posts, or whose posts I liked/commented on
        $stmt = $db->prepare("
            SELECT DISTINCT pl.user_id
            FROM post_likes pl
            JOIN posts p ON p.id = pl.post_id
            WHERE p.user_id = ? AND pl.user_id != ?
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        $stmt = $db->prepare("
            SELECT DISTINCT p.user_id
            FROM post_likes pl
            JOIN posts p ON p.id = pl.post_id
            WHERE pl.user_id = ? AND p.user_id != ?
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        $stmt = $db->prepare("
            SELECT DISTINCT pc.user_id
            FROM post_comments pc
            JOIN posts p ON p.id = pc.post_id
            WHERE p.user_id = ? AND pc.user_id != ?
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        $stmt = $db->prepare("
            SELECT DISTINCT p.user_id
            FROM post_comments pc
            JOIN posts p ON p.id = pc.post_id
            WHERE pc.user_id = ? AND p.user_id != ?
        ");
        $stmt->execute([$userId, $userId]);
        foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;

        // 5. Match partners: anyone who shared a match with me (host included in participants)
        try {
            $stmt = $db->prepare("
                SELECT DISTINCT mp2.user_id
                FROM match_participants mp1
                JOIN match_participants mp2 ON mp2.match_id = mp1.match_id AND mp2.user_id != mp1.user_id
                WHERE mp1.user_id = ?
            ");
            $stmt->execute([$userId]);
            foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;
        } catch (PDOException $e) { /* matches tables not created yet */ }

        // 6. Squad mates: the booker and players of any booking squad I was in
        try {
            $stmt = $db->prepare("
                SELECT DISTINCT u FROM (
                    SELECT bp2.user_id AS u FROM booking_players bp1 JOIN booking_players bp2 ON bp2.booking_id = bp1.booking_id WHERE bp1.user_id = ?
                    UNION SELECT b.user_id FROM booking_players bp JOIN bookings b ON b.id = bp.booking_id WHERE bp.user_id = ?
                    UNION SELECT bp.user_id FROM booking_players bp JOIN bookings b ON b.id = bp.booking_id WHERE b.user_id = ?
                ) squad WHERE u != ?
            ");
            $stmt->execute([$userId, $userId, $userId, $userId]);
            foreach ($stmt->fetchAll(PDO::FETCH_COLUMN) as $id) $ids[(int)$id] = true;
        } catch (PDOException $e) { /* booking_players created on first squad add */ }

        // Blocked players, either way, drop out of search and group invites.
        $hidden = array_flip(UserBlocks::hiddenFrom($db, $userId));
        return array_values(array_filter(array_keys($ids), fn($id) => !isset($hidden[(int)$id])));
    }

    /**
     * GET /api/chat/can-message/:userId
     * Returns whether the current user can message the target user, and which connection types exist.
     * Response: { can_message: bool, connections: ['co-player'|'venue-member'|'match-partner'|'post-interaction'] }
     */
    public function canMessage(int $targetUserId) {
        $authUser = Auth::require();
        $userId   = (int)$authUser['id'];
        $db       = Database::getConnection();

        if ($userId === $targetUserId) {
            echo json_encode(['can_message' => false, 'connections' => [], 'message' => 'Cannot message yourself']);
            return;
        }

        $connections = $this->getConnectionTypes($db, $userId, $targetUserId);
        if (UserBlocks::between($db, $userId, $targetUserId)) {
            echo json_encode(['can_message' => false, 'connections' => $connections, 'blocked' => true]);
            return;
        }
        echo json_encode([
            'can_message' => !empty($connections),
            'connections' => $connections,
        ]);
    }

    /**
     * Returns labeled connection types between two users.
     * @return string[]  subset of ['co-player', 'venue-member', 'match-partner', 'post-interaction']
     */
    private function getConnectionTypes(PDO $db, int $userId, int $otherId): array {
        $types = [];

        // 1. Co-players: both have confirmed bookings at the same court + same slot
        $stmt = $db->prepare("
            SELECT 1
            FROM bookings b1
            JOIN bookings b2 ON b2.court_id = b1.court_id
                AND b2.start_time = b1.start_time
                AND b2.user_id = ?
            WHERE b1.user_id = ? AND b1.status = 'confirmed' AND b2.status = 'confirmed'
            LIMIT 1
        ");
        $stmt->execute([$otherId, $userId]);
        if ($stmt->fetch()) $types[] = 'co-player';

        // 2. Venue members: both have active subscriptions at the same court
        $stmt = $db->prepare("
            SELECT 1
            FROM user_subscriptions us1
            JOIN user_subscriptions us2 ON us2.court_id = us1.court_id
                AND us2.user_id = ?
                AND us2.status = 'active'
            WHERE us1.user_id = ? AND us1.status = 'active'
            LIMIT 1
        ");
        $stmt->execute([$otherId, $userId]);
        if ($stmt->fetch()) $types[] = 'venue-member';

        // 3. Match partners: both participated in the same match_request
        $stmt = $db->prepare("
            SELECT 1
            FROM match_participants mp1
            JOIN match_participants mp2 ON mp2.match_id = mp1.match_id
                AND mp2.user_id = ?
            WHERE mp1.user_id = ?
            LIMIT 1
        ");
        $stmt->execute([$otherId, $userId]);
        if ($stmt->fetch()) $types[] = 'match-partner';

        // 4. Post interaction: one liked/commented on the other's post
        $stmt = $db->prepare("
            SELECT 1 FROM (
                -- I liked their post
                SELECT pl.post_id FROM post_likes pl JOIN posts p ON p.id = pl.post_id WHERE pl.user_id = ? AND p.user_id = ?
                UNION ALL
                -- They liked my post
                SELECT pl.post_id FROM post_likes pl JOIN posts p ON p.id = pl.post_id WHERE pl.user_id = ? AND p.user_id = ?
                UNION ALL
                -- I commented on their post
                SELECT pc.post_id FROM post_comments pc JOIN posts p ON p.id = pc.post_id WHERE pc.user_id = ? AND p.user_id = ?
                UNION ALL
                -- They commented on my post
                SELECT pc.post_id FROM post_comments pc JOIN posts p ON p.id = pc.post_id WHERE pc.user_id = ? AND p.user_id = ?
            ) AS interactions
            LIMIT 1
        ");
        $stmt->execute([$userId, $otherId, $otherId, $userId, $userId, $otherId, $otherId, $userId]);
        if ($stmt->fetch()) $types[] = 'post-interaction';

        // 5. Enquiry: one asked about a place the other owns
        try {
            $stmt = $db->prepare("
                SELECT 1 FROM hall_enquiries e JOIN courts c ON c.id = e.court_id
                WHERE (e.user_id = ? AND c.owner_id = ?) OR (e.user_id = ? AND c.owner_id = ?) LIMIT 1
            ");
            $stmt->execute([$userId, $otherId, $otherId, $userId]);
            if ($stmt->fetch()) $types[] = 'enquiry';
        } catch (PDOException $e) { /* before schema v47 */ }

        return $types;
    }

    /**
     * Public boolean check: can userId1 message userId2?
     * Used internally and can be called by other controllers.
     */
    public function isConnected(int $userId1, int $userId2): bool {
        $db = Database::getConnection();
        return !empty($this->getConnectionTypes($db, $userId1, $userId2));
    }

    /**
     * Check if two users are connected (for DM/group creation validation).
     */
    private function areConnected(PDO $db, int $userId, int $otherUserId): bool {
        $connected = $this->getConnectedUserIds($db, $userId);
        return in_array($otherUserId, $connected);
    }

    // -- Helpers --

    private function isMember(PDO $db, int $groupId, int $userId): bool {
        $stmt = $db->prepare("SELECT 1 FROM chat_members WHERE group_id = ? AND user_id = ? LIMIT 1");
        $stmt->execute([$groupId, $userId]);
        return (bool)$stmt->fetch();
    }

    private function isAdmin(PDO $db, int $groupId, int $userId): bool {
        $stmt = $db->prepare("SELECT 1 FROM chat_members WHERE group_id = ? AND user_id = ? AND role = 'admin' LIMIT 1");
        $stmt->execute([$groupId, $userId]);
        return (bool)$stmt->fetch();
    }
}
