// Who may do what: owner-only, staff-role and player-private actions, checked
// from the outside. Runs against the local test server only (it writes data):
//   php e2e-tests/local-server/setup.php
//   php -S 127.0.0.1:8787 e2e-tests/local-server/router.php
//   npx playwright test permissions.spec.js
const { test, expect } = require('@playwright/test');

const API = process.env.E2E_API_BASE_URL || 'http://127.0.0.1:8787/api';
if (!/127\.0\.0\.1|localhost/.test(API)) throw new Error('permissions.spec.js writes data: run it against a local test server');

const OWNER_PHONE = '9994439081'; // owns venues 1, 2, 5, 6 (setup.php)
const VENUE = 2;
// A new number each run, so a run never inherits the staff role an earlier run gave.
const STRANGER_PHONE = '98' + String(Date.now()).slice(-8);
test.describe.configure({ mode: 'serial' });

async function login(request, phone, name) {
  await request.post(`${API}/auth/send-otp`, { data: { phone } });
  const res = await request.post(`${API}/auth/verify-otp`, { data: { phone, otp: '1234', name } });
  expect(res.status()).toBe(200);
  return (await res.json()).token;
}

function call(request, token, method, path, data) {
  const headers = token ? { Authorization: `Bearer ${token}` } : {};
  if (method === 'GET') return request.get(API + path, { headers });
  if (method !== 'POST') headers['X-HTTP-Method-Override'] = method; // LiteSpeed tunnelling, as the apps do
  return request.post(API + path, { headers, data: data || {} });
}

function day(offset) {
  return new Date(Date.now() + offset * 864e5).toISOString().slice(0, 10);
}

let owner, stranger;

test('setup: owner and an unrelated player sign in', async ({ request }) => {
  owner = await login(request, OWNER_PHONE, 'Owner');
  stranger = await login(request, STRANGER_PHONE, 'Stranger');
});

test('a stranger cannot manage someone else\'s venue', async ({ request }) => {
  const d = day(30);
  const attempts = [
    ['PUT', `/courts/${VENUE}`, { name: 'Hijacked', hourly_rate: 1 }],
    ['DELETE', `/courts/${VENUE}`],
    ['POST', '/sub-courts', { court_id: VENUE, name: 'Evil', hourly_rate: 1 }],
    ['POST', '/pricing-rules', { court_id: VENUE, name: 'free', price: 1, start_hour: 0, end_hour: 23 }],
    ['POST', '/blocked-slots', { court_id: VENUE, start_time: `${d} 06:00:00`, end_time: `${d} 22:00:00`, reason: 'x' }],
    ['POST', '/plans', { court_id: VENUE, name: 'Evil', duration_days: 30, price: 1 }],
    ['POST', '/court-staff', { court_id: VENUE, phone: STRANGER_PHONE, role: 'manager' }],
    ['GET', `/court-staff?court_id=${VENUE}`],
    ['GET', `/courts/${VENUE}/customers`],
    ['GET', `/courts/${VENUE}/calendar?date=${d}`],
    ['GET', `/courts/${VENUE}/equipment`],
    ['POST', `/courts/${VENUE}/coaching`, { title: 'x' }],
    ['GET', '/bookings/1'],
    ['DELETE', '/bookings/1'],
  ];
  for (const [method, path, data] of attempts) {
    const res = await call(request, stranger, method, path, data);
    expect.soft(res.status(), `${method} ${path}`).toBeGreaterThanOrEqual(403);
    expect.soft(res.status(), `${method} ${path}`).toBeLessThan(500);
  }
});

test('a stranger cannot hold an event at someone else\'s venue (it would close the venue)', async ({ request }) => {
  const d = day(12);
  const res = await call(request, stranger, 'POST', '/tournaments', {
    court_id: VENUE, title: 'Fake Cup', sport: 'badminton', start_time: `${d} 06:00:00`, end_time: `${d} 22:00:00`,
  });
  expect(res.status()).toBe(403);
});

test('the owner can hold and publish an event at their own venue', async ({ request }) => {
  const d = day(45 + Math.floor(Math.random() * 300)); // a fresh day: an earlier run's event blocks its own
  const created = await call(request, owner, 'POST', '/tournaments', {
    court_id: VENUE, title: 'Owner Cup', sport: 'badminton', start_time: `${d} 06:00:00`, end_time: `${d} 08:00:00`,
  });
  expect(created.status()).toBe(201);
  const { id } = await created.json();
  const published = await call(request, owner, 'POST', `/tournaments/${id}/publish`);
  expect(published.status()).toBe(200);
});

test('a viewer on the staff can see the calendar but change nothing', async ({ request }) => {
  const added = await call(request, owner, 'POST', '/court-staff', { court_id: VENUE, phone: STRANGER_PHONE, role: 'viewer' });
  expect(added.status()).toBeLessThan(300);
  const d = day(33);
  expect((await call(request, stranger, 'GET', `/courts/${VENUE}/calendar?date=${day(1)}`)).status()).toBe(200);
  const denied = [
    ['POST', '/blocked-slots', { court_id: VENUE, start_time: `${d} 06:00:00`, end_time: `${d} 07:00:00`, reason: 'x' }],
    ['GET', `/courts/${VENUE}/customers`],
    ['POST', '/court-staff', { court_id: VENUE, phone: '9000000777', role: 'manager' }],
    ['PUT', `/courts/${VENUE}`, { name: 'viewer edit' }],
    ['POST', '/tournaments', { court_id: VENUE, title: 'Viewer Cup', sport: 'badminton', start_time: `${d} 10:00:00`, end_time: `${d} 12:00:00` }],
  ];
  for (const [method, path, data] of denied) {
    expect.soft((await call(request, stranger, method, path, data)).status(), `${method} ${path}`).toBe(403);
  }
});

test('private posts stay private', async ({ request }) => {
  const author = await login(request, '9900000001', 'Author');
  const res = await call(request, author, 'POST', '/posts', { content: `only me ${Date.now()}`, visibility: 'only_me' });
  const { id } = await res.json();
  expect((await call(request, stranger, 'GET', `/posts/${id}`)).status()).toBe(404);
  expect((await call(request, null, 'GET', `/posts/${id}`)).status()).toBe(404);
});

test('signed-out visitors cannot list a venue\'s regular players', async ({ request }) => {
  expect((await call(request, null, 'GET', `/courts/${VENUE}/regulars`)).status()).toBe(401);
});

test('test results accept only a GitHub run link', async ({ request }) => {
  const res = await call(request, null, 'POST', '/admin/test-results', {
    passed: 1, failed: 0, total: 1, summary: 'probe', run_url: 'javascript:alert(document.cookie)', trigger: 'manual',
  });
  expect(res.status()).toBe(200);
  const admin = await login(request, OWNER_PHONE, 'Owner');
  const list = await (await call(request, admin, 'GET', '/admin/test-results')).json();
  for (const row of list.results || []) expect(String(row.run_url || '')).not.toMatch(/^javascript:/i);
});

test('signing in on a second phone keeps the first signed in; logout ends that phone only', async ({ request }) => {
  const phone = '97' + String(Date.now()).slice(-8);
  const first = await login(request, phone, 'Two Phones');
  const second = await login(request, phone, 'Two Phones');
  expect(first).not.toBe(second);
  expect((await call(request, first, 'GET', '/auth/profile')).status()).toBe(200);
  expect((await call(request, second, 'GET', '/auth/profile')).status()).toBe(200);
  expect((await call(request, first, 'POST', '/auth/logout')).status()).toBe(200);
  expect((await call(request, first, 'GET', '/auth/profile')).status()).toBe(401);
  expect((await call(request, second, 'GET', '/auth/profile')).status()).toBe(200);
});

test('a block stops a DM both ways until it is lifted', async ({ request }) => {
  const a = await login(request, '96' + String(Date.now()).slice(-8), 'Blocker');
  const b = await login(request, '95' + String(Date.now()).slice(-8), 'Blocked');
  const bId = (await (await call(request, b, 'GET', '/auth/profile')).json()).user.id;
  expect((await call(request, a, 'POST', '/chat/blocks', { user_id: bId })).status()).toBe(200);
  const blocks = await (await call(request, a, 'GET', '/chat/blocks')).json();
  expect(blocks.users.map(u => u.id)).toContain(bId);
  // Strangers who blocked each other cannot open a DM either way.
  expect((await call(request, a, 'POST', '/chat/groups', { type: 'dm', member_ids: [bId] })).status()).toBe(403);
  expect((await call(request, a, 'POST', '/chat/reports', { user_id: bId, reason: 'nope' })).status()).toBe(422);
  expect((await call(request, a, 'POST', '/chat/reports', { user_id: bId, reason: 'spam' })).status()).toBe(201);
  expect((await call(request, a, 'DELETE', `/chat/blocks/${bId}`)).status()).toBe(200);
  expect((await (await call(request, a, 'GET', '/chat/blocks')).json()).users).toHaveLength(0);
});

test('the ledger and earnings default to the signed-in owner; another owner is forbidden', async ({ request }) => {
  const mine = await call(request, owner, 'GET', '/earnings/ledger');
  expect(mine.status()).toBe(200);
  const body = await mine.json();
  expect(body.totals).toBeTruthy();
  expect(Array.isArray(body.entries)).toBe(true);
  expect((await call(request, owner, 'GET', '/earnings')).status()).toBe(200);

  // The stranger gets their own (empty) ledger, never the owner's.
  const theirs = await call(request, stranger, 'GET', '/earnings/ledger');
  expect(theirs.status()).toBe(200);
  expect((await theirs.json()).entries).toEqual([]);
  const ownerId = (await (await call(request, owner, 'GET', '/auth/profile')).json()).user.id;
  expect((await call(request, stranger, 'GET', `/earnings/ledger?owner_id=${ownerId}`)).status()).toBe(403);
});
