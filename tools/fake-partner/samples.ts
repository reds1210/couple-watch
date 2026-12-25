/** Made-up content for everything the app can show (sections 7 to 9). Nothing here comes from a real person. */

import type { Bytes } from "./crypto.ts";

export const MOODS = {
  calm: "平靜",
  happy: "開心",
  miss: "想你",
  excited: "興奮",
  relaxed: "放鬆",
  focused: "專心",
  tired: "累了",
  nervous: "緊張",
  sad: "難過",
  annoyed: "煩躁",
  angry: "生氣",
  unwell: "不適",
} as const;
export type Mood = keyof typeof MOODS;

export const TOUCH = [0, 180, 900];

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

/** A number around `center`, so that two uploads do not look alike. */
function near(center: number, spread: number, digits = 0): number {
  // Adding zero turns -0 into 0. JSON does not know the difference, but a comparison does.
  return Number((center + (Math.random() * 2 - 1) * spread).toFixed(digits)) + 0;
}

const sum = (numbers: number[]): number => numbers.reduce((total, number) => total + number, 0);

/** Date and time of day where `tz` is. */
function local(time: number, tz: string): { date: string; hour: number; minute: number } {
  const format = new Intl.DateTimeFormat("en", {
    timeZone: tz,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  });
  const part = Object.fromEntries(format.formatToParts(time).map(({ type, value }) => [type, value]));
  return { date: `${part.year}-${part.month}-${part.day}`, hour: Number(part.hour), minute: Number(part.minute) };
}

// --- numbers --------------------------------------------------------------------------------------------------------

type Stage = "c" | "d" | "r" | "w";

/** One night, in order: c core, d deep, r REM, w awake. */
const NIGHT: [Stage, number][] = [
  ["c", 24], ["d", 31], ["c", 22], ["r", 14], ["w", 2],
  ["c", 40], ["d", 21], ["c", 28], ["r", 22],
  ["c", 42], ["d", 12], ["c", 18], ["w", 3], ["c", 10], ["r", 30],
  ["c", 46], ["r", 32], ["w", 5], ["c", 28], ["r", 12],
];
const FELL_ASLEEP_BEFORE_MIDNIGHT = 22 * MINUTE;

/** Steps in each hour of a whole day. */
const DAY_OF_STEPS = [0, 0, 0, 0, 0, 0, 0, 420, 1180, 640, 210, 330, 890, 460, 150, 240, 310, 980, 1240, 520, 380, 160, 40, 0];

function sleep(now: number, tz: string) {
  const minutes = (stage: Stage) => sum(NIGHT.filter(([kind]) => kind === stage).map(([, length]) => length));
  const { hour, minute } = local(now, tz);
  const midnight = Math.floor(now / MINUTE) * MINUTE - hour * HOUR - minute * MINUTE;
  let start = midnight - FELL_ASLEEP_BEFORE_MIDNIGHT;
  const length = sum(NIGHT.map(([, minutes]) => minutes)) * MINUTE;
  if (start + length > now) start -= DAY; // This night is not over yet, so the last complete one counts.
  return { start, end: start + length, core: minutes("c"), deep: minutes("d"), rem: minutes("r"), awake: minutes("w"), st: NIGHT };
}

/** The slots `health` and `trend`. They belong together: the last day of the trend is today. */
export function healthAndTrend(now: number, tz: string): { health: object; trend: object } {
  const { date, hour, minute } = local(now, tz);
  const steps = DAY_OF_STEPS.map((count, h) => (h < hour ? count : h === hour ? Math.round((count * minute) / 60) : 0));
  const total = sum(steps);
  const night = sleep(now, tz);
  const today = { rhr: near(58, 2), hrv: near(48, 5), spo2: near(97, 1), resp: near(14.5, 0.6, 1), temp: near(0.2, 0.2, 1) };

  const health = {
    v: 1,
    hr: { v: near(74, 6), at: now - 3 * MINUTE },
    rhr: { v: today.rhr, at: now - 2 * HOUR },
    hrv: { v: today.hrv, k: "rmssd", at: night.end },
    spo2: { v: today.spo2, at: night.end - 40 * MINUTE },
    resp: { v: today.resp, at: night.end },
    temp: { v: today.temp, at: night.end },
    sleep: night,
    steps: { v: total, at: now },
    hours: { d: date, steps, at: now },
    rings: {
      move: [Math.round(total * 0.055), 500],
      ex: [Math.min(Math.round(total / 230), 60), 30],
      stand: [Math.min(Math.max(hour - 6, 0), 12), 12],
      at: now,
    },
    noise: { v: near(61, 6), at: now - 10 * MINUTE },
    light: { v: near(34, 8), at: now - HOUR },
  };

  const days = [6, 5, 4, 3, 2, 1].map((ago) => {
    const day = { d: local(now - ago * DAY, tz).date, hr: near(74, 4), steps: near(7400, 2300) };
    // One night the watch was charging: what it could not measure is left out.
    if (ago === 4) return day;
    return {
      ...day,
      sleep: near(425, 45),
      rhr: near(58, 2),
      hrv: near(47, 6),
      spo2: near(97, 1),
      resp: near(14.5, 0.6, 1),
      temp: near(0.1, 0.3, 1),
    };
  });
  days.push({ d: date, hr: near(74, 3), sleep: night.core + night.deep + night.rem, steps: total, ...today });
  return { health, trend: { v: 1, days } };
}

/** A heart rate that wanders around `target` the way real ones do: every value depends on the one before. */
export function* heartRate(target: number): Generator<number, never> {
  let drift = 0;
  for (;;) {
    drift = drift * 0.85 + near(0, 1.5, 3) + near(0, 1.5, 3);
    yield Math.round(target + drift);
  }
}

// --- the other states -----------------------------------------------------------------------------------------------

export interface StateOptions {
  now: number;
  name: string;
  tz: string;
  lat: number;
  lon: number;
  mood: Mood;
}

export const STATES = {
  profile: ({ name, tz }: StateOptions) => ({ v: 1, name, tz, quiet: ["23:00", "07:30"] }),
  health: ({ now, tz }: StateOptions) => healthAndTrend(now, tz).health,
  trend: ({ now, tz }: StateOptions) => healthAndTrend(now, tz).trend,
  location: ({ now, lat, lon }: StateOptions) => ({ v: 1, lat, lon, acc: near(12, 6), at: now }),
  mood: ({ now, mood }: StateOptions) => ({ v: 1, m: mood, at: now }),
  cycle: ({ now, tz }: StateOptions) => {
    const date = (days: number) => local(now + days * DAY, tz).date;
    const last = [-65, -37, -9].map((start) => ({ start: date(start), end: date(start + 4) }));
    return { v: 1, last, next: { start: date(-9 + 28), range: 3 } };
  },
  shared: () => ({
    v: 1,
    since: "2024-05-20",
    dates: [{ id: "00000000-0000-4000-8000-000000000001", name: "紀念日", date: "2024-05-20", yearly: true }],
  }),
} satisfies Record<string, (options: StateOptions) => object>;
export type Slot = keyof typeof STATES;

// --- events ---------------------------------------------------------------------------------------------------------

/** Three strokes, one in each colour: a red heart, a blue wave and a cream line below. */
export function doodle(): object {
  let t = 0;
  const stroke = (c: 0 | 1 | 2, w: number, points: number, at: (part: number) => [number, number]) => {
    const p: number[] = [];
    for (let i = 0; i <= points; i++) {
      const [x, y] = at(i / points);
      p.push(Math.round(x), Math.round(y), t);
      t += 25;
    }
    t += 300; // lifting the finger
    return { c, w, p };
  };
  const heart = stroke(1, 10, 60, (part) => {
    const angle = part * 2 * Math.PI;
    const x = 16 * Math.sin(angle) ** 3;
    const y = 13 * Math.cos(angle) - 5 * Math.cos(2 * angle) - 2 * Math.cos(3 * angle) - Math.cos(4 * angle);
    return [500 + 18 * x, 400 - 18 * y];
  });
  const wave = stroke(2, 6, 40, (part) => [200 + 600 * part, 790 + 35 * Math.sin(part * 6 * Math.PI)]);
  const line = stroke(0, 6, 12, (part) => [300 + 400 * part, 890]);
  return { ar: 838, s: [heart, wave, line] };
}

const SAMPLE_RATE = 24_000;
const SAMPLES_PER_FRAME = 1024;

/**
 * A silent recording: AAC-LC, mono, in ADTS frames. Encoding real sound would take a library, so pass a file to hear
 * something. Each frame holds one channel without any spectral data, followed by the end marker.
 */
export function silence(ms: number): Bytes {
  const content = [0x00, 0x00, 0x00, 0x07];
  const length = 7 + content.length;
  // Sync word, MPEG-4 without checksum | LC, 24 kHz | one channel, length | length | length, variable bit rate | one block
  const frame = [0xff, 0xf1, 0x58, 0x40 | (length >> 11), (length >> 3) & 0xff, ((length & 7) << 5) | 0x1f, 0xfc, ...content];
  const frames = Math.ceil((ms * SAMPLE_RATE) / 1000 / SAMPLES_PER_FRAME);
  return new Uint8Array(Array.from({ length: frames }, () => frame).flat());
}

/** The loudness of somebody talking: syllables, words, and pauses between them. */
export function loudness(ms: number): number[] {
  const count = Math.min(Math.ceil(ms / 100), 60);
  return Array.from({ length: count }, (_, i) => {
    const pause = i % 13 > 10;
    const fade = Math.min(1, (i + 1) / 3, (count - i) / 3);
    return pause ? near(5, 4) : Math.round(fade * near(48 + 30 * Math.sin(i * 1.9), 14));
  });
}

export function beat(target: number): object {
  const values = heartRate(target);
  return { bpm: Array.from({ length: 20 }, () => values.next().value), step: 1000 };
}

export const arrive = () => ({ place: "home", name: "家" });

export const alert = (now: number) => ({ k: "hr.high", v: 132, at: now });
