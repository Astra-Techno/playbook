<?php

require_once __DIR__ . '/../BookingAssist.php';

/**
 * Booking assistant (BookingAssist):
 *   POST /places/:id/assist {text}  what the sentence says, and the booking to show already filled in
 *                                   from the place's real free times. Nothing is booked; no sign-in needed.
 */
class AssistController
{
    public function forPlace(int $placeId): void
    {
        header('Content-Type: application/json');
        if ($_SERVER['REQUEST_METHOD'] !== 'POST') { http_response_code(405); echo json_encode(['message' => 'Method not allowed']); return; }
        if (!BookingAssist::allow((string)($_SERVER['REMOTE_ADDR'] ?? ''), time())) {
            http_response_code(429);
            echo json_encode(['message' => 'Too many requests. Please pick below, or try again in a few minutes.']);
            return;
        }
        $b = json_decode((string)file_get_contents('php://input'), true);
        try {
            echo json_encode(BookingAssist::forPlace(Database::getConnection(), $placeId, (string)(is_array($b) ? ($b['text'] ?? '') : ''), DayBooking::now()));
        } catch (InvalidArgumentException $e) {
            http_response_code(422);
            echo json_encode(['message' => $e->getMessage()]);
        } catch (DomainException $e) {
            http_response_code($e->getCode() === 404 ? 404 : 400);
            echo json_encode(['message' => $e->getMessage()]);
        }
    }
}
