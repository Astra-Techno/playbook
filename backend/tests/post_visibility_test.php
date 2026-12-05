<?php

require_once __DIR__ . '/../src/PostVisibility.php';

function expect_visible($label, $condition) {
    if (!$condition) {
        fwrite(STDERR, "FAIL $label\n");
        exit(1);
    }
    echo "PASS $label\n";
}

$tags = json_encode([['kind' => 'user', 'id' => 50, 'name' => 'Ravi'], ['kind' => 'court', 'id' => 5, 'name' => 'Kick Arena']]);
$public = ['user_id' => 1, 'visibility' => 'public', 'tags' => null];
$onlyMe = ['user_id' => 1, 'visibility' => 'only_me', 'tags' => null];
$tagged = ['user_id' => 1, 'visibility' => 'tagged', 'tags' => $tags];

expect_visible('a public post is seen by anyone', PostVisibility::canSee($public, 0, 0, false));
expect_visible('an old post without visibility is public', PostVisibility::canSee(['user_id' => 1, 'visibility' => null], 2, 0, false));
expect_visible('an only-me post is hidden from others', !PostVisibility::canSee($onlyMe, 2, 0, false));
expect_visible('an only-me post is hidden when signed out', !PostVisibility::canSee($onlyMe, 0, 0, false));
expect_visible('the author always sees their post', PostVisibility::canSee($onlyMe, 1, 9, true));
expect_visible('a tagged player sees a tagged post', PostVisibility::canSee($tagged, 50, 0, false));
expect_visible('user 5 does not see it through a court tagged 5', !PostVisibility::canSee($tagged, 5, 0, false));
expect_visible('an untagged player does not see a tagged post', !PostVisibility::canSee($tagged, 7, 0, false));
expect_visible('a reporter no longer sees the post', !PostVisibility::canSee($public, 2, 1, true));
expect_visible('a post reported three times is hidden', !PostVisibility::canSee($public, 2, PostVisibility::HIDE_AFTER, false));
expect_visible('broken tags json tags nobody', PostVisibility::taggedUserIds('{oops') === []);
