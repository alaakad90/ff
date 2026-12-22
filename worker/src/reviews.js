// تقييمات المنتجات: بس اللي استلم طلبه يقيّم، مرة وحدة لكل منتج بالطلب، وما يظهر التقييم
// إلا بعد موافقة صاحب المتجر. مجموع النجوم وعددها محفوظ بالمنتج (ratingSum، ratingCount).

import { OrderError, randomKey, REQUEST_ID, sameText } from './orders.js';

const text = (value, max) => (typeof value === 'string' ? value.trim().slice(0, max) : '');
// الصور تنعرض لكل الزباين، فنقبل بس الملفات المرفوعة عن طريق التطبيق.
const PHOTO = /^https:\/\/[a-z0-9-]+\.supabase\.co\/storage\/v1\/object\/public\/[^\s?#]{1,300}$/;

/** POST /api/reviews { orderId, key?, productId, stars, text?, imageUrl? } */
export async function submitReview(ctx, user, body) {
  const { orderId, productId } = body || {};
  const stars = Number(body?.stars);
  if (typeof orderId !== 'string' || !REQUEST_ID.test(orderId)) throw new OrderError(404, 'not_found', 'الطلب مو موجود');
  if (!Number.isInteger(stars) || stars < 1 || stars > 5) throw new OrderError(400, 'invalid_review', 'اختار عدد النجوم');
  if (body?.imageUrl && !PHOTO.test(body.imageUrl)) throw new OrderError(400, 'invalid_review', 'الصورة غلط');
  const uid = user && !user.anonymous ? user.uid : '';

  const review = await ctx.db.runTransaction(async (tx) => {
    const doc = await tx.get(`orders/${orderId}`);
    const order = doc?.data;
    // صاحب الطلب: حسابه، أو مفتاح المتابعة للزائر.
    const owner = order && ((uid && order.userId === uid) || sameText(order.trackingKey, body?.key));
    if (!owner) throw new OrderError(404, 'not_found', 'الطلب مو موجود');
    if (order.status !== 'done') throw new OrderError(409, 'not_delivered', 'تكدر تقيّم بعد ما تستلم الطلب');
    const item = (order.items || []).find((i) => i.productId === productId);
    if (!item) throw new OrderError(400, 'invalid_review', 'المنتج مو بهذا الطلب');
    const reviewed = order.reviewed || [];
    if (reviewed.includes(productId)) throw new OrderError(409, 'already_reviewed', 'قيّمت هذا المنتج قبل');
    const data = {
      productId,
      productName: item.name || '',
      // الاسم الأول بس، لأن التقييم يشوفه الكل.
      name: text(order.customer?.name, 100).split(/\s+/)[0].slice(0, 30) || 'زبون',
      stars,
      text: text(body?.text, 500),
      imageUrl: body?.imageUrl || '',
      status: 'pending',
      createdAt: ctx.now,
    };
    tx.create(`reviews/${randomKey(20)}`, data);
    tx.update(`orders/${orderId}`, { reviewed: [...reviewed, productId] });
    return data;
  });
  return { ok: true, review };
}

/** POST /api/admin/review { id, action: 'approve' | 'delete' }: المدير بس. */
export async function moderateReview(ctx, body) {
  const { id, action } = body || {};
  if (typeof id !== 'string' || !/^[A-Za-z0-9]{1,64}$/.test(id) || !['approve', 'delete'].includes(action)) {
    throw new OrderError(400, 'invalid_request', 'طلب غلط');
  }
  await ctx.db.runTransaction(async (tx) => {
    const doc = await tx.get(`reviews/${id}`);
    if (!doc) {
      if (action === 'delete') return;
      throw new OrderError(404, 'not_found', 'التقييم مو موجود');
    }
    const review = doc.data;
    const approved = review.status === 'approved';
    if (action === 'approve' && approved) return;
    if (action === 'approve') tx.update(`reviews/${id}`, { status: 'approved', approvedAt: ctx.now });
    else tx.delete(`reviews/${id}`);
    const sign = action === 'approve' ? 1 : approved ? -1 : 0;
    if (!sign) return;
    const product = await tx.get(`products/${review.productId}`);
    if (!product) return;
    tx.update(`products/${review.productId}`, {
      ratingSum: Math.max(0, (Number(product.data.ratingSum) || 0) + sign * review.stars),
      ratingCount: Math.max(0, (Number(product.data.ratingCount) || 0) + sign),
    });
  });
  return { ok: true };
}
