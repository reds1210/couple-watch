/** Plays both people against a server and checks everything a real pair of phones would do. */

import assert from "node:assert/strict";
import { Api, ApiError } from "./api.ts";
import { formatLink, parseLink, randomBytes, toBase64url } from "./crypto.ts";
import { Partner, PairingError, type EventType, type News } from "./partner.ts";
import { STATES, TOUCH, alert, arrive, beat, doodle, heartRate, loudness, silence, type Slot } from "./samples.ts";
import { checkVectors } from "./vectors.ts";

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

async function rejects(promise: Promise<unknown>, status: number): Promise<void> {
  await assert.rejects(promise, (error) => error instanceof ApiError && error.status === status, `應該得到 ${status}`);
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

  await step("伺服器回應正常", async () => {
    assert.deepEqual(await new Api(server).request("GET", "/healthz"), { ok: true, protocol: 1 });
  });

  await step("沒有連結裡的祕密就無法配對", async () => {
    await rejects(Partner.createCouple(server, `${signupCode}-wrong`), 403);
    a = await Partner.createCouple(server, signupCode);
    const { link, finish } = await a.invite();
    const forged = formatLink({ ...parseLink(link), secret: toBase64url(randomBytes(32)) });
    const [inviter, stranger] = await Promise.allSettled([finish(), Partner.join(server, forged)]);
    assert(inviter.status === "rejected" && inviter.reason instanceof PairingError, "邀請人應該要拒絕");
    assert(stranger.status === "rejected" && stranger.reason instanceof PairingError, "陌生人不應該配對成功");
  });

  await step("配對後兩邊確認碼相同", async () => {
    const { link, finish } = await a.invite();
    const [code, joined] = await Promise.all([finish(), Partner.join(server, link)]);
    b = joined.partner;
    assert.match(code, /^\d{6}$/);
    assert.equal(joined.code, code);
    assert.deepEqual([a.profile.member, b.profile.member, a.profile.keys], ["a", "b", b.profile.keys]);
    await rejects(Partner.join(server, link), 409);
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
    const first = await a.send("touch", { p: [0] }, id);
    const second = await a.send("touch", { p: [0] }, id);
    assert.equal(second.seq, first.seq);
    const { events } = await collect(b, hasEvent(id));
    assert.equal(events.filter((event) => event.id === id).length, 1);
    touches.push(id);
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

  await step("即時心率：依序送達，只看得到對方的", async () => {
    const session = toBase64url(randomBytes(16));
    const { id } = await a.send("live", { s: session, k: "heart" });
    const invitation = (await collect(b, hasEvent(id))).events.find((event) => event.id === id)!;
    const mine = a.liveChannel(session);
    const theirs = b.liveChannel(invitation.content.body.s);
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

  await step("七種狀態來回一致", async () => {
    const options = { now: Date.now(), name: "小滿", tz: "Asia/Taipei", lat: 0, lon: 0, mood: "calm" } as const;
    const contents = Object.fromEntries(Object.entries(STATES).map(([slot, make]) => [slot, make(options)]));
    for (const [slot, content] of Object.entries(contents)) await a.putState(slot, content);
    const slots = Object.keys(contents);
    const { states } = await collect(b, (all) => new Set(all.states.map((state) => state.slot)).size === slots.length);
    for (const slot of slots) assert.deepEqual(states.findLast((state) => state.slot === slot)!.content, contents[slot], slot);
    return slots.join("、");
  });

  await step("較舊的狀態不會蓋掉新的，刪除立即生效", async () => {
    const slot: Slot = "location";
    const rev = await a.putState(slot, { v: 1, lat: 1, lon: 1, acc: 5, at: 2 });
    assert.equal(await a.putState(slot, { v: 1, lat: 9, lon: 9, acc: 5, at: 1 }, Date.now() - 60_000), rev);
    await a.deleteState(slot);
    const { states } = await collect(b, (all) => all.states.some((state) => state.deleted));
    assert.deepEqual(states.map((state) => [state.sender, state.slot, state.deleted, state.content]), [["a", slot, true, undefined]]);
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
    await rejects(b.poll(0), 401);
    const before = a.profile.epoch;
    b = joined.partner;
    assert.deepEqual([before, b.profile.epoch, b.profile.member], [2, 2, "b"]);
    const { id } = await a.send("touch", { p: TOUCH });
    const { events } = await collect(b, hasEvent(id));
    assert.deepEqual(events.at(-1)!.content.body, { p: TOUCH });
    assert(events.filter((event) => event.epoch === 1).every((event) => event.content === undefined), "新手機不應該解得開舊內容");
  });

  await step("解除配對：等待中的對方立刻得知，雙方都是 410", async () => {
    await b.poll(0);
    const waiting = rejects(b.poll(20), 410);
    await sleep(200);
    const unpairedAt = performance.now();
    await a.unpair();
    await waiting;
    assert(performance.now() - unpairedAt < 2000, "對方沒有立刻得知");
    await rejects(a.poll(0), 410);
    await rejects(b.send("touch", { p: [0] }), 410);
  });

  // Leave nothing behind on the server when a step has failed.
  if (failed > 0 && a) await a.unpair().catch(() => {});

  const seconds = ((performance.now() - started) / 1000).toFixed(1);
  console.log(`\n${failed === 0 ? "全部通過" : "有步驟失敗"}：${passed} 通過、${failed} 失敗、${skipped} 未執行，共 ${seconds} 秒`);
  return failed === 0;
}
