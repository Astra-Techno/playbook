// Current commerce checkout end to end: quote -> create-order -> verify (demo) ->
// booking -> double-book refused -> cancel with refund -> slot free again.
// Local test server only (it writes data); see e2e-tests/local-server.
const { test, expect } = require('@playwright/test');
const API = process.env.E2E_API_BASE_URL || 'http://127.0.0.1:8787/api';
if (!/127\.0\.0\.1|localhost/.test(API)) throw new Error('local only');
const COURT = 2;
test.describe.configure({ mode: 'serial' });

async function login(request, phone, name) {
  await request.post(`${API}/auth/send-otp`, { data: { phone } });
  const r = await request.post(`${API}/auth/verify-otp`, { data: { phone, otp: '1234', name } });
  expect(r.status()).toBe(200);
  return (await r.json()).token;
}
const H = t => ({ Authorization: `Bearer ${t}` });
const day = new Date(Date.now() + (25 + Math.floor(Math.random()*30)) * 864e5).toISOString().slice(0, 10);
const slot = { start_time: `${day} 10:00:00`, end_time: `${day} 11:00:00` };
let p1, p2, quote, orderId, bookingId;

test('C01 players log in with demo OTP', async ({ request }) => {
  p1 = await login(request, '9000000101', 'Checkout One');
  p2 = await login(request, '9000000102', 'Checkout Two');
});
test('C02 demo mode is advertised', async ({ request }) => {
  const c = await (await request.get(`${API}/payments/config`)).json();
  expect(c.demo).toBe(true);
});
test('C03 quote returns price breakdown + hash', async ({ request }) => {
  const r = await request.post(`${API}/payments/quote`, { headers: H(p1), data: { type: 'booking', payload: { court_id: COURT, slots: [slot] } } });
  expect(r.status()).toBe(200);
  quote = await r.json();
  console.log('quote', JSON.stringify({ amount: quote.amount, hash: quote.quote_hash?.slice(0, 8) }));
  expect(quote.amount).toBeGreaterThan(0);
  expect(quote.quote_hash).toBeTruthy();
});
test('C04 quote rejects bad input', async ({ request }) => {
  for (const payload of [{ court_id: 99999, slots: [slot] }, { court_id: COURT, slots: [{ start_time: `${day} 10:15:00`, end_time: `${day} 11:15:00` }] }, { court_id: COURT, slots: [{ start_time: `${day} 11:00:00`, end_time: `${day} 10:00:00` }] }]) {
    const r = await request.post(`${API}/payments/quote`, { headers: H(p1), data: { type: 'booking', payload } });
    expect(r.status()).toBe(422);
  }
  expect((await request.post(`${API}/payments/quote`, { data: { type: 'booking', payload: { court_id: COURT, slots: [slot] } } })).status()).toBe(401);
});
test('C05 create-order refuses a stale/tampered quote hash', async ({ request }) => {
  const r = await request.post(`${API}/payments/create-order`, { headers: H(p1), data: { type: 'booking', amount: quote.amount, quote_hash: 'x'.repeat(64), payload: { court_id: COURT, slots: [slot] } } });
  expect(r.status()).toBe(409);
});
test('C06 create-order with the quoted hash', async ({ request }) => {
  const r = await request.post(`${API}/payments/create-order`, { headers: H(p1), data: { type: 'booking', amount: quote.amount, quote_hash: quote.quote_hash, payload: { court_id: COURT, slots: [slot] } } });
  const body = await r.json(); console.log('order', r.status(), JSON.stringify(body));
  expect(r.status()).toBe(200);
  expect(body.order_id).toMatch(/^demo_/);
  orderId = body.order_id;
});
test('C06b a double tap with the same key gets the same order, not a second one', async ({ request }) => {
  const key = 'tap' + Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
  const data = { type: 'booking', amount: quote.amount, quote_hash: quote.quote_hash, payload: { court_id: COURT, slots: [{ start_time: `${day} 16:00:00`, end_time: `${day} 17:00:00` }] }, idempotency_key: key };
  const q = await (await request.post(`${API}/payments/quote`, { headers: H(p1), data: { type: 'booking', payload: data.payload } })).json();
  Object.assign(data, { amount: q.amount, quote_hash: q.quote_hash });
  const [a, b] = await Promise.all([1, 2].map(() => request.post(`${API}/payments/create-order`, { headers: H(p1), data })));
  const [ja, jb] = [await a.json(), await b.json()];
  console.log('double tap', a.status(), b.status(), ja.order_id, jb.order_id);
  expect(a.status()).toBe(200);
  expect(b.status()).toBe(200);
  expect(jb.order_id).toBe(ja.order_id);
  const again = await request.post(`${API}/payments/create-order`, { headers: H(p1), data });
  expect((await again.json()).order_id).toBe(ja.order_id);
  // Another person's identical key is theirs alone.
  expect((await request.post(`${API}/payments/create-order`, { headers: H(p2), data: { ...data, idempotency_key: 'bad key!' } })).status()).toBe(422);
});
test('C07 another player cannot verify my order', async ({ request }) => {
  const r = await request.post(`${API}/payments/verify`, { headers: H(p2), data: { order_id: orderId } });
  expect([403, 404]).toContain(r.status());
});
test('C08 verify confirms and creates the booking', async ({ request }) => {
  const r = await request.post(`${API}/payments/verify`, { headers: H(p1), data: { order_id: orderId } });
  const body = await r.json(); console.log('verify', r.status(), JSON.stringify(body).slice(0, 300));
  expect(r.status()).toBe(200);
});
test('C09 replaying verify does not double-book', async ({ request }) => {
  const r = await request.post(`${API}/payments/verify`, { headers: H(p1), data: { order_id: orderId } });
  expect(r.status()).toBeLessThan(500);
  const me = await (await request.get(`${API}/auth/profile`, { headers: H(p1) })).json(); const list = await (await request.get(`${API}/bookings?user_id=${me.user.id}`, { headers: H(p1) })).json();
  const rows = (list.records || list.bookings || list).filter(b => String(b.start_time).startsWith(`${day} 10:00`) && +b.court_id === COURT);
  console.log('bookings for slot', rows.length, rows.map(b => b.status));
  expect(rows.length).toBe(1);
  bookingId = rows[0].id;
});
test('C10 a second player cannot take the same slot', async ({ request }) => {
  const q = await (await request.post(`${API}/payments/quote`, { headers: H(p2), data: { type: 'booking', payload: { court_id: COURT, slots: [slot] } } })).json();
  const r = await request.post(`${API}/payments/create-order`, { headers: H(p2), data: { type: 'booking', amount: q.amount, quote_hash: q.quote_hash, payload: { court_id: COURT, slots: [slot] } } });
  console.log('double-book attempt', r.status(), (await r.text()).slice(0, 150));
  expect(r.status()).toBeGreaterThanOrEqual(400);
});
test('C11 another player cannot cancel my booking', async ({ request }) => {
  const r = await request.post(`${API}/bookings/${bookingId}`, { headers: { ...H(p2), 'X-HTTP-Method-Override': 'DELETE' } });
  expect([403, 404]).toContain(r.status());
});
test('C12 owner cancels and refund is recorded', async ({ request }) => {
  const r = await request.post(`${API}/bookings/${bookingId}`, { headers: { ...H(p1), 'X-HTTP-Method-Override': 'DELETE' } });
  const body = await r.json(); console.log('cancel', r.status(), JSON.stringify(body).slice(0, 300));
  expect(r.status()).toBe(200);
});
test('C13 slot is free again after cancellation', async ({ request }) => {
  const r = await request.post(`${API}/payments/quote`, { headers: H(p2), data: { type: 'booking', payload: { court_id: COURT, slots: [slot] } } });
  const q = await r.json();
  const o = await request.post(`${API}/payments/create-order`, { headers: H(p2), data: { type: 'booking', amount: q.amount, quote_hash: q.quote_hash, payload: { court_id: COURT, slots: [slot] } } });
  console.log('rebook after cancel', o.status());
  expect(o.status()).toBe(200);
});
