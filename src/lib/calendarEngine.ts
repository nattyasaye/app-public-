// Ported directly from flutter_app/lib/core/date/calendar_engine.dart & calendar_metadata.dart
// Anchors Meskerem 1, 1 E.C. to JDN 1724221 and uses Ethiopia UTC+3 civil time convention.

export type CalendarSystem = 'ethiopian' | 'gregorian';

export const ETHIOPIAN_EPOCH_JDN = 1724221;
export const ETHIOPIA_UTC_OFFSET_MS = 3 * 60 * 60 * 1000;

export const ETHIOPIAN_AMHARIC_MONTHS = [
  'መስከረም',
  'ጥቅምት',
  'ኅዳር',
  'ታኅሣሥ',
  'ጥር',
  'የካቲት',
  'መጋቢት',
  'ሚያዝያ',
  'ግንቦት',
  'ሰኔ',
  'ሐምሌ',
  'ነሐሴ',
  'ጳጉሜ',
] as const;

export const ETHIOPIAN_ENGLISH_MONTHS = [
  'Meskerem',
  'Tikimt',
  'Hidar',
  'Tahsas',
  'Tir',
  'Yekatit',
  'Megabit',
  'Miyazya',
  'Ginbot',
  'Sene',
  'Hamle',
  'Nehase',
  'Pagume',
] as const;

export const GREGORIAN_SHORT_MONTHS = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
] as const;

export const GREGORIAN_FULL_MONTHS = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
] as const;

export const WEEKDAY_ENGLISH_NAMES = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
] as const;

export const WEEKDAY_SHORT_NAMES = [
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
] as const;

export const WEEKDAY_AMHARIC_NAMES = [
  'ሰኞ', 'ማክሰኞ', 'ረቡዕ', 'ሐሙስ', 'ዓርብ', 'ቅዳሜ', 'እሑድ',
] as const;

function positiveMod(value: number, divisor: number): number {
  const rem = value % divisor;
  return rem < 0 ? rem + divisor : rem;
}

function floorDiv(a: number, b: number): number {
  return Math.floor(a / b);
}

export function isGregorianLeapYear(year: number): boolean {
  if (year % 400 === 0) return true;
  if (year % 100 === 0) return false;
  return year % 4 === 0;
}

export function isEthiopianLeapYear(year: number): boolean {
  return positiveMod(year, 4) === 3;
}

export function daysInGregorianMonth(year: number, month: number): number {
  if (month === 2) return isGregorianLeapYear(year) ? 29 : 28;
  if (month === 4 || month === 6 || month === 9 || month === 11) return 30;
  return 31;
}

export function daysInEthiopianMonth(year: number, month: number): number {
  if (month === 13) return isEthiopianLeapYear(year) ? 6 : 5;
  return 30;
}

export function gregorianToJdn(year: number, month: number, day: number): number {
  const a = Math.trunc((14 - month) / 12);
  const y = year + 4800 - a;
  const m = month + 12 * a - 3;
  return (
    day +
    Math.trunc((153 * m + 2) / 5) +
    365 * y +
    Math.trunc(y / 4) -
    Math.trunc(y / 100) +
    Math.trunc(y / 400) -
    32045
  );
}

export function jdnToGregorian(jdn: number): { year: number; month: number; day: number } {
  const a = jdn + 32044;
  const b = floorDiv(4 * a + 3, 146097);
  const c = a - floorDiv(146097 * b, 4);
  const d = floorDiv(4 * c + 3, 1461);
  const e = c - floorDiv(1461 * d, 4);
  const m = floorDiv(5 * e + 2, 153);

  const day = e - floorDiv(153 * m + 2, 5) + 1;
  const month = m + 3 - 12 * floorDiv(m, 10);
  const year = 100 * b + d - 4800 + floorDiv(m, 10);
  return { year, month, day };
}

export function ethiopianToJdn(year: number, month: number, day: number): number {
  const y0 = year - 1;
  const leapDays = floorDiv(y0 + 1, 4);
  return ETHIOPIAN_EPOCH_JDN + 365 * y0 + leapDays + (month - 1) * 30 + (day - 1);
}

export function jdnToEthiopian(jdn: number): { year: number; month: number; day: number } {
  const days = jdn - ETHIOPIAN_EPOCH_JDN;
  let y0 = floorDiv(4 * days, 1461);

  while (days < 365 * y0 + floorDiv(y0 + 1, 4)) {
    y0 -= 1;
  }
  while (days >= 365 * (y0 + 1) + floorDiv(y0 + 2, 4)) {
    y0 += 1;
  }

  const year = y0 + 1;
  const dayOfYear = days - (365 * y0 + floorDiv(y0 + 1, 4));
  let month = Math.trunc(dayOfYear / 30) + 1;
  const day = (dayOfYear % 30) + 1;
  if (month > 13) month = 13;
  return { year, month, day };
}

/** ISO-8601 weekday: 1 = Monday .. 7 = Sunday */
export function weekdayFromJdn(jdn: number): number {
  return positiveMod(jdn, 7) + 1;
}

export function formatIsoDate(year: number, month: number, day: number): string {
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

export function parseIsoDate(iso: string): { year: number; month: number; day: number } {
  const [y, m, d] = iso.split('-').map(Number);
  return { year: y, month: m, day: d };
}

export function getTodayEthiopiaIso(): string {
  const nowUtcPlus3 = new Date(Date.now() + ETHIOPIA_UTC_OFFSET_MS);
  return formatIsoDate(
    nowUtcPlus3.getUTCFullYear(),
    nowUtcPlus3.getUTCMonth() + 1,
    nowUtcPlus3.getUTCDate()
  );
}

export function isoToJdn(iso: string): number {
  const { year, month, day } = parseIsoDate(iso);
  return gregorianToJdn(year, month, day);
}

export function jdnToIso(jdn: number): string {
  const { year, month, day } = jdnToGregorian(jdn);
  return formatIsoDate(year, month, day);
}

export function addDaysIso(iso: string, days: number): string {
  return jdnToIso(isoToJdn(iso) + days);
}

export function getDualDateInfo(iso: string) {
  const jdn = isoToJdn(iso);
  const greg = jdnToGregorian(jdn);
  const eth = jdnToEthiopian(jdn);
  const weekday = weekdayFromJdn(jdn);

  return {
    iso,
    jdn,
    weekday,
    weekdayEnglish: WEEKDAY_ENGLISH_NAMES[weekday - 1],
    weekdayShort: WEEKDAY_SHORT_NAMES[weekday - 1],
    weekdayAmharic: WEEKDAY_AMHARIC_NAMES[weekday - 1],
    gregorian: {
      ...greg,
      monthShort: GREGORIAN_SHORT_MONTHS[greg.month - 1],
      monthFull: GREGORIAN_FULL_MONTHS[greg.month - 1],
      formatted: `${GREGORIAN_SHORT_MONTHS[greg.month - 1]} ${greg.day}, ${greg.year}`,
      formattedLong: `${GREGORIAN_FULL_MONTHS[greg.month - 1]} ${greg.day}, ${greg.year}`,
    },
    ethiopian: {
      ...eth,
      monthEnglish: ETHIOPIAN_ENGLISH_MONTHS[eth.month - 1],
      monthAmharic: ETHIOPIAN_AMHARIC_MONTHS[eth.month - 1],
      formattedEnglish: `${ETHIOPIAN_ENGLISH_MONTHS[eth.month - 1]} ${eth.day}, ${eth.year} E.C.`,
      formattedAmharic: `${ETHIOPIAN_AMHARIC_MONTHS[eth.month - 1]} ${eth.day}, ${eth.year} ዓ.ም.`,
    },
  };
}
