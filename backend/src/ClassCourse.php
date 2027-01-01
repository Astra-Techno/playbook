<?php

require_once __DIR__ . '/DayBooking.php';
require_once __DIR__ . '/Notify.php';
require_once __DIR__ . '/Push.php';

/**
 * Courses for classes (docs/services/CLASSES.md §7): a batch can be a course of a set number of
 * classes for one price, paid once, instead of a monthly fee. Driving schools sell 15 classes
 * with the learner's licence (LLR) included; music and dance sell 8- or 12-class packages.
 *
 * class_batches.course_sessions holds the number of classes (null: a monthly batch) and
 * course_note what it includes. Each student keeps sessions_done; the team marks a class done,
 * and at the last one the student has finished (state 'finished', finished_on) and the seat frees.
 * A course's fee is paid once: paid_until holds the day it was paid.
 */
final class ClassCourse
{
    public const MAX_SESSIONS = 100;
    public const MAX_NOTE = 120;

    /** The course fields of a batch from a request, over the current ones. */
    public static function cleanBatch(array $b, ?array $current, int $taken): array
    {
        $was = isset($current['course_sessions']) ? (int)$current['course_sessions'] : null;
        $out = ['course_sessions' => $was, 'course_note' => $current['course_note'] ?? null];
        if (array_key_exists('course', $b)) {
            $c = $b['course'];
            if ($c === null || $c === false) {
                $out = ['course_sessions' => null, 'course_note' => null];
            } else {
                $n = is_array($c) ? ($c['sessions'] ?? null) : null;
                if (!is_numeric($n) || (int)$n != $n || (int)$n < 1 || (int)$n > self::MAX_SESSIONS) throw new InvalidArgumentException('A course has 1 to ' . self::MAX_SESSIONS . ' classes');
                $note = trim(preg_replace('/\s+/', ' ', (string)($c['note'] ?? '')));
                if (mb_strlen($note) > self::MAX_NOTE) throw new InvalidArgumentException('Keep "what it includes" under ' . self::MAX_NOTE . ' characters');
                $out = ['course_sessions' => (int)$n, 'course_note' => $note !== '' ? $note : null];
            }
        }
        // A batch with students stays a course or a monthly batch: their fees were agreed that way.
        if ($taken > 0 && ($was === null) !== ($out['course_sessions'] === null)) {
            throw new InvalidArgumentException("This batch has students. Make a new batch to change between monthly and a course.");
        }
        return $out;
    }

    public static function isCourse(array $row): bool
    {
        return isset($row['course_sessions']) && $row['course_sessions'] !== null && (int)$row['course_sessions'] > 0;
    }

    /** What the apps show for a batch: 'course' => {sessions, note}, or null for a monthly batch. */
    public static function batchView(array $b): array
    {
        return ['course' => self::isCourse($b) ? ['sessions' => (int)$b['course_sessions'], 'note' => $b['course_note'] ?? null] : null];
    }

    /** A student's course: {sessions, done, left, note, finished_on}, or null. */
    public static function studentView(array $s): ?array
    {
        if (!self::isCourse($s)) return null;
        $n = (int)$s['course_sessions'];
        $done = min($n, (int)($s['sessions_done'] ?? 0));
        return ['sessions' => $n, 'done' => $done, 'left' => $n - $done, 'note' => $s['course_note'] ?? null, 'finished_on' => $s['finished_on'] ?? null];
    }

    /** A course's fee: paid once, else due like a first fee. */
    public static function feeState(array $s, string $firstDue, string $today): string
    {
        if (($s['paid_until'] ?? null) !== null) return 'paid';
        return ClassBatch::feeState(null, $firstDue, $today);
    }

    /**
     * The team marks a class done ($undo: takes the last one back). At the last class the student
     * has finished the course and the seat frees; the customer is told.
     */
    public static function markClass(PDO $db, int $id, array $user, bool $undo): array
    {
        $s = ClassBatch::student($db, $id);
        if (!$s || ClassBatch::role($db, $s, $user) !== 'team') throw new DomainException('Student not found', 404);
        if (!self::isCourse($s)) throw new InvalidArgumentException('This batch is not a course');
        $n = (int)$s['course_sessions'];
        $done = (int)$s['sessions_done'];
        $today = substr(DayBooking::now(), 0, 10);
        if ($undo) {
            if ($done <= 0) throw new InvalidArgumentException('No class is marked done yet');
            // Taking back the last class reopens a finished course, if its seat is still free.
            if ($s['state'] === 'finished') {
                $stmt = $db->prepare("SELECT COUNT(*) FROM class_students WHERE batch_id = ? AND state = 'active'");
                $stmt->execute([(int)$s['batch_id']]);
                $seats = $db->prepare('SELECT seats FROM class_batches WHERE id = ?');
                $seats->execute([(int)$s['batch_id']]);
                if ((int)$stmt->fetchColumn() >= (int)$seats->fetchColumn()) throw new DomainException('The batch is full now. Add a seat first.', 409);
            } elseif ($s['state'] !== 'active') {
                throw new DomainException('This student has left the batch', 409);
            }
            $upd = $db->prepare("UPDATE class_students SET sessions_done = ?, state = 'active', finished_on = NULL WHERE id = ? AND sessions_done = ?");
            $upd->execute([$done - 1, $id, $done]);
        } else {
            if ($s['state'] !== 'active') throw new DomainException('This student has left the batch', 409);
            $next = min($n, $done + 1);
            $finished = $next >= $n;
            $upd = $db->prepare('UPDATE class_students SET sessions_done = ?, state = ?, finished_on = ? WHERE id = ? AND sessions_done = ?');
            $upd->execute([$next, $finished ? 'finished' : 'active', $finished ? $today : null, $id, $done]);
            if ($upd->rowCount() === 1 && $s['source'] === 'app' && $s['user_id'] !== null) {
                [$title, $body] = $finished
                    ? ["{$s['place']}: course finished", "{$s['student_name']} has finished {$s['batch_name']}, all $n classes."]
                    : ["{$s['place']}: class $next of $n done", "{$s['student_name']}, {$s['batch_name']}: " . ($n - $next) . ' ' . ($n - $next === 1 ? 'class' : 'classes') . ' left.'];
                self::tell((int)$s['user_id'], $title, $body, (int)$s['court_id'], $id, $db);
            }
        }
        if ($upd->rowCount() !== 1) throw new DomainException('This student just changed. Reload.', 409);
        return ClassBatch::view(ClassBatch::student($db, $id), 'team', DayBooking::now());
    }

    private static function tell(int $userId, string $title, string $body, int $courtId, int $id, PDO $db): void
    {
        try {
            Notify::row($db, $userId, 'class', $title, $body, $courtId, ['student_id' => (string)$id]);
            Push::sendToUser($userId, $title, $body, ['type' => 'class', 'court_id' => (string)$courtId, 'student_id' => (string)$id]);
        } catch (Throwable $e) {
            error_log('class notification failed: ' . $e->getMessage());
        }
    }
}
