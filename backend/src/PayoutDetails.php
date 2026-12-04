<?php

/** Format rules for an owner's payout bank account, UPI ID and PAN. */
final class PayoutDetails
{
    /**
     * Checks the submitted details. Blank account number or PAN means "keep the saved one",
     * so they are only required when nothing is saved yet.
     *
     * @param array<string,mixed> $data
     * @return array{error:?string, values:array<string,string>}
     */
    public static function check(array $data, bool $hasSavedAccount): array
    {
        $type = ($data['account_type'] ?? '') === 'upi' ? 'upi' : 'bank_account';
        $holder = trim((string)($data['account_holder'] ?? ''));
        $account = preg_replace('/\s+/', '', (string)($data['account_number'] ?? ''));
        $ifsc = strtoupper(trim((string)($data['ifsc_code'] ?? '')));
        $upi = trim((string)($data['upi_vpa'] ?? ''));
        $pan = strtoupper(trim((string)($data['pan_number'] ?? '')));
        $values = ['account_type' => $type, 'account_holder' => $holder, 'account_number' => $account,
            'ifsc_code' => $ifsc, 'upi_vpa' => $upi, 'pan_number' => $pan];

        $fail = static fn(string $message): array => ['error' => $message, 'values' => $values];
        if ($holder === '' || strlen($holder) > 150) {
            return $fail('Enter the account holder name');
        }
        if ($type === 'bank_account') {
            if ($account === '' && !$hasSavedAccount) {
                return $fail('Enter the account number');
            }
            if ($account !== '' && !preg_match('/^\d{9,18}$/', $account)) {
                return $fail('Account number must be 9 to 18 digits');
            }
            if (!preg_match('/^[A-Z]{4}0[A-Z0-9]{6}$/', $ifsc)) {
                return $fail('Enter a valid IFSC code, like SBIN0001234');
            }
        } elseif (!preg_match('/^[A-Za-z0-9._-]{2,256}@[A-Za-z][A-Za-z0-9]{1,63}$/', $upi)) {
            return $fail('Enter a valid UPI ID, like name@okaxis');
        }
        if ($pan !== '' && !preg_match('/^[A-Z]{5}\d{4}[A-Z]$/', $pan)) {
            return $fail('Enter a valid PAN, like ABCDE1234F');
        }
        return ['error' => null, 'values' => $values];
    }
}
