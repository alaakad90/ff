// تذكير المناسبات: الزبون يسجل عيد ميلاد أو زواج، والسيرفر يرسله إشعار قبلها بأيام.
// يشتغل من جدول Cloudflare (crons بـ wrangler.toml)، وكل مناسبة تتذكر مرة بالسنة.

import { sendPush } from './push.js';
import { addDays, baghdadToday, daysBetween, parseDate } from './schedule.js';

// الخطة المجانية تسمح بـ 50 اتصال لكل تشغيل؛ كل مناسبة تحتاج اتصالين. الباقي بالساعة الجاية.
const BATCH = 20;

/** تذكير السنة الجاية بعد [remindOn]. */
export function nextRemindOn({ remindOn, daysBefore, month, day }) {
  const year = parseDate(addDays(remindOn, daysBefore)).getUTCFullYear() + 1;
  return addDays(new Date(Date.UTC(year, month - 1, day)).toISOString().slice(0, 10), -daysBefore);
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
      const occasion = {
        remindOn: data.remindOn, daysBefore: Number(data.daysBefore) || 0, month: Number(data.month), day: Number(data.day),
      };
      const daysLeft = daysBetween(today, addDays(occasion.remindOn, occasion.daysBefore));
      let next = nextRemindOn(occasion);
      while (next <= today) next = nextRemindOn({ ...occasion, remindOn: next });
      // نحدد السنة الجاية قبل الإرسال: إذا صار خطأ، الزبون ما يوصله نفس الإشعار كل ساعة.
      await ctx.db.apply('update', path, { remindOn: next });
      if (daysLeft < 0 || !data.pushToken) continue;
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
