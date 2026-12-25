/** Plays both people against a server and checks everything a real pair of phones would do. */

import assert from "node:assert/strict";
import { Api, isRefusal, type Refusal } from "./api.ts";
import { formatLink, parseLink, randomBytes, toBase64url } from "./crypto.ts";
import { Partner, PairingError, type EventType, type News } from "./partner.ts";
import { STATES, TOUCH, alert, arrive, beat, doodle, healthAndTrend, heartRate, loudness, silence } from "./samples.ts";
import { SHAREABLE, isGuarded } from "./sharing.ts";
import { checkVectors } from "./vectors.ts";

const TZ = "Asia/Taipei";

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/** Polls until `enough` is satisfied and returns everything that came in. */
async function collect(partner: Partner, enough: (news: News) => boolean, seconds = 10): Promise<News> {
  const all: News = { events: [], receipts: [], states: [] };
  const deadline = Date.now() + seconds * 1000;
  while (!enough(all)) {
    if (Date.now() > deadline) throw new Error(`${seconds} 秒內沒有收到應該收到的東西`);
    const news = await partner.poll(2);
    all.events.push(...news.events);
    all.receipts.push(...news.receipts);
    all.states.push(...news.states);
  }
  return all;
}

const hasEvent = (id: string) => (news: News) => news.events.some((event) => event.id === id);
const hasReceipt = (id: string) => (news: News) => news.receipts.some((receipt) => receipt.eventId === id);

async function rejects(promise: Promise<unknown>, refusal: Refusal): Promise<void> {
  await assert.rejects(promise, (error) => isRefusal(error, refusal), `應該得到 ${refusal}`);
}

/** Prints a line per step and a summary. Returns whether everything worked. */
export async function selftest(server: string, signupCode: string): Promise<boolean> {
  let passed = 0;
  let failed = 0;
  let skipped = 0;
  const step = async (name: string, run: () => Promise<string | void>): Promise<void> => {
    // Every step builds on the ones before.
    if (failed > 0) return void skipped++;
    const started = performance.now();
    try {
      const detail = await run();
      passed++;
      console.log(`  通過  ${name}（${Math.round(performance.now() - started)} 毫秒）${detail ? `：${detail}` : ""}`);
    } catch (error) {
      failed++;
      console.log(`  失敗  ${name}：${error instanceof Error ? error.message : String(error)}`);
    }
  };

  console.log(`對 ${server} 自我測試`);
  const started = performance.now();
  let a!: Partner;
  let b!: Partner;
  const touches: string[] = [];

  await step("加密結果與共用測試向量一致", async () => `比對 ${await checkVectors()} 個值`);

  await step("伺服器回應正常，要它等就等，要它分段就分段", async () => {
    const api = new Api(server);
    const healthy = { ok: true, protocol: 1 };
    assert.deepEqual(await api.request("GET", "/healthz"), healthy);
    const asked = performance.now();
    const [held, pieces] = await Promise.all([
      api.request("GET", "/healthz?wait=1").then((answer) => ({ answer, after: performance.now() - asked })),
      fetch(`${api.server}/healthz?wait=1&stream=1`).then(async (response) => {
        const times: number[] = [];
        for await (const _ of response.body!) times.push(performance.now() - asked);
        return times;
      }),
    ]);
    assert.deepEqual(held.answer, healthy);
    assert(held.after > 900, "沒有等到時間就回答了");
    assert(pieces.length === 2 && pieces[1]! - pieces[0]! > 700, `分段的回應沒有一段一段到：${pieces.map(Math.round).join("、")}`);
  });

  await step("沒有連結裡的祕密就無法配對", async () => {
    await rejects(Partner.createCouple(server, `${signupCode}-wrong`), "forbidden");
    a = await Partner.createCouple(server, signupCode);
    const { link, finish } = await a.invite();
    const forged = formatLink({ ...parseLink(link), secret: toBase64url(randomBytes(32)) });
    const [inviter, stranger] = await Promise.allSettled([finish(), Partner.join(server, forged)]);
    assert(inviter.status === "rejected" && inviter.reason instanceof PairingError, "邀請人應該要拒絕");
    assert(stranger.status === "rejected" && stranger.reason instanceof PairingError, "陌生人不應該配對成功");
  });

  await step("配對後兩邊確認碼相同", async () => {
    const name = "小滿 & 1+1=2";
    const { link, finish } = await a.invite({ name });
    assert.equal(parseLink(link).name, name);
    const [code, joined] = await Promise.all([finish(), Partner.join(server, link)]);
    b = joined.partner;
    assert.match(code, /^\d{6}$/);
    assert.equal(joined.code, code);
    assert.deepEqual([a.profile.member, b.profile.member, a.profile.keys], ["a", "b", b.profile.keys]);
    await rejects(Partner.join(server, link), "conflict");
  });

  await step("A 碰 B，等待中的 B 立刻收到", async () => {
    const waiting = b.poll(20);
    await sleep(200);
    const sentAt = performance.now();
    const { id } = await a.send("touch", { p: TOUCH });
    const { events } = await waiting;
    const took = Math.round(performance.now() - sentAt);
    assert.deepEqual(events.map((event) => [event.id, event.content.type, event.content.body]), [[id, "touch", { p: TOUCH }]]);
    assert(took < 2000, `花了 ${took} 毫秒`);
    touches.push(id);
    return `${took} 毫秒送達`;
  });

  await step("B 回碰，A 收到回條與回碰", async () => {
    const { id } = await b.send("touch", { p: [0, 250], re: touches[0] });
    touches.push(id);
    // Polling again tells the server that B has the first touch.
    await b.poll(0);
    const news = await collect(a, (all) => hasEvent(id)(all) && hasReceipt(touches[0]!)(all));
    const reply = news.events.find((event) => event.id === id)!;
    assert.deepEqual(reply.content.body, { p: [0, 250], re: touches[0] });
    assert.equal(news.receipts.find((receipt) => receipt.eventId === touches[0])!.device, "phone");
  });

  await step("重送同一個事件得到相同編號", async () => {
    const id = crypto.randomUUID();
    const first = await a.send("touch", { p: [0] }, { id });
    const second = await a.send("touch", { p: [0] }, { id });
    assert.equal(second.seq, first.seq);
    const { events } = await collect(b, hasEvent(id));
    assert.equal(events.filter((event) => event.id === id).length, 1);
    touches.push(id);
  });

  await step("安靜時段的觸碰：開著 App 的人還是立刻收到", async () => {
    await b.poll(0);
    const waiting = b.poll(20);
    await sleep(200);
    const { id } = await a.send("touch", { p: [0] }, { later: Date.now() + 60_000 });
    assert(hasEvent(id)(await waiting));
    touches.push(id);
    await rejects(a.send("touch", { p: [0] }, { later: Date.now() + 25 * 3_600_000 }), "bad_request");
  });

  await step("通知擴充功能先看一眼，再回報收到", async () => {
    await b.poll(0);
    const { id, seq } = await a.send("touch", { p: [0, 150] });
    const seen = await b.look(seq);
    assert.deepEqual([seen?.id, seen?.content.body], [id, { p: [0, 150] }]);
    assert(!hasReceipt(id)(await a.poll(0)), "只是看一眼就產生了回條");
    await b.confirm([id]);
    assert(hasReceipt(id)(await a.poll(5)));
    touches.push(id);

    await collect(b, hasEvent(id));
    await b.poll(0);
    const waiting = b.poll(20);
    await sleep(200);
    await b.look(seq); // the app's poll must survive this
    const next = await a.send("touch", { p: [0] });
    assert(hasEvent(next.id)(await waiting), "看一眼就打斷了 App 的輪詢");
    touches.push(next.id);
  });

  await step("心跳片段、心情、塗鴉、到家、提醒內容一致", async () => {
    const now = Date.now();
    const bodies: [EventType, object][] = [
      ["beat", beat(72)],
      ["mood", { m: "miss", t: "想你了 ❤️" }],
      ["doodle", doodle()],
      ["arrive", arrive()],
      ["alert", alert(now)],
    ];
    let last = "";
    for (const [type, body] of bodies) last = (await a.send(type, body)).id;
    const { events } = await collect(b, hasEvent(last));
    assert.deepEqual(events.map((event) => [event.content.type, event.content.body]), bodies);
    assert.deepEqual(events.map((event) => event.notify), ["message", "message", "message", "message", "urgent"]);
  });

  await step("語音檔加密上傳後，對方解得開", async () => {
    const recording = silence(5300);
    const body = { blob: await a.putBlob(recording), ms: 5300, w: loudness(5300) };
    const { id } = await a.send("voice", body);
    const event = (await collect(b, hasEvent(id))).events.find((received) => received.id === id)!;
    assert.deepEqual(event.content.body, body);
    assert(body.w.length <= 60 && body.w.every((level) => Number.isInteger(level) && level >= 0 && level <= 100));
    assert.deepEqual(await b.getBlob(event.content.body.blob, event), recording);
    await assert.rejects(b.getBlob(body.blob, { ...event, sender: "b" }), "換了發送者就不應該解得開");
    return `${recording.byteLength} 位元組`;
  });

  await step("邀請對方一起：加入後心率依序送達，只看得到對方的", async () => {
    const session = toBase64url(randomBytes(16));
    const { id } = await a.send("live", { s: session, k: "heart" });
    const mine = a.liveChannel(session);
    const answered = mine.read(20);
    const invitation = (await collect(b, hasEvent(id))).events.find((event) => event.id === id)!;
    const theirs = b.liveChannel(invitation.content.body.s);
    await theirs.post({ k: "join", at: 1 });
    assert.deepEqual(await answered, [{ k: "join", at: 1 }]);
    const rates = heartRate(72);
    const sent = Array.from({ length: 5 }, () => ({ k: "hr", bpm: rates.next().value, at: Date.now() }));
    const received: any[] = [];
    const reading = (async () => {
      while (received.length < sent.length) received.push(...(await theirs.read(5)));
    })();
    for (const beat of sent) {
      await mine.post(beat);
      await sleep(250); // the protocol allows five a second
    }
    await reading;
    assert.deepEqual(received, sent);
    await theirs.post({ k: "hr", bpm: 80, at: 1 });
    await theirs.post({ k: "bye" });
    assert.deepEqual(await mine.read(5), [{ k: "hr", bpm: 80, at: 1 }, { k: "bye" }]);
    return sent.map(({ bpm }) => bpm).join("、");
  });

  await step("對方現在不方便，會說晚點", async () => {
    const session = toBase64url(randomBytes(16));
    const { id } = await a.send("live", { s: session, k: "heart" });
    const answered = a.liveChannel(session).read(20);
    await collect(b, hasEvent(id));
    await b.liveChannel(session).post({ k: "later", at: 1 });
    assert.deepEqual(await answered, [{ k: "later", at: 1 }]);
  });

  await step("還沒選過要分享什麼，健康資料就傳不出去", async () => {
    const { health } = healthAndTrend(Date.now(), TZ);
    assert.equal(await a.putShared("health", health), undefined);
    await rejects(a.putState("health", health), "bad_request");
    await rejects(a.putState("health", health, { settings: Date.now() }), "stale_settings");
  });

  await step("七種狀態來回一致，對方看不到分享設定", async () => {
    await a.share(SHAREABLE);
    assert.deepEqual((await a.settings())!.share, SHAREABLE);
    const options = { now: Date.now(), name: "小滿", tz: TZ, lat: 0, lon: 0, mood: "calm" } as const;
    const contents = Object.fromEntries(Object.entries(STATES).map(([slot, make]) => [slot, make(options)]));
    for (const [slot, content] of Object.entries(contents)) {
      if (isGuarded(slot)) assert.deepEqual(await a.putShared(slot, content), content);
      else await a.putState(slot, content);
    }
    const slots = Object.keys(contents);
    const { states } = await collect(b, (all) => new Set(all.states.map((state) => state.slot)).size === slots.length);
    for (const slot of slots) assert.deepEqual(states.findLast((state) => state.slot === slot)!.content, contents[slot], slot);
    assert.deepEqual((await b.states()).states.map((state) => state.slot).sort(), slots.sort());
    return slots.join("、");
  });

  await step("關掉的項目立刻從對方那裡消失，照舊設定也傳不出去", async () => {
    const before = (await a.settings())!;
    await a.share(SHAREABLE.filter((item) => item !== "hr" && item !== "location"));
    const slots = ["health", "trend", "location"];
    const { states } = await collect(b, (all) => slots.every((slot) => all.states.some((state) => state.slot === slot)));
    const [health, trend, location] = slots.map((slot) => states.findLast((state) => state.slot === slot)!);
    assert(location!.deleted);
    assert(!("hr" in health!.content) && "rhr" in health!.content);
    assert(trend!.content.days.every((day: object) => !("hr" in day) && "steps" in day));

    // A watch that has not heard of it yet, then the same content once it has.
    const again = healthAndTrend(Date.now(), TZ).health;
    await rejects(a.putState("health", again, { settings: before.at }), "stale_settings");
    const { hr: _, ...withoutHeartRate } = again as Record<string, unknown>;
    assert.deepEqual(await a.putShared("health", again), withoutHeartRate);
    assert.equal(await a.putShared("location", { v: 1, lat: 1, lon: 1, acc: 5, at: 1 }), undefined);
  });

  await step("較舊的狀態不會蓋掉新的，刪除立即生效", async () => {
    const at = Date.now();
    const rev = await a.putState("mood", { v: 1, m: "happy", at }, { at });
    assert.equal(await a.putState("mood", { v: 1, m: "sad", at }, { at: at - 60_000 }), rev);
    assert.equal(await a.deleteState("mood", at - 1), rev);
    await a.deleteState("mood", at + 1);
    await a.putState("mood", { v: 1, m: "sad", at }, { at });
    const { states } = await collect(b, (all) => all.states.some((state) => state.slot === "mood"));
    const mood = states.filter((state) => state.slot === "mood");
    assert.deepEqual(mood.map((state) => [state.sender, state.deleted, state.content]), [["a", true, undefined]]);
  });

  await step("新的輪詢會結束舊的", async () => {
    const older = b.poll(20);
    await sleep(200);
    const replacedAt = performance.now();
    const newer = b.poll(20);
    assert.deepEqual(await older, { events: [], receipts: [], states: [] });
    assert(performance.now() - replacedAt < 2000, "舊的輪詢沒有立刻結束");
    const { id } = await a.send("touch", { p: [0] });
    assert(hasEvent(id)(await newer));
    touches.push(id);
  });

  await step("斷線重連後補收，一個都不少", async () => {
    // B's app is gone. All that is left is what it has saved.
    const saved = structuredClone(b.profile);
    const sent: string[] = [];
    for (let i = 0; i < 5; i++) sent.push((await a.send("touch", { p: [0, 100 * (i + 1)] })).id);
    await a.putState("mood", { v: 1, m: "tired", at: Date.now() });
    b = new Partner(saved);
    const { events, states } = await collect(b, hasEvent(sent.at(-1)!));
    assert.deepEqual(events.map((event) => event.id), sent);
    assert.deepEqual(events.map((event) => event.content.body.p[1]), [100, 200, 300, 400, 500]);
    assert.equal(states.find((state) => state.slot === "mood")?.content.m, "tired");
    touches.push(...sent);
  });

  await step("每個事件剛好一筆回條", async () => {
    await b.poll(0);
    await b.poll(0);
    // Reading everything from the start, as a new device would.
    const reader = new Partner({ ...structuredClone(a.profile), cursor: 0 });
    const all = await collect(reader, (news) => news.receipts.length > 0 && hasReceipt(touches.at(-1)!)(news));
    const own = all.events.filter((event) => event.sender === "a").map((event) => event.id);
    const receipts = all.receipts.map((receipt) => receipt.eventId);
    assert.equal(new Set(receipts).size, receipts.length, "有事件收到兩筆回條");
    for (const id of own) assert(receipts.includes(id), "有事件沒有回條");
    const numbers = [...all.events, ...all.receipts].map((item) => item.seq).sort((x, y) => x - y);
    assert.deepEqual(numbers, numbers.map((_, i) => i + 1), "編號不連續");
    return `${own.length} 個事件`;
  });

  await step("對方換手機：金鑰換新、舊手機失效", async () => {
    const { link, finish } = await a.invite({ replace: true });
    const [code, joined] = await Promise.all([finish(), Partner.join(server, link)]);
    assert.equal(joined.code, code);
    await rejects(b.poll(0), "unauthorized");
    const before = a.profile.epoch;
    b = joined.partner;
    assert.deepEqual([before, b.profile.epoch, b.profile.member], [2, 2, "b"]);
    const { id } = await a.send("touch", { p: TOUCH });
    const { events } = await collect(b, hasEvent(id));
    assert.deepEqual(events.at(-1)!.content.body, { p: TOUCH });
    assert(events.filter((event) => event.epoch === 1).every((event) => event.content === undefined), "新手機不應該解得開舊內容");
    // Another device of the same person that has not got the new key yet.
    const behind = new Partner({ ...structuredClone(a.profile), epoch: 1 });
    await rejects(behind.send("touch", { p: [0] }), "stale_epoch");
    await rejects(behind.putState("mood", { v: 1, m: "calm", at: 1 }), "stale_epoch");
  });

  await step("解除配對：等待中的對方立刻得知，雙方都是 410", async () => {
    await b.poll(0);
    const waiting = rejects(b.poll(20), "unpaired");
    await sleep(200);
    const unpairedAt = performance.now();
    await a.unpair();
    await waiting;
    assert(performance.now() - unpairedAt < 2000, "對方沒有立刻得知");
    await rejects(a.poll(0), "unpaired");
    await rejects(b.send("touch", { p: [0] }), "unpaired");
  });

  // Leave nothing behind on the server when a step has failed.
  if (failed > 0 && a) await a.unpair().catch(() => {});

  const seconds = ((performance.now() - started) / 1000).toFixed(1);
  console.log(`\n${failed === 0 ? "全部通過" : "有步驟失敗"}：${passed} 通過、${failed} 失敗、${skipped} 未執行，共 ${seconds} 秒`);
  return failed === 0;
}
