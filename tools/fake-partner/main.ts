/** A partner on the command line. `node main.ts` prints how to use it. */

import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { ApiError } from "./api.ts";
import { randomBytes, toBase64url } from "./crypto.ts";
import { Partner, PairingError, type EventType, type News, type Profile } from "./partner.ts";
import { MOODS, STATES, TOUCH, alert, arrive, beat, doodle, heartRate, loudness, silence, type Mood, type Slot } from "./samples.ts";
import { selftest } from "./selftest.ts";
import { checkVectors } from "./vectors.ts";

const HELP = `假裝是另一半的測試工具。所有內容都是編出來的，並照 docs/protocol.md 加密。

用法（在 tools/fake-partner 裡）：node main.ts <指令> [選項]

配對
  create [--replace]            建立一對，印出邀請連結並等對方加入；
                                --replace 是邀請對方的新手機（對方沒有鑰匙圈備份時）
  join "<連結>"                 用連結加入，連結要用引號包起來
  unpair                        解除配對，刪除伺服器上的全部資料

傳送
  touch [--pattern 0,180,900] [--re <事件 id>]
  mood [心情] [文字]            ${Object.keys(MOODS).join("、")}
  health                        今天的健康數字與 7 天趨勢
  heart [--bpm 72] [--seconds 60] [--session <id>]
                                即時心率，每 5 秒一筆；--session 是加入對方開的通道
  send <doodle|voice|beat|arrive|alert>
                                voice 預設是無聲的，可用 --file 錄音.m4a --ms 5300 換成真的錄音
  state [欄位...]               預設全部：${Object.keys(STATES).join("、")}
                                可用 --name、--tz、--lat、--lon 指定內容

接收
  listen [--seconds 60] [--reply]
                                印出解密後的事件與狀態；--reply 會自動回碰

檢查
  vectors                       用 docs/test-vectors/v1.json 檢查加密
  selftest                      一次扮演兩個人跑完整流程，失敗時結束碼是 1

選項
  --server <網址>               預設 http://localhost:8787，或環境變數 COUPLE_SERVER
  --signup-code <碼>            預設 local-dev，或環境變數 SIGNUP_CODE（正式的碼請用環境變數）
  --profile <名稱>              一個人一個名稱，預設 default，存在 .local/`;

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    server: { type: "string", default: process.env.COUPLE_SERVER ?? "http://localhost:8787" },
    "signup-code": { type: "string", default: process.env.SIGNUP_CODE ?? "local-dev" },
    profile: { type: "string", default: "default" },
    replace: { type: "boolean", default: false },
    pattern: { type: "string", default: TOUCH.join(",") },
    re: { type: "string" },
    bpm: { type: "string", default: "72" },
    seconds: { type: "string" },
    session: { type: "string" },
    file: { type: "string" },
    ms: { type: "string" },
    name: { type: "string", default: "小滿" },
    tz: { type: "string", default: "Asia/Taipei" },
    lat: { type: "string", default: "0" },
    lon: { type: "string", default: "0" },
    reply: { type: "boolean", default: false },
    help: { type: "boolean", short: "h", default: false },
  },
});
const [command, ...args] = positionals;

/** A mistake in how the program was called. */
class UsageError extends Error {}

function numberOf(name: string, value: string): number {
  const number = Number(value);
  if (value.trim() === "" || !Number.isFinite(number)) throw new UsageError(`${name} 要是數字`);
  return number;
}

function oneOf<T extends string>(name: string, value: string | undefined, known: Record<T, unknown>): T {
  if (value === undefined || !Object.hasOwn(known, value)) throw new UsageError(`${name} 要是其中一個：${Object.keys(known).join("、")}`);
  return value as T;
}

// --- what is kept between two runs ----------------------------------------------------------------------------------

if (!/^[\w-]+$/.test(options.profile)) {
  console.error("--profile 只能用英文字母、數字、- 和 _");
  process.exit(1);
}
const folder = fileURLToPath(new URL(".local", import.meta.url));
const file = `${folder}/${options.profile}.json`;

function load(): Profile | undefined {
  try {
    return JSON.parse(readFileSync(file, "utf8"));
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return undefined;
    throw error;
  }
}

function save(profile: Profile): void {
  mkdirSync(folder, { recursive: true });
  writeFileSync(file, JSON.stringify(profile, null, 2), { mode: 0o600 });
}

function forget(): void {
  rmSync(file, { force: true });
}

function requireUnused(): void {
  if (load()) throw new UsageError(`「${options.profile}」已經配對了。先執行 unpair，或用 --profile 換一個名稱。`);
}

/** The partner this profile stands for. Only what has changed is written, because another command may run as well. */
function paired(): Partner {
  const profile = load();
  if (!profile) throw new UsageError(`「${options.profile}」還沒有配對。先執行 create 或 join。`);
  const partner = new Partner(profile);
  partner.onChange = (changes) => save({ ...(load() ?? profile), ...changes });
  return partner;
}

// --- output ---------------------------------------------------------------------------------------------------------

const say = (text: string) => console.log(`${new Date().toLocaleTimeString("zh-TW", { hour12: false })}  ${text}`);
const contentOf = (content: unknown) => (content === undefined ? "無法解密" : JSON.stringify(content));

/** Aborts on Ctrl+C or after `--seconds`, whichever comes first. */
function untilStopped(seconds?: string): AbortSignal {
  const stop = new AbortController();
  process.once("SIGINT", () => stop.abort());
  if (seconds !== undefined) setTimeout(() => stop.abort(), numberOf("--seconds", seconds) * 1000).unref();
  return stop.signal;
}

const pause = (ms: number, signal: AbortSignal) =>
  new Promise<void>((resolve) => {
    if (signal.aborted) return resolve();
    const timer = setTimeout(resolve, ms);
    signal.addEventListener("abort", () => (clearTimeout(timer), resolve()), { once: true });
  });

// --- commands -------------------------------------------------------------------------------------------------------

async function create(): Promise<void> {
  const { server, replace } = options;
  if (!replace) requireUnused();
  const partner = replace ? paired() : await Partner.createCouple(server, options["signup-code"]);
  const signal = untilStopped();
  try {
    const { link, expiresAt, finish } = await partner.invite({ replace });
    console.log(`邀請連結（${new Date(expiresAt).toLocaleTimeString("zh-TW", { hour12: false })} 前有效，只能用一次）：\n\n${link}\n\n等待對方加入……`);
    const code = await finish(signal);
    save(partner.profile);
    say(`配對完成。確認碼 ${code}，兩邊要一樣。`);
  } catch (error) {
    // Nobody will ever join this couple, so nothing of it should stay on the server.
    if (!replace) await partner.unpair().catch(() => {});
    if (!signal.aborted) throw error;
    say("已取消。");
  }
}

async function join(): Promise<void> {
  requireUnused();
  const link = args[0];
  if (!link) throw new UsageError("要給邀請連結，並用引號包起來");
  const signal = untilStopped();
  say("已送出，等待對方確認……");
  const { partner, code } = await Partner.join(options.server, link, signal);
  save(partner.profile);
  say(`配對完成。確認碼 ${code}，兩邊要一樣。`);
}

async function unpair(): Promise<void> {
  const partner = paired();
  try {
    await partner.unpair();
    say("已解除配對，伺服器上的資料全部刪除。");
  } catch (error) {
    if (!(error instanceof ApiError && (error.status === 401 || error.status === 410))) throw error;
    say("伺服器上已經沒有這一對。");
  }
  forget();
}

async function send(type: EventType, body: object): Promise<void> {
  const { id, seq } = await paired().send(type, body);
  say(`已送出 ${type} #${seq}（${id}）`);
}

async function touch(): Promise<void> {
  // Not checked against the protocol on purpose: the app has to cope with whatever arrives.
  const p = options.pattern.split(",").map((ms) => numberOf("--pattern", ms));
  await send("touch", { p, ...(options.re ? { re: options.re } : {}) });
}

async function mood(): Promise<void> {
  const m = oneOf<Mood>("心情", args[0] ?? "calm", MOODS);
  const text = args.slice(1).join(" ");
  if ([...text].length > 60) throw new UsageError("文字最多 60 個字");
  await send("mood", { m, ...(text ? { t: text } : {}) });
  await putStates(["mood"], m);
}

async function sendSample(): Promise<void> {
  const samples: Record<string, () => object | Promise<object>> = { doodle, voice, beat: () => beat(numberOf("--bpm", options.bpm)), arrive, alert: () => alert(Date.now()) };
  const type = oneOf("類型", args[0], samples);
  await send(type as EventType, await samples[type]!());
}

async function voice(): Promise<object> {
  if (options.file && !options.ms) throw new UsageError("--file 要和 --ms（錄音長度，毫秒）一起給");
  const ms = numberOf("--ms", options.ms ?? "5300");
  const recording = options.file ? new Uint8Array(readFileSync(options.file)) : silence(ms);
  // The outline is made up as well: measuring the loudness would mean decoding the recording.
  return { blob: await paired().putBlob(recording), ms, w: loudness(ms) };
}

async function putStates(slots: Slot[], mood: Mood = "calm"): Promise<void> {
  const partner = paired();
  const { name, tz } = options;
  const [lat, lon] = [numberOf("--lat", options.lat), numberOf("--lon", options.lon)];
  for (const slot of slots) {
    const content = STATES[slot]({ now: Date.now(), name, tz, lat, lon, mood });
    await partner.putState(slot, content);
    say(`已更新 ${slot} ${JSON.stringify(content)}`);
  }
}

async function heart(): Promise<void> {
  const partner = paired();
  const rates = heartRate(numberOf("--bpm", options.bpm));
  const session = options.session ?? toBase64url(randomBytes(16));
  if (!options.session) await partner.send("live", { s: session, k: "heart" });
  say(`即時通道 ${session}，按 Ctrl+C 結束`);
  const channel = partner.liveChannel(session);
  const signal = untilStopped(options.seconds ?? "60");
  const reading = (async () => {
    while (!signal.aborted) for (const item of await channel.read(20, signal)) say(`對方 ${contentOf(item)}`);
  })().catch((error) => {
    if (!signal.aborted) throw error;
  });
  const sending = (async () => {
    while (!signal.aborted) {
      const bpm = rates.next().value;
      await channel.post({ k: "hr", bpm, at: Date.now() });
      say(`送出 ${bpm}`);
      await pause(5000, signal);
    }
    await channel.post({ k: "bye" });
  })();
  await Promise.all([reading, sending]);
}

async function listen(): Promise<void> {
  const partner = paired();
  const { member } = partner.profile;
  /** Which events are ours, to tell the two directions of receipts apart. */
  const own = new Set<string>();

  const show = async ({ events, receipts, states }: News): Promise<void> => {
    for (const event of events) {
      if (event.sender === member) {
        own.add(event.id);
        continue;
      }
      const { type, body } = event.content ?? {};
      say(`收到 ${type ?? "事件"} #${event.seq} ${contentOf(body)}（${event.id}）`);
      if (type === "voice") {
        const recording = await partner.getBlob(body.blob, event).then(
          ({ byteLength }) => `解密成功，${byteLength} 位元組`,
          () => "拿不到或解不開",
        );
        say(`  錄音：${recording}`);
      }
      if (type === "live") say(`  加入：node main.ts heart --session ${body.s}`);
      // A reply does not get a reply, otherwise two of these programs would never stop.
      if (options.reply && type === "touch" && !body.re) {
        const { id } = await partner.send("touch", { p: body.p, re: event.id });
        own.add(id);
        say("  已回碰");
      }
    }
    for (const { eventId, device } of receipts) {
      if (own.has(eventId)) say(`對方的${device === "watch" ? "手錶" : "手機"}收到了 ${eventId}`);
    }
    for (const { sender, slot, deleted, content } of states) {
      if (sender !== member) say(deleted ? `對方刪除了 ${slot}` : `對方更新了 ${slot} ${contentOf(content)}`);
    }
  };

  say("等待中，按 Ctrl+C 結束");
  await partner.listen(show, untilStopped(options.seconds));
}

const COMMANDS: Record<string, () => Promise<void>> = {
  create,
  join,
  unpair,
  touch,
  mood,
  health: () => putStates(["health", "trend"]),
  heart,
  send: sendSample,
  state: () => putStates(args.length > 0 ? args.map((slot) => oneOf<Slot>("欄位", slot, STATES)) : (Object.keys(STATES) as Slot[])),
  listen,
  vectors: async () => console.log(`加密結果與測試向量一致，比對 ${await checkVectors()} 個值`),
  selftest: async () => {
    if (!(await selftest(options.server, options["signup-code"]))) process.exitCode = 1;
  },
};

/** What the table in section 5 asks a client to do about an error. */
function explain(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.status === 410) {
      forget();
      return "已經解除配對，本機資料已清除。";
    }
    if (error.status === 401) return `憑證失效，需要重新配對。本機資料在 ${file}，用 unpair 清除。`;
    return `伺服器拒絕了：${error.message}`;
  }
  if (error instanceof UsageError || error instanceof PairingError) return error.message;
  if (error instanceof TypeError && error.message === "fetch failed") return `連不到伺服器 ${options.server}`;
  return error instanceof Error ? error.message : String(error);
}

const run = command === undefined ? undefined : COMMANDS[command];
if (options.help || !run) {
  console.log(HELP);
  if (command !== undefined && !options.help) process.exitCode = 1;
} else {
  await run().catch((error: unknown) => {
    console.error(explain(error));
    process.exitCode = 1;
  });
}
