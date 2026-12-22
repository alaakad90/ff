// أيام التسليم بتوقيت بغداد (UTC+3، ماكو توقيت صيفي)، حسب إعدادات المتجر (settings/schedule).

export const WEEK_DAYS = ['السبت', 'الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
export const MAX_DAYS_AHEAD = 60;
const DAY_MS = 24 * 60 * 60 * 1000;

/** تاريخ اليوم ببغداد: 2026-12-24 */
export function baghdadToday(now) {
  return new Date(now.getTime() + 3 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

/** يتأكد إن النص تاريخ حقيقي (2026-02-30 يرجع null)، ويرجعه كـ Date بمنتصف الليل UTC. */
export function parseDate(text) {
  if (typeof text !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(text)) return null;
  const date = new Date(`${text}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === text ? date : null;
}

export const addDays = (text, days) => new Date(parseDate(text).getTime() + days * DAY_MS).toISOString().slice(0, 10);

export const daysBetween = (from, to) => Math.round((parseDate(to) - parseDate(from)) / DAY_MS);

/** اسم اليوم: getUTCDay الأحد = 0، والقائمة تبدي من السبت. */
export const weekDayOf = (text) => WEEK_DAYS[(parseDate(text).getUTCDay() + 1) % 7];

/** leadDays: كم يوم يحتاج التجهيز. closedDays: أيام ما بيها تسليم. */
export function scheduleSettings(raw = {}) {
  const lead = Math.trunc(Number(raw?.leadDays ?? 1));
  const closed = Array.isArray(raw?.closedDays) ? raw.closedDays.filter((d) => WEEK_DAYS.includes(d)) : [];
  return {
    leadDays: Number.isFinite(lead) ? Math.min(30, Math.max(0, lead)) : 1,
    // كل الأيام مسدودة = غلطة بالإعدادات: نعتبرها كلها مفتوحة حتى ما يتوقف البيع.
    closedDays: closed.length >= WEEK_DAYS.length ? [] : closed,
  };
}

/** التاريخ مسموح للتسليم؟ */
export function canDeliverOn(text, settings, now) {
  if (!parseDate(text)) return false;
  const ahead = daysBetween(baghdadToday(now), text);
  return ahead >= settings.leadDays && ahead <= MAX_DAYS_AHEAD && !settings.closedDays.includes(weekDayOf(text));
}
