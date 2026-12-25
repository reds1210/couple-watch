import { browser, sleep } from "../cdp.mjs";
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const url = pathToFileURL(resolve("out/preview/X1-two-watches.html")).href, b = await browser();
setTimeout(() => { console.log("TIME OUT", process.argv.slice(2).join(" ")); b.close().then(() => process.exit(1)); }, 28000);
const L = [300, 440], RR = [1140, 440];
const only = process.argv.slice(2);
const tests = {
  async touch(p, say) {
    for (const g of [0, 260, 260]) { await sleep(g); await p.click(...L); }
    await sleep(250); await p.shot("x-touch1"); say("tapping L:", await p.text("L"));
    await sleep(900); say("sent L:", await p.text("L"));
    await sleep(1700); await p.shot("x-touch2"); say("arrived R:", await p.text("R"), "| L:", await p.text("L"));
    await p.press("感受", "R"); await sleep(420); await p.shot("x-touch3"); await sleep(900);
    await p.press("回碰", "R"); await sleep(250); say("R after:", await p.text("R")); await sleep(500); await p.shot("x-touch4"); say("L feels:", await p.text("L"));
    await sleep(3000); say("rest R:", await p.text("R"), "| L:", await p.text("L"));
  },
  async hold(p, say) {
    await p.down(...L); await sleep(900); say("alone L:", await p.text("L")); await p.shot("x-hold1");
    await sleep(1500); say("ask R:", await p.text("R")); await p.shot("x-hold2");
    await sleep(3700); await p.shot("x-hold3"); say("both L:", await p.text("L"), "| R:", await p.text("R"));
    await p.up(...L); await sleep(300); say("end L:", await p.text("L"), "| R:", await p.text("R")); await sleep(2500); say("rest L:", await p.text("L"), "| R:", await p.text("R"));
  },
  async mood(p, say) {
    await p.wheel(...L, 100); await sleep(400); await p.shot("x-send"); say("page1:", await p.text("L"));
    await p.press("心情", "L"); await sleep(300); for (let i = 0; i < 4; i++) { await p.wheel(...L, 100); await sleep(140); }
    await sleep(250); await p.shot("x-mood1"); say("mood:", await p.text("L"));
    await p.press("送出", "L"); await sleep(300); say("sent:", await p.text("L")); await sleep(1700); await p.shot("x-mood2"); say("R:", await p.text("R"), "| L:", await p.text("L"));
    await p.press("知道了", "R"); await sleep(300); say("R face:", await p.text("R"));
  },
  async doodle(p, say) {
    await p.drag([[300, 560], [300, 480], [300, 380]], 20); await sleep(350); say("swiped:", await p.text("L"));
    await p.press("塗鴉", "L"); await sleep(300);
    const heart = Array.from({ length: 40 }, (_, i) => { const t = (i / 39) * 2 * Math.PI; return [300 + 5.2 * 16 * Math.sin(t) ** 3, 420 - 5.2 * (13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t))]; });
    await p.press("紅", "L"); await p.drag(heart, 12); await p.press("米白", "L"); await p.drag([[250, 400], [262, 392], [274, 400]], 30); await p.drag([[326, 400], [338, 392], [350, 400]], 30);
    await sleep(200); await p.shot("x-doodle1"); await p.press("送出", "L"); await sleep(2300); await p.shot("x-doodle2"); await sleep(3200); await p.shot("x-doodle3"); say("R:", await p.text("R"));
  },
  async voice(p, say) {
    await p.wheel(...L, 100); await sleep(400); await p.press("語音", "L"); await sleep(2600); await p.shot("x-voice1"); await p.press("送出", "L"); await sleep(1900); await p.press("播放", "R"); await sleep(1300); await p.shot("x-voice2"); say("R:", await p.text("R"));
    await p.press("回碰", "R"); await sleep(1800); await p.wheel(...L, 100); await sleep(400); await p.press("心跳", "L"); await sleep(3000); await p.shot("x-clip1"); await p.press("送出", "L"); await sleep(1900); await p.press("感受", "R"); await sleep(2100); await p.shot("x-clip2"); say("clip R:", await p.text("R"));
  },
  async heart(p, say) {
    await p.wheel(...L, 100); await sleep(400); await p.wheel(...L, 100); await sleep(400); await p.shot("x-together"); await p.press("感受心跳", "L"); await sleep(1700); await p.shot("x-invite"); say("wait L:", await p.text("L"), "| R:", await p.text("R"));
    await p.press("一起", "R"); await sleep(800); const [x, y] = await p.at("按住感受", "L"); await p.down(x, y); await sleep(1200); await p.shot("x-heart"); say("feeling:", await p.text("L")); await p.up(x, y); await sleep(200);
    await sleep(3600); say("later:", await p.text("L")); await p.press("停止", "R"); await sleep(300); say("end L:", await p.text("L"), "| R:", await p.text("R")); await p.shot("x-end");
  },
  async rest(p, say) {
    for (const [name, shot] of [["呼吸", "x-breathe"], ["運動", "x-workout"], ["約會", "x-date"]]) {
      await p.press("重新開始"); await sleep(200); await p.wheel(...L, 100); await sleep(400); await p.wheel(...L, 100); await sleep(400); await p.press(name, "L"); await sleep(1700); await p.press("一起", "R"); await sleep(1500); await p.shot(shot); say(name, "L:", await p.text("L"), "| R:", await p.text("R"));
    }
    await p.press("按錶冠", null); await sleep(300); say("crown L:", await p.text("L"), "| R:", await p.text("R"));
  },
  async quiet(p, say) {
    await p.press("安靜時段"); await sleep(200); await p.click(...L); await sleep(1900); await p.shot("x-quiet1"); say("L:", await p.text("L")); await p.click(...L); await sleep(200); await p.click(...L); await sleep(2100);
    await p.press("快轉到早上"); await sleep(3000); await p.shot("x-quiet2"); say("morning R:", await p.text("R"), "| L:", await p.text("L"));
  },
  async offline(p, say) {
    await p.press("沒有網路"); await sleep(200); await p.click(...L); await sleep(1900); await p.shot("x-off1"); say("L:", await p.text("L")); await p.wheel(...L, 100); await sleep(400); await p.wheel(...L, 100); await sleep(400); await p.press("呼吸", "L"); await sleep(1300); await p.shot("x-off2"); say("refused:", await p.text("L"));
    await p.press("沒開 App"); await sleep(1000); say("back R:", await p.text("R"));
  },
  async live(p, say) {
    await p.press("正在看 App"); await sleep(300); await p.click(...L); await sleep(200); await p.click(...L); await sleep(1500); await p.shot("x-live"); say("R:", await p.text("R"));
    await p.press("按錶冠", null); await sleep(300); await p.press("讓小滿碰你"); await sleep(1700); await p.shot("x-nudge"); say("L:", await p.text("L")); await p.press("晚點", "R").catch(() => {});
  },
  async pages(p, say) {
    for (let i = 0; i < 3; i++) { await p.wheel(...L, 100); await sleep(400); } await p.shot("x-numbers"); await p.press("睡眠", "L"); await sleep(300); await p.shot("x-sleep"); await p.press("返回", "L"); await sleep(300); await p.press("心率", "L"); await sleep(300); await p.shot("x-trend"); say("trend:", await p.text("L")); await p.press("返回", "L"); await sleep(300); await p.wheel(...L, 100); await sleep(400); await p.shot("x-place"); say("place:", await p.text("L"));
  },
};
await Promise.all(Object.entries(tests).filter(([n]) => !only.length || only.includes(n)).map(async ([name, fn]) => {
  const out = []; const t0 = Date.now(), say = (...a) => out.push(`  ${((Date.now() - t0) / 1000).toFixed(1)} ${a.join(" ")}`);
  try { const p = await b.page(url, 1440, 880); await sleep(500); await fn(p, say); const bad = await p.run("JSON.stringify([window.errors, [...window.missing]])"); if (bad !== "[[],[]]") say("PROBLEMS", bad); } catch (e) { say("FAILED", e.message); }
  console.log(`${name}\n${out.join("\n")}`);
}));
await b.close(); process.exit(0);
