/** A partner on the command line. `node main.ts` prints how to use it. */

import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { ApiError, isRefusal } from "./api.ts";
import { parseLink, randomBytes, toBase64url } from "./crypto.ts";
import { Partner, PairingError, type EventType, type LiveChannel, type News, type Profile } from "./partner.ts";
import { MOODS, STATES, TOUCH, alert, arrive, beat, doodle, heartRate, loudness, silence, type Mood, type Slot } from "./samples.ts";
import { selftest } from "./selftest.ts";
import { SHAREABLE, isGuarded } from "./sharing.ts";
import { checkVectors } from "./vectors.ts";

const HELP = `假裝是另一半的測試工具。所有內容都是編出來的，並照 docs/protocol.md 加密。

用法（在 tools/fake-partner 裡）：node main.ts <指令> [選項]

配對
  create [--replace] [--name 小滿]
                                建立一對，印出邀請連結並等對方加入；
                                --replace 是邀請對方的新手機（對方沒有鑰匙圈備份時）
  join "<連結>"                 用連結加入，連結要用引號包起來
  unpair                        解除配對，刪除伺服器上的全部資料

傳送
  touch [--pattern 0,180,900] [--re <事件 id>]
  mood [心情] [文字]            ${Object.keys(MOODS).join("、")}
  send <doodle|voice|beat|arrive|alert>
                                voice 預設是無聲的，可用 --file 錄音.m4a --ms 5300 換成真的錄音
                                以上都可以加 --later <分鐘>：對方的安靜時段還剩多久（可用小數），
                                時間到了才合併成一則通知
  health                        今天的健康數字與 7 天趨勢，只送有分享的項目
  share [all|none|項目...]      改成只分享這些項目，關掉的立刻從伺服器消失；不給項目就只看目前的設定
                                ${SHAREABLE.join("、")}
  state [欄位...]               預設全部：${Object.keys(STATES).join("、")}
                                可用 --name、--tz、--lat、--lon 指定內容

一起
  heart [--bpm 72] [--seconds 60]
                                邀請對方，等對方加入後每 5 秒送一筆即時心率
  answer <join|later> <session> 回應對方的邀請：加入，或現在不方便

接收
  listen [--seconds 60] [--reply] [--answer join|later]
                                印出解密後的事件與狀態；--reply 會自動回碰，--answer 會自動回應邀請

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
    later: { type: "string" },
    answer: { type: "string" },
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

function oneOf<T extends string>(name: string, value: string | undefined, known: readonly T[]): T {
  const found = known.find((candidate) => candidate === value);
  if (found === undefined) throw new UsageError(`${name} 要是其中一個：${known.join("、")}`);
  return found;
}

const keysOf = <T extends object>(object: T) => Object.keys(object) as (keyof T & string)[];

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

const clock = (time: number) => new Date(time).toLocaleTimeString("zh-TW", { hour12: false });
const say = (text: string) => console.log(`${clock(Date.now())}  ${text}`);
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
  const { server, replace, name } = options;
  if (!replace) requireUnused();
  const partner = replace ? paired() : await Partner.createCouple(server, options["signup-code"]);
  const signal = untilStopped();
  try {
    const { link, expiresAt, finish } = await partner.invite({ replace, name });
    console.log(`邀請連結（${clock(expiresAt)} 前有效，只能用一次）：\n\n${link}\n\n等待對方加入……`);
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
  // The name comes from outside and must not be able to control the terminal.
  const name = parseLink(link).name?.replace(/\p{C}/gu, "");
  say(`${name ? `${name}邀請你。` : ""}已送出，等待對方確認……`);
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
    if (!isRefusal(error, "unauthorized") && !isRefusal(error, "unpaired")) throw error;
    say("伺服器上已經沒有這一對。");
  }
  forget();
}

async function send(type: EventType, body: object): Promise<void> {
  const later = options.later === undefined ? undefined : Date.now() + Math.round(numberOf("--later", options.later) * 60_000);
  const { id, seq } = await paired().send(type, body, { later });
  const waits = later !== undefined && type !== "alert"; // Urgent events wait for nothing.
  say(`已送出 ${type} #${seq}（${id}）${waits ? `，${clock(later)} 還沒看到才通知` : ""}`);
}

async function touch(): Promise<void> {
  // Not checked against the protocol on purpose: the app has to cope with whatever arrives.
  const p = options.pattern.split(",").map((ms) => numberOf("--pattern", ms));
  await send("touch", { p, ...(options.re ? { re: options.re } : {}) });
}

async function mood(): Promise<void> {
  const m = oneOf("心情", args[0] ?? "calm", keysOf(MOODS));
  const text = args.slice(1).join(" ");
  if ([...text].length > 60) throw new UsageError("文字最多 60 個字");
  await send("mood", { m, ...(text ? { t: text } : {}) });
  await putStates(["mood"], m);
}

async function sendSample(): Promise<void> {
  const samples = { doodle, voice, beat: () => beat(numberOf("--bpm", options.bpm)), arrive, alert: () => alert(Date.now()) };
  const type = oneOf("類型", args[0], keysOf(samples));
  await send(type, await samples[type]());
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
  if (slots.some(isGuarded) && !(await partner.settings())) {
    await partner.share(SHAREABLE);
    say("還沒有選過要分享什麼，先全部打開");
  }
  for (const slot of slots) {
    let content: object | undefined = STATES[slot]({ now: Date.now(), name, tz, lat, lon, mood });
    if (isGuarded(slot)) content = await partner.putShared(slot, content);
    else await partner.putState(slot, content);
    say(content ? `已更新 ${slot} ${JSON.stringify(content)}` : `沒有分享 ${slot}，所以不送`);
  }
}

async function share(): Promise<void> {
  const partner = paired();
  if (args.length > 0) {
    const items = args[0] === "all" ? SHAREABLE : args[0] === "none" ? [] : args.map((item) => oneOf("項目", item, SHAREABLE));
    await partner.share(items);
  }
  const settings = await partner.settings();
  if (!settings) say("還沒有選過要分享什麼，所以健康資料、位置與週期都傳不出去");
  else say(`分享中：${settings.share.join("、") || "沒有"}`);
}

// --- together -------------------------------------------------------------------------------------------------------

const ANSWERS = ["join", "later"] as const;
type Answer = (typeof ANSWERS)[number];

const INVITATION_MS = 2 * 60_000;

async function heart(): Promise<void> {
  const partner = paired();
  const stopped = untilStopped();
  const session = toBase64url(randomBytes(16));
  await partner.send("live", { s: session, k: "heart" });
  say(`已邀請對方，等待回應，按 Ctrl+C 結束（${session}）`);
  const channel = partner.liveChannel(session);
  const how = await waitForAnswer(channel, AbortSignal.any([stopped, AbortSignal.timeout(INVITATION_MS)]));
  if (how === "join") {
    say("對方加入了");
    await exchangeHeartRates(channel, stopped);
  } else if (how === "later") {
    say("對方現在不方便");
  } else {
    await channel.post({ k: "bye" });
    say("沒有等到回應，已結束");
  }
}

async function answer(): Promise<void> {
  const how = oneOf("回應", args[0], ANSWERS);
  if (!args[1]) throw new UsageError("要給通道 id，listen 收到邀請時會印出來");
  await respond(paired().liveChannel(args[1]), how, untilStopped());
}

async function respond(channel: LiveChannel, how: Answer, signal: AbortSignal): Promise<void> {
  await channel.post({ k: how, at: Date.now() });
  say(how === "join" ? "已加入" : "已回應現在不方便");
  if (how === "join") await exchangeHeartRates(channel, signal);
}

/** Undefined when `signal` aborts first. */
async function waitForAnswer(channel: LiveChannel, signal: AbortSignal): Promise<Answer | undefined> {
  while (!signal.aborted) {
    for (const item of await readUntil(channel, signal)) {
      const found = ANSWERS.find((known) => known === item?.k);
      if (found) return found;
    }
  }
}

async function readUntil(channel: LiveChannel, signal: AbortSignal): Promise<any[]> {
  try {
    return await channel.read(20, signal);
  } catch (error) {
    if (signal.aborted) return [];
    throw error;
  }
}

/** Sends a heart rate every five seconds and prints the partner's, until time is up or somebody leaves. */
async function exchangeHeartRates(channel: LiveChannel, signal: AbortSignal): Promise<void> {
  const seconds = numberOf("--seconds", options.seconds ?? "60");
  const over = new AbortController();
  const stop = AbortSignal.any([signal, over.signal, AbortSignal.timeout(seconds * 1000)]);
  let partnerLeft = false;
  const reading = async () => {
    while (!stop.aborted) {
      for (const item of await readUntil(channel, stop)) {
        say(`對方 ${contentOf(item)}`);
        partnerLeft ||= item?.k === "bye";
      }
      if (partnerLeft) over.abort();
    }
  };
  const sending = async () => {
    const rates = heartRate(numberOf("--bpm", options.bpm));
    while (!stop.aborted) {
      const bpm = rates.next().value;
      await channel.post({ k: "hr", bpm, at: Date.now() });
      say(`送出 ${bpm}`);
      await pause(5000, stop);
    }
    if (!partnerLeft) await channel.post({ k: "bye" });
  };
  // When one of them fails, the other one has to stop as well.
  await Promise.all([reading(), sending()].map((part) => part.finally(() => over.abort())));
  say("結束了");
}

// --- receiving ------------------------------------------------------------------------------------------------------

async function listen(): Promise<void> {
  const partner = paired();
  const { member } = partner.profile;
  const reaction = options.answer === undefined ? undefined : oneOf("--answer", options.answer, ANSWERS);
  const signal = untilStopped(options.seconds);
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
      if (type === "live" && Date.now() - event.at < INVITATION_MS) {
        if (!reaction) say(`  回應：node main.ts answer join ${body.s}，或 answer later ${body.s}`);
        // Not awaited, so that events still arrive during the session.
        else respond(partner.liveChannel(body.s), reaction, signal).catch((error: unknown) => say(explain(error)));
      }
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
  await partner.listen(show, signal);
}

const COMMANDS: Record<string, () => Promise<void>> = {
  create,
  join,
  unpair,
  touch,
  mood,
  send: sendSample,
  health: () => putStates(["health", "trend"]),
  share,
  state: () => putStates(args.length > 0 ? args.map((slot) => oneOf("欄位", slot, keysOf(STATES))) : keysOf(STATES)),
  heart,
  answer,
  listen,
  vectors: async () => console.log(`加密結果與測試向量一致，比對 ${await checkVectors()} 個值`),
  selftest: async () => {
    if (!(await selftest(options.server, options["signup-code"]))) process.exitCode = 1;
  },
};

/** What the table in section 5 asks a client to do about an error. */
function explain(error: unknown): string {
  if (error instanceof ApiError) {
    switch (error.refusal) {
      case "unpaired":
        forget();
        return "已經解除配對，本機資料已清除。";
      case "unauthorized":
        return `憑證失效，需要重新配對。本機資料在 ${file}，用 unpair 清除。`;
      case "stale_epoch":
        return "金鑰已經換新。如果是另一個指令剛換的，再執行一次就好。";
      case undefined:
        return `伺服器沒有照協定回答：${error.message}`;
      default:
        return `伺服器拒絕了：${error.message}`;
    }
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
