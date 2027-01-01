<?php

/** Creates the day-booking tables and columns from the migration file (safe to run again). */
final class DayBookingSchema
{
    public const FILES = ['054_day_booking.sql', '055_booking_profiles.sql', '056_booking_group.sql', '057_services.sql', '058_service_diary.sql', '059_enquiry_requests.sql', '060_appointments.sql', '061_visits.sql', '062_classes.sql', '063_licences.sql', '064_admin.sql', '065_admin_staff.sql', '066_payment_idempotency.sql', '067_home_cards.sql', '071_change_requests.sql', '072_push_devices.sql', '073_session_day_before.sql', '074_vehicle_dropoff.sql', '075_clinic_tokens.sql', '076_appointment_people.sql', '077_service_prep.sql', '078_visit_urgent_repeat.sql', '079_class_plans.sql', '080_class_courses.sql', '081_quote_token.sql', '082_site_visits.sql', '083_class_fee_payments.sql'];

    public static function ensure(PDO $db): void
    {
        foreach (self::FILES as $file) self::run($db, $file);
    }

    private static function run(PDO $db, string $file): void
    {
        $sql = preg_replace('/^--.*$/m', '', (string)file_get_contents(__DIR__ . '/../migrations/' . $file));
        foreach (array_filter(array_map('trim', explode(';', $sql))) as $statement) {
            try {
                $db->exec($statement);
            } catch (PDOException $e) {
                // 1060 duplicate column, 1061 duplicate key, 1091 nothing to drop: already applied.
                $code = (int)($e->errorInfo[1] ?? 0);
                if (!in_array($code, [1060, 1061, 1091], true)) throw $e;
            }
        }
    }
}
