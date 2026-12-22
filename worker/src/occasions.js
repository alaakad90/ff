// تذكير المناسبات: الزبون يسجل عيد ميلاد أو زواج، والسيرفر يرسله إشعار قبلها بأيام.
// يشتغل من جدول Cloudflare (crons بـ wrangler.toml)، وكل مناسبة تتذكر مرة بالسنة.

import { sendPush } from './push.js';
import { addDays, baghdadToday, daysBetween } from './schedule.js';

// الخطة المجانية تسمح بـ 50 اتصال لكل تشغيل؛ كل مناسبة تحتاج اتصالين. الباقي بالساعة الجاية.
const BATCH = 20;

const dateOf = (year, month, day) => new Date(Date.UTC(year, month - 1, day)).toISOString().slice(0, 10);

/** موعد المناسبة الجاي: اليوم أو بعده. */
export function nextOccurrence(month, day, today) {
  const year = Number(today.slice(0, 4));
  const date = dateOf(year, month, day);
  return date >= today ? date : dateOf(year + 1, month, day);
}

export function occasionMessage(title, daysLeft) {
  const when = daysLeft <= 0 ? 'اليوم' : daysLeft === 1 ? 'باچر' : daysLeft === 2 ? 'بعد يومين' : `بعد ${daysLeft} ${daysLeft <= 10 ? 'أيام' : 'يوم'}`;
  return { title: `🎁 ${title} ${when}`, body: 'شوف هدايا لاكاسا واطلب من وكت، حتى توصل بموعدها.' };
}

export async function remindOccasions(ctx) {
  const today = baghdadToday(ctx.now);
  const due = await ctx.db.query('occasions', { where: [['remindOn', '<=', today]], limit: BATCH });
  let sent = 0;
  for (const { path, data } of due) {
    try {
      const [month, day, daysBefore] = [Number(data.month), Number(data.day), Number(data.daysBefore) || 0];
      const date = nextOccurrence(month, day, today);
      const daysLeft = daysBetween(today, date);
      // إذا المناسبة فاتت (الجدول توقف فترة)، ما نذكر هسه ونرجع لموعدها الجاي.
      const missed = daysLeft > daysBefore;
      const next = addDays(missed ? date : dateOf(Number(date.slice(0, 4)) + 1, month, day), -daysBefore);
      // نحدد السنة الجاية قبل الإرسال: إذا صار خطأ، الزبون ما يوصله نفس الإشعار كل ساعة.
      await ctx.db.apply('update', path, { remindOn: next });
      if (missed || !data.pushToken) continue;
      const result = await sendPush({
        projectId: ctx.projectId, token: ctx.token, deviceToken: data.pushToken,
        ...occasionMessage(data.title, daysLeft), fetchImpl: ctx.fetchImpl,
      });
      if (result === 'sent') sent++;
    } catch (error) {
      console.error('occasion reminder failed', path, error);
    }
  }
  return sent;
}
