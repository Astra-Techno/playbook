<?php

require_once __DIR__ . '/../OnboardingCase.php';
require_once __DIR__ . '/../OnboardingSetup.php';
require_once __DIR__ . '/../MemberImport.php';
require_once __DIR__ . '/../VenuePublication.php';

/**
 * /onboarding/... routes (plan PR 2). Thin: every rule lives in OnboardingCase and the
 * setup and import services, which the tests exercise directly.
 *
 *   GET  /onboarding/me                    { is_executive, waiting: [cases for my number] }
 *   GET  /onboarding/cases                 cases in my scope (?stage=&include_closed=1)
 *   POST /onboarding/cases                 { owner_phone, place_id?, name? }
 *   GET  /onboarding/cases/{id}
 *   PATCH /onboarding/cases/{id}           { revision, step, value }  (409 when stale)
 *   POST /onboarding/cases/{id}/assign     admin: { user_id }
 *   POST /onboarding/cases/{id}/owner-phone admin: { phone }
 *   POST /onboarding/cases/{id}/cancel
 *   POST /onboarding/cases/{id}/accept     owner on their own phone: { revision }
 *   GET  /onboarding/cases/{id}/members    the member grid, checked, with plan words and counts
 *   PUT  /onboarding/cases/{id}/members    { rows: [{name, phone, plan, paid_on, ends_on, still_owes, price, set_aside, keep_both}] }
 *   PUT  /onboarding/cases/{id}/member-plans { map: { plan word: plan client_id } }
 *   GET  /onboarding/agents                admin
 *   POST /onboarding/agents                admin: { phone, active }
 */
class OnboardingController
{
    public function handle(array $seg): void
    {
        $method = $_SERVER['REQUEST_METHOD'];
        $user = Auth::require();
        $db = Database::getConnection();
        try {
            $body = $this->body();
            $id = isset($seg[2]) && ctype_digit((string)$seg[2]) ? (int)$seg[2] : null;
            $action = $seg[3] ?? null;

            if (($seg[1] ?? '') === 'me' && $method === 'GET') {
                $this->json(['is_executive' => OnboardingCase::isAgent($db, $user), 'is_admin' => OnboardingCase::isAdmin($user),
                    'waiting' => array_map(fn($c) => $this->summary($db, $c, $user), OnboardingCase::waitingFor($db, $user))]);
                return;
            }
            if (($seg[1] ?? '') === 'agents') {
                if (!OnboardingCase::isAdmin($user)) OnboardingCase::fail(403, 'FORBIDDEN', 'Admins only.');
                if ($method === 'GET') {
                    $rows = $db->query('SELECT a.user_id, a.active, u.name, u.phone FROM onboarding_agents a JOIN users u ON u.id = a.user_id ORDER BY a.active DESC, u.name')->fetchAll(PDO::FETCH_ASSOC);
                    $this->json(['agents' => $rows]);
                    return;
                }
                if ($method === 'POST') {
                    $this->json(OnboardingCase::setAgent($db, $user, (string)($body['phone'] ?? ''), !array_key_exists('active', $body) || !empty($body['active'])));
                    return;
                }
            }
            if (($seg[1] ?? '') !== 'cases') OnboardingCase::fail(404, 'NOT_FOUND', 'Not found.');

            if ($id === null) {
                if ($method === 'GET') {
                    $rows = OnboardingCase::listFor($db, $user, $_GET);
                    $this->json(['cases' => array_map(fn($c) => $this->summary($db, $c, $user), $rows)]);
                    return;
                }
                if ($method === 'POST') {
                    $case = OnboardingCase::create($db, $user, $body);
                    http_response_code(201);
                    $this->json(['case' => $this->full($db, $case, $user)]);
                    return;
                }
            } elseif ($action === null) {
                if ($method === 'GET') {
                    $this->json(['case' => $this->full($db, OnboardingCase::loadFor($db, $id, $user), $user)]);
                    return;
                }
                if ($method === 'PATCH' || $method === 'PUT') {
                    $case = OnboardingCase::saveStep($db, $user, $id, (int)($body['revision'] ?? 0), (string)($body['step'] ?? ''), $body['value'] ?? null, $this->validator((string)($body['step'] ?? '')));
                    $this->json(['case' => $this->full($db, $case, $user)]);
                    return;
                }
            } elseif ($action === 'members' && $method === 'GET') {
                $this->json(['members' => MemberImport::review($db, OnboardingCase::loadFor($db, $id, $user))]);
                return;
            } elseif ($action === 'members' && ($method === 'PUT' || $method === 'POST')) {
                $this->json(['members' => MemberImport::saveRows($db, $user, $id, is_array($body['rows'] ?? null) ? $body['rows'] : [])]);
                return;
            } elseif ($action === 'member-plans' && ($method === 'PUT' || $method === 'POST')) {
                $this->json(['members' => MemberImport::savePlanMap($db, $user, $id, is_array($body['map'] ?? null) ? $body['map'] : [])]);
                return;
            } elseif ($method === 'POST') {
                switch ($action) {
                    case 'assign':
                        $this->json(['case' => $this->full($db, OnboardingCase::assign($db, $user, $id, (int)($body['user_id'] ?? 0)), $user)]);
                        return;
                    case 'owner-phone':
                        $this->json(['case' => $this->full($db, OnboardingCase::correctOwnerPhone($db, $user, $id, (string)($body['phone'] ?? '')), $user)]);
                        return;
                    case 'cancel':
                        $this->json(['case' => $this->full($db, OnboardingCase::cancel($db, $user, $id), $user)]);
                        return;
                    case 'accept':
                        $ready = OnboardingSetup::summary(OnboardingCase::draft(OnboardingCase::loadFor($db, $id, $user)), $this->memberSummary($db, OnboardingCase::loadFor($db, $id, $user)));
                        if (!$ready['can_confirm']) OnboardingCase::fail(422, 'SETUP_INCOMPLETE', 'The setup is not finished yet: ' . implode(', ', $ready['missing']) . '.');
                        $result = OnboardingCase::accept($db, $user, $id, (int)($body['revision'] ?? 0), $this->materializer());
                        $this->json([
                            'message'  => 'Your venue is set up. It stays private until you start taking bookings.',
                            'court_id' => $result['court_id'],
                            'results'  => $result['results'] ?? [],
                        ]);
                        return;
                }
            }
            OnboardingCase::fail(404, 'NOT_FOUND', 'Not found.');
        } catch (OnboardingError $e) {
            http_response_code($e->status);
            $this->json(['code' => $e->errorCode, 'message' => $e->getMessage()]);
        } catch (JsonException $e) {
            http_response_code(422);
            $this->json(['code' => 'BAD_JSON', 'message' => 'The request could not be read.']);
        }
    }

    /** Checks a step's value before it is saved. Filled in by the setup service (PR 3). */
    protected function validator(string $step): ?callable
    {
        return fn($value) => OnboardingSetup::validate($step, $value);
    }

    /** Builds the venue's courts, prices, plans and members at acceptance (PR 3, PR 4). */
    protected function materializer(): ?callable
    {
        return function (PDO $db, array $case, int $ownerId, int $courtId): array {
            $setup = OnboardingSetup::materialize($db, $case, $ownerId, $courtId);
            $setup['members'] = MemberImport::commit($db, $case, $ownerId, $courtId, $setup['plans']);
            // Desk-only first week starts now; KoCourt's check happens in the background.
            $setup['publication_state'] = VenuePublication::afterSetupConfirmed($db, $courtId);
            return $setup;
        };
    }

    protected function summary(PDO $db, array $case, array $user): array
    {
        $full = OnboardingCase::present($db, $case, $user);
        $full['venue_name'] = $full['draft']['venue']['name'] ?? '';
        unset($full['draft']);
        return $full;
    }

    protected function full(PDO $db, array $case, array $user): array
    {
        $out = OnboardingCase::present($db, $case, $user);
        $out['summary'] = OnboardingSetup::summary(OnboardingCase::draft($case), $this->memberSummary($db, $case));
        return $out;
    }

    /** The member import's counts for the summary card (PR 4), or null when there is none. */
    protected function memberSummary(PDO $db, array $case): ?array
    {
        $review = MemberImport::review($db, $case);
        return $review['counts'];
    }

    private function body(): array
    {
        $raw = file_get_contents('php://input');
        if ($raw === '' || $raw === false) return [];
        $data = json_decode($raw, true, 512, JSON_THROW_ON_ERROR);
        return is_array($data) ? $data : [];
    }

    protected function json(array $data): void
    {
        echo json_encode($data, JSON_UNESCAPED_UNICODE);
    }
}
