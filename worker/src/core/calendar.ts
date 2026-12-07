const LOCAL_DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;

enum DatePartType {
  Year = "year",
  Month = "month",
  Day = "day",
}

function parseLocalDateParts(localDate: string): { year: number; month: number; day: number } {
  const match = LOCAL_DATE_PATTERN.exec(localDate);
  if (!match) {
    throw new Error(`Invalid local date format (expected YYYY-MM-DD): ${localDate}`);
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  return { year, month, day };
}

function formatUtcDate(date: Date): string {
  const year = String(date.getUTCFullYear()).padStart(4, "0");
  const month = String(date.getUTCMonth() + 1).padStart(2, "0");
  const day = String(date.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export type LocalDateFormatter = (timestampMs: number) => string;

export function createLocalDateFormatter(timeZone: string): LocalDateFormatter {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });

  return (timestampMs: number): string => {
    if (!Number.isFinite(timestampMs)) {
      throw new Error(`Invalid timestamp: ${String(timestampMs)}`);
    }

    const parts = formatter.formatToParts(new Date(timestampMs));
    const year = parts.find((p) => p.type === DatePartType.Year)?.value;
    const month = parts.find((p) => p.type === DatePartType.Month)?.value;
    const day = parts.find((p) => p.type === DatePartType.Day)?.value;

    if (!year || !month || !day) {
      throw new Error(`Failed to resolve local date in timezone ${timeZone}`);
    }
    return `${year}-${month}-${day}`;
  };
}

export function formatLocalDate(timestampMs: number, timeZone: string): string {
  return createLocalDateFormatter(timeZone)(timestampMs);
}

export function addDaysToLocalDate(localDate: string, deltaDays: number): string {
  const { year, month, day } = parseLocalDateParts(localDate);
  const shifted = new Date(Date.UTC(year, month - 1, day + deltaDays));
  return formatUtcDate(shifted);
}

export function getMondayOfWeek(localDate: string): string {
  const { year, month, day } = parseLocalDateParts(localDate);
  const utcDay = new Date(Date.UTC(year, month - 1, day)).getUTCDay();
  const daysSinceMonday = (utcDay + 6) % 7;
  return addDaysToLocalDate(localDate, -daysSinceMonday);
}
