import { DateTime, DurationLike } from "luxon";

export type Recurrence = "none" | "daily" | "weekly" | "monthly";

const DAY_MS = 86_400_000;

/** Accepts an IANA zone ("Asia/Karachi") or a fixed offset ("UTC+05:00"); falls back to UTC. */
export function safeZone(timeZone: string | undefined): string {
  const z = timeZone || "UTC";
  return DateTime.now().setZone(z).isValid ? z : "UTC";
}

/**
 * First occurrence strictly after `after` (and after `now`), in the sender's time zone,
 * keeping the anchor's wall-clock time.
 * - daily / monthly / weekly without weekdays: whole steps from `anchor` (no drift
 *   across daylight saving; a monthly message on the 31st stays at month end).
 * - weekly with `weekdays` (ISO 1 = Monday ... 7 = Sunday): the next selected weekday.
 */
export function nextOccurrence(
  anchor: Date,
  rule: Recurrence,
  timeZone: string,
  after: Date,
  now: Date = new Date(),
  weekdays: number[] = [],
): Date | null {
  if (rule === "none") return null;
  const zone = safeZone(timeZone);
  const start = DateTime.fromJSDate(anchor, { zone });
  const floor = Math.max(after.getTime(), now.getTime());

  const days = new Set(weekdays.filter((d) => d >= 1 && d <= 7));
  if (rule === "weekly" && days.size > 0) {
    const base = DateTime.fromMillis(floor, { zone }).startOf("day");
    for (let d = 0; d <= 8; d++) {
      const c = base.plus({ days: d }).set({
        hour: start.hour,
        minute: start.minute,
        second: start.second,
        millisecond: 0,
      });
      if (days.has(c.weekday) && c.toMillis() > floor) return c.toJSDate();
    }
    return null;
  }

  const step = (n: number): DurationLike =>
    rule === "daily" ? { days: n } : rule === "weekly" ? { weeks: n } : { months: n };
  const approxDays = rule === "daily" ? 1 : rule === "weekly" ? 7 : 28;
  const at = (n: number) => start.plus(step(n)).toMillis();

  let n = Math.max(1, Math.floor((floor - start.toMillis()) / (approxDays * DAY_MS)));
  while (n > 1 && at(n - 1) > floor) n -= 1;
  while (at(n) <= floor) n += 1;
  return start.plus(step(n)).toJSDate();
}
