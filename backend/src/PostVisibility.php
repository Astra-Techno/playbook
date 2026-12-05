<?php

/** Who may see a community post: its visibility setting, user tags and player reports. */
final class PostVisibility
{
    /** A post leaves everyone's feed (but the author's) at this many reports. */
    public const HIDE_AFTER = 3;

    /** User ids tagged on a post. posts.tags holds [{kind, id, name}]; court tags are not people. */
    public static function taggedUserIds($tagsJson): array
    {
        $tags = is_string($tagsJson) ? json_decode($tagsJson, true) : null;
        if (!is_array($tags)) {
            return [];
        }
        $ids = [];
        foreach ($tags as $tag) {
            if (is_array($tag) && ($tag['kind'] ?? 'user') === 'user' && (int)($tag['id'] ?? 0) > 0) {
                $ids[] = (int)$tag['id'];
            }
        }
        return $ids;
    }

    /** @param array $post row with user_id, visibility, tags */
    public static function canSee(array $post, int $viewerId, int $reportCount, bool $reportedByViewer): bool
    {
        if ($viewerId > 0 && (int)$post['user_id'] === $viewerId) {
            return true;
        }
        $visibility = $post['visibility'] ?? 'public';
        // only_me (and anything unknown) is the author's alone; tagged adds the tagged players.
        if ($visibility !== 'public'
            && ($visibility !== 'tagged' || $viewerId <= 0 || !in_array($viewerId, self::taggedUserIds($post['tags'] ?? null), true))) {
            return false;
        }
        return !$reportedByViewer && $reportCount < self::HIDE_AFTER;
    }
}
