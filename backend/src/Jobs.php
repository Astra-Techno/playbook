<?php

/**
 * Runs the scheduled work (ScheduledJobs) from the API itself, for a server without a cron:
 * after a request has been answered, at most once every few minutes, and only one at a time.
 * The apps ask the server every few seconds while they are open, so reminders go out on time
 * whenever anyone uses KoCourt. A server with a cron can turn this off with JOBS_IN_REQUESTS=0.
 */
final class Jobs
{
    /** Reminders, owner notes and payment checks: every 5 minutes. */
    public const EVERY_MINUTES = 5;
    /** Membership renewal reminders: once a day, from this hour (IST). */
    public const MEMBERSHIPS_FROM_HOUR = 9;

    /** Whether a run is due, by the stamp file's time: cheap enough to ask on every request. */
    public static function due(string $stamp, int $nowTs): bool
    {
        clearstatcache(true, $stamp);
        $last = @filemtime($stamp);
        return $last === false || $nowTs - $last >= self::EVERY_MINUTES * 60;
    }

    /** Whether today's membership reminders are still to send, given the day they last went. */
    public static function membershipsDue(?string $lastDay, string $now): bool
    {
        return (int)date('G', strtotime($now)) >= self::MEMBERSHIPS_FROM_HOUR && $lastDay !== substr($now, 0, 10);
    }

    public static function stampFile(): string
    {
        return rtrim(sys_get_temp_dir(), '/') . '/kocourt_jobs_' . md5(__DIR__);
    }

    /** Called at the end of an API request (index.php). Never throws. */
    public static function afterResponse(): void
    {
        if (PHP_SAPI === 'cli' || getenv('JOBS_IN_REQUESTS') === '0' || ($_ENV['JOBS_IN_REQUESTS'] ?? null) === '0') return;
        $stamp = self::stampFile();
        if (!self::due($stamp, time())) return;
        @touch($stamp); // other requests skip straight away, even while this run is going
        // Send the answer first, so nobody waits for the reminders.
        if (function_exists('fastcgi_finish_request')) {
            fastcgi_finish_request();
        } elseif (function_exists('litespeed_finish_request')) {
            litespeed_finish_request();
        } else {
            return; // no way to answer first: leave the work for a server that can
        }
        ignore_user_abort(true);
        @set_time_limit(120);
        try {
            self::run(Database::getConnection(), DayBooking::now());
        } catch (Throwable $e) {
            error_log('[jobs] ' . $e->getMessage());
        }
    }

    /** One run: only when no other run holds the lock. @return array<string,mixed>|null what was done */
    public static function run(PDO $db, string $now): ?array
    {
        require_once __DIR__ . '/ScheduledJobs.php';
        if ((int)$db->query("SELECT GET_LOCK('kocourt_jobs', 0)")->fetchColumn() !== 1) return null;
        try {
            $done = ['reminders' => ScheduledJobs::reminders($db, $now)];
            try {
                $done['payments'] = ScheduledJobs::payments($db);
            } catch (Throwable $e) {
                error_log('[jobs] payments: ' . $e->getMessage());
            }
            $dayFile = self::stampFile() . '_members';
            $last = @file_get_contents($dayFile);
            if (self::membershipsDue($last === false ? null : trim($last), $now)) {
                $done['memberships'] = ScheduledJobs::memberships($db, substr($now, 0, 10));
                @file_put_contents($dayFile, substr($now, 0, 10));
            }
            return $done;
        } finally {
            $db->query("SELECT RELEASE_LOCK('kocourt_jobs')");
        }
    }
}
