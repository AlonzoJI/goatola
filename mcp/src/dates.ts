import * as z from "zod";

/** A calendar day on this Mac. */
export const day = z.string().refine((text) => startOf(text) !== undefined, {
  error: "Use a real date written like 2026-12-21.",
});

/** Midnight at the start of a day, or some days after it, as the library writes times. */
export function startOf(text: string, daysLater = 0): string | undefined {
  const parts = /^(\d{4})-(\d{2})-(\d{2})$/.exec(text)?.slice(1).map(Number);
  if (!parts) return undefined;
  const [year = 0, month = 0, date = 0] = parts;
  const midnight = new Date(year, month - 1, date);
  const isReal = midnight.getFullYear() === year && midnight.getMonth() === month - 1 && midnight.getDate() === date;
  return isReal ? new Date(year, month - 1, date + daysLater).toISOString() : undefined;
}

export function localTime(utc: string): string {
  return new Intl.DateTimeFormat("en-US", {
    weekday: "long", year: "numeric", month: "long", day: "numeric",
    hour: "numeric", minute: "2-digit", timeZoneName: "short",
  }).format(new Date(utc));
}
