// المخزون، الهدية، موعد التسليم، الكتابة على المنتج، التقييمات، وتذكير المناسبات.

import assert from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';

import { remindOccasions } from '../src/occasions.js';
import { addDays, baghdadToday, weekDayOf } from '../src/schedule.js';
import {
  api, db, makeContext, orderBody, reset, seed, seedStore, sent,
} from './helpers.js';

beforeEach(async () => {
  await reset();
  await seedStore();
});

const admin = { token: 'uid:admin1' };
const get = async (path) => (await db.get(path))?.data;
const setStatus = (orderId, status) => api('/api/admin/order-status', { orderId, status }, admin);

describe('stock', () => {
  beforeEach(() => seed({ 'products/p1': { name: 'ساعة خشب', price: 35000, available: true, stock: 3 } }));

  it('an order takes stock once, and cancelling returns it once', async () => {
    const body = orderBody({ items: [{ productId: 'p1', quantity: 2 }, { productId: 'p2', quantity: 1 }] });
    assert.equal((await api('/api/orders', body)).status, 200);
    assert.equal((await api('/api/orders', body)).body.duplicate, true);
    assert.equal((await get('products/p1')).stock, 1);
    assert.equal((await get('products/p2')).stock, undefined, 'untracked products stay unlimited');

    await setStatus(body.requestId, 'cancelled');
    await setStatus(body.requestId, 'cancelled');
    assert.equal((await get('products/p1')).stock, 3);
  });

  it('quantities of the same product are added up across lines', async () => {
    const items = [{ productId: 'p1', quantity: 2, note: 'أ' }, { productId: 'p1', quantity: 2, note: 'ب' }];
    const quote = await api('/api/quote', { items });
    assert.deepEqual(quote.body.unavailable, [{ productId: 'p1', name: 'ساعة خشب', reason: 'stock', left: 1 }]);
    const res = await api('/api/orders', orderBody({ items }));
    assert.equal(res.status, 409);
    assert.equal(res.body.error, 'الكمية المطلوبة ما متوفرة، قلل العدد');
    assert.equal((await get('products/p1')).stock, 3);
  });

  it('two customers cannot both buy the last piece', async () => {
    await seed({ 'products/p1': { name: 'ساعة خشب', price: 35000, available: true, stock: 1 } });
    const order = () => api('/api/orders', orderBody({ items: [{ productId: 'p1', quantity: 1 }] }));
    const results = await Promise.all([order(), order(), order()]);
    assert.equal(results.filter((r) => r.status === 200).length, 1, JSON.stringify(results.map((r) => r.body)));
    assert.equal((await get('products/p1')).stock, 0);
  });
});

describe('gifts', () => {
  const gift = { wrap: true, message: 'كل عام وانتِ بخير', recipientName: 'سارة', recipientPhone: '07709998877' };

  it('wrapping price comes from settings, outside coupons and points', async () => {
    await seed({ 'settings/gift': { enabled: true, wrapEnabled: true, wrapPrice: 3000 } });
    const body = orderBody({ gift: { ...gift, fee: 1 }, coupon: 'WELCOME10', expectedTotal: 68000 });
    const res = await api('/api/orders', body, { token: 'uid:u1' });
    assert.equal(res.status, 200, JSON.stringify(res.body));
    const order = await get(`orders/${body.requestId}`);
    assert.equal(order.giftFee, 3000);
    assert.equal(order.total, 68000); // 70,000 - 5,000 + 3,000
    assert.deepEqual(order.gift, gift);
    for (const part of [/هدية ويا تغليف/, /المستلم: سارة/, /كل عام وانتِ بخير/, /التغليف: 3,000/]) {
      assert.match(sent.telegram[0].text, part);
    }
    await setStatus(body.requestId, 'done');
    assert.equal((await get('wallets/u1')).points, 65, 'no points for wrapping');
  });

  it('without wrapping in the settings, the message still arrives and nothing is charged', async () => {
    const body = orderBody({ gift });
    assert.equal((await api('/api/orders', body)).body.total, 70000);
    assert.equal((await get(`orders/${body.requestId}`)).gift.wrap, false);
  });
});

describe('delivery date', () => {
  const on = (days) => {
    const deliveryDate = addDays(baghdadToday(new Date()), days);
    return { deliveryDate, deliveryDay: weekDayOf(deliveryDate) };
  };

  it('respects preparation days and closed days', async () => {
    const open = on(3);
    await seed({ 'settings/schedule': { leadDays: 2, closedDays: [on(4).deliveryDay] } });
    const place = async (overrides) => api('/api/orders', orderBody(overrides));
    assert.equal((await place(on(1))).body.code, 'invalid_date');
    assert.equal((await place(on(4))).body.code, 'invalid_date');
    assert.equal((await place(on(90))).body.code, 'invalid_date');
    assert.equal((await place({ ...open, deliveryDate: '2026-02-30' })).body.code, 'invalid_date');
    assert.equal((await place({ ...open, deliveryDay: on(2).deliveryDay })).body.code, 'invalid_date');

    const body = orderBody(open);
    assert.equal((await api('/api/orders', body)).status, 200);
    assert.equal((await get(`orders/${body.requestId}`)).deliveryDate, open.deliveryDate);
    const [, month, day] = open.deliveryDate.split('-').map(Number);
    assert.ok(sent.telegram[0].text.includes(`${open.deliveryDay} ${day}/${month}`));
  });

  it('old app versions still order with a week day only', async () => {
    assert.equal((await api('/api/orders', orderBody())).status, 200);
  });
});

describe('name on the product', () => {
  beforeEach(() => seed({
    'products/n1': { name: 'ميدالية', price: 10000, available: true, nameDesign: { maxLength: 10, fonts: ['رقعة', 'كوفي'] } },
  }));
  const quote = async (options) => (await api('/api/quote', { items: [{ productId: 'n1', quantity: 1, options }] })).body;

  it('accepts the text and an offered font', async () => {
    const options = [{ name: 'الاسم على المنتج', value: 'علي' }, { name: 'خط الاسم', value: 'رقعة' }];
    assert.deepEqual((await quote(options)).items[0].options, options);
  });

  it('rejects long text, unknown fonts, and products without the feature', async () => {
    assert.equal((await quote([{ name: 'الاسم على المنتج', value: 'اسم طويل كلش كلش' }])).unavailable.length, 1);
    assert.equal((await quote([{ name: 'خط الاسم', value: 'غريب' }])).unavailable.length, 1);
    const res = await api('/api/quote', { items: [{ productId: 'p1', quantity: 1, options: [{ name: 'الاسم على المنتج', value: 'علي' }] }] });
    assert.equal(res.body.unavailable.length, 1);
  });
});

describe('reviews', () => {
  async function delivered(token) {
    const body = orderBody();
    const placed = await api('/api/orders', body, token ? { token } : {});
    await setStatus(body.requestId, 'done');
    return { orderId: body.requestId, key: placed.body.trackingKey };
  }

  it('only the buyer, after delivery, once', async () => {
    const body = orderBody();
    const placed = await api('/api/orders', body);
    const review = { orderId: body.requestId, key: placed.body.trackingKey, productId: 'p1', stars: 5 };
    assert.equal((await api('/api/reviews', review)).body.code, 'not_delivered');
    await setStatus(body.requestId, 'done');
    assert.equal((await api('/api/reviews', { ...review, key: 'wrong' })).status, 404);
    assert.equal((await api('/api/reviews', { ...review, key: undefined }, { token: 'uid:other' })).status, 404);
    assert.equal((await api('/api/reviews', { ...review, productId: 'p2' })).status, 400);
    assert.equal((await api('/api/reviews', { ...review, stars: 6 })).status, 400);
    assert.equal((await api('/api/reviews', { ...review, imageUrl: 'https://evil.example/x.jpg' })).status, 400);
    const both = await Promise.all([api('/api/reviews', review), api('/api/reviews', review)]);
    assert.equal(both.filter((r) => r.status === 200).length, 1, JSON.stringify(both));
    assert.equal((await db.query('reviews')).length, 1);
    assert.deepEqual((await api('/api/orders/track', { orderId: body.requestId, key: placed.body.trackingKey })).body.reviewed, ['p1']);
  });

  it('approval updates the product rating, and deleting takes it back', async () => {
    const { orderId } = await delivered('uid:u1');
    await api('/api/reviews', { orderId, productId: 'p1', stars: 4, text: 'حلو' }, { token: 'uid:u1' });
    const [{ id, data }] = await db.query('reviews');
    assert.equal(data.status, 'pending');
    assert.equal(data.name, 'علي');
    assert.equal((await get('products/p1')).ratingCount, undefined);

    assert.equal((await api('/api/admin/review', { id, action: 'approve' }, { token: 'uid:u1' })).status, 403);
    await api('/api/admin/review', { id, action: 'approve' }, admin);
    await api('/api/admin/review', { id, action: 'approve' }, admin);
    let product = await get('products/p1');
    assert.deepEqual([product.ratingSum, product.ratingCount, product.price], [4, 1, 35000]);

    await api('/api/admin/review', { id, action: 'delete' }, admin);
    await api('/api/admin/review', { id, action: 'delete' }, admin);
    product = await get('products/p1');
    assert.deepEqual([product.ratingSum, product.ratingCount], [0, 0]);
  });
});

describe('occasion reminders', () => {
  it('sends once a year, a few days before', async () => {
    const today = baghdadToday(new Date());
    const date = addDays(today, 7);
    const [year, month, day] = date.split('-').map(Number);
    const base = { userId: 'u1', title: 'عيد ميلاد سارة', month, day, daysBefore: 7, pushToken: 'tok' };
    await seed({
      'occasions/a': { ...base, remindOn: today },
      'occasions/b': { ...base, title: 'بعدين', remindOn: addDays(today, 1) },
    });
    const ctx = await makeContext({});
    assert.equal(await remindOccasions(ctx), 1);
    assert.equal(await remindOccasions(ctx), 0);
    assert.equal(sent.push.length, 1);
    assert.equal(sent.push[0].notification.title, '🎁 عيد ميلاد سارة بعد 7 أيام');
    const next = (await get('occasions/a')).remindOn;
    assert.equal(addDays(next, 7).slice(0, 4), String(year + 1));
  });
});
