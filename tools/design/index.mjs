// Four pages: try it, first set-up, every screen, and the three looks from the start.
import { readFileSync, writeFileSync, existsSync, readdirSync } from "node:fs";
import "./lib.mjs";
// canvas.json next to this file is the index of the canvas as it was at the handover; the rows below replace two of its pages.
const file = "out/project/canvas.json", index = JSON.parse(readFileSync("canvas.json", "utf8"));
index.pages = [{ id: "play", name: "操作看看" }, { id: "setup", name: "第一次設定" }, { id: "dial", name: "全部畫面" }, { id: "options", name: "一開始的三種風格" }];
index.launch = { view: "canvas", page: "play" };
for (const [k, b] of Object.entries(index.boards)) if (b.page === "dial" || b.page === "setup") delete index.boards[k];
for (const [k, n] of Object.entries(index.notes)) if (n.page === "dial" || n.page === "setup") delete index.notes[k];
const place = (page, rows, prefix) => {
  let y = 0;
  rows.forEach(([title, items], r) => {
    let x = 0, tallest = 0;
    for (const [name, label, live] of items) {
      const key = `${name}.dc.html`, phone = /^[FP]/.test(name), max = name.endsWith("max"), w = max ? 440 : phone ? 375 : 560, h = max ? 956 : 812;
      if (!existsSync(`out/project/${key}`)) throw new Error(`missing ${key}`);
      index.boards[key] = { x, y, w, h, title: label, page, ...(phone ? { radius: max ? 62 : 44 } : {}), ...(live ? { is_interactive: true } : {}) };
      x += w + 80; tallest = Math.max(tallest, h);
    }
    index.notes[`${prefix}-${r}`] = { x: 0, y: y - 270, text: title, kind: "title1", maxW: Math.min(x - 80, 2400), page };
    y += tallest + 420;
  });
};
place("setup", [
  ["邀請的人", [["F1-welcome", "1 歡迎（按播放走一遍）", 1], ["F2-name", "2 名字與日期", 1], ["F3-pair", "3 配對", 1], ["F4-check", "4 核對數字", 1], ["F5-notify", "5 通知", 1], ["F6-share", "6 要分享什麼（預設全關）", 1], ["F7-face", "7 放上錶面", 1], ["F8-first", "8 第一次碰對方", 1]]],
  ["被邀請的人（之後和第 4 步起相同）", [["F0a-scan", "1 掃描或貼上邀請", 1], ["F0-invited", "2 收到邀請", 1], ["F0b-name", "3 名字", 1]]],
  ["結束配對", [["P11-unpair-mini", "確認解除", 1], ["P12-ended-mini", "另一個人看到的", 1]]],
], "setup");
place("dial", [
  ["對方：碰一下、連點、按住", [["W11-partner-42", "對方 42mm（可以點）", 1], ["W12-partner-46", "對方 46mm（可以點）", 1], ["W14-rhythm-46", "連點就是節奏"], ["W24-hands-46", "按住：牽手"], ["W13-received-42", "收到：不用開 App 就能回碰"], ["W17-quiet-42", "對方在安靜時段"], ["W18-morning-46", "早上一起收到"], ["W15-face-46", "錶面小工具"], ["W16-stack-46", "智慧堆疊：一按就送出"], ["W19-empty-42", "第一天：對方還沒分享資料"], ["W01-start-42", "還沒配對"]]],
  ["傳送：留給對方，等有空再看", [["W41-send-42", "傳送"], ["W42-mood-46", "心情：轉錶冠選"], ["W43-voice-42", "語音"], ["W44-doodle-46", "塗鴉"], ["W45-clip-42", "十五秒心跳"], ["W46-got-voice-42", "收到語音"], ["W47-got-doodle-46", "收到塗鴉（筆跡重播）"], ["W48-got-mood-42", "收到心情"]]],
  ["一起：兩個人同時做", [["W51-together-42", "一起"], ["W26-wait-46", "邀請後等對方"], ["W25-invite-42", "收到邀請"], ["W27-later-42", "對方現在不方便"], ["W21-heart-42", "感受心跳"], ["W22-both-46", "兩個人的心跳"], ["W23-lost-42", "斷線時不假裝還有心跳"], ["W53-breathe-42", "同步呼吸（會動）"], ["W52-workout-46", "一起運動"], ["W55-start-46", "約會開始"], ["W54-date-46", "約會中"]]],
  ["今日與位置：對方好不好", [["W31-numbers-46", "今日數字（橫線是近七天，紅點是今天）"], ["W38-more-46", "往下滑：其他感應器"], ["W32-sleep-42", "睡眠階段"], ["W37-trend-42", "點數字看七天"], ["W33-compass-46", "方向與距離"], ["W34-cycle-46", "經期（虛線是推算）"], ["W35-alert-42", "異常提醒"], ["W36-dimmed-42", "手腕放下時遮住數字"]]],
  ["手機", [["P1-today-max", "今天 18 Pro Max", 1], ["P3-send-max", "傳送 18 Pro Max", 1], ["P4-memory-max", "回憶 18 Pro Max", 1], ["P2-today-mini", "今天 13 mini（可以點）", 1], ["P13-empty-mini", "第一天，還沒有資料", 1], ["P9-map-mini", "位置 13 mini", 1], ["P10-trend-mini", "七天趨勢 13 mini", 1], ["P7-send-mini", "傳送 13 mini", 1], ["P8-memory-mini", "回憶 13 mini", 1], ["P5-settings-mini", "設定 13 mini", 1]]],
], "dial");
index.notes["dial-rule"] = { x: 7040, y: 0, w: 420, size: "m", fill: "gray", page: "dial", text: "怎麼看錶盤\n\n紅針是對方，米白針是我。\n錶盤一圈是對方的 24 小時：藍色是睡眠，短線是活動。\n紅點是對方傳來的，空心點是我傳過去的。\n外圈的小三角是我這邊的時間。\n\n名字、數字和地點都是示範資料。" };
const keep = Object.keys(index.boards);
index.order = [...index.order.filter((k) => keep.includes(k)), ...keep.filter((k) => !index.order.includes(k))];
writeFileSync(file, JSON.stringify(index, null, 2));
const onDisk = readdirSync("out/project").filter((n) => n.endsWith(".dc.html"));
console.log(keep.length, "boards;", "not placed:", onDisk.filter((n) => !keep.includes(n)).join() || "none", "; order", index.order.length);
// Frames on one page must not touch.
for (const p of index.pages) { const l = keep.map((k) => ({ k, ...index.boards[k] })).filter((b) => b.page === p.id); for (let i = 0; i < l.length; i++) for (let j = i + 1; j < l.length; j++) { const a = l[i], c = l[j]; if (a.x < c.x + c.w + 79 && c.x < a.x + a.w + 79 && a.y < c.y + c.h + 119 && c.y < a.y + a.h + 119) console.log("TOO CLOSE", a.k, c.k); } console.log(p.name, l.length); }
const base = process.cwd().replace(/\//g, "\\"), send = ["canvas.json", ...onDisk];
writeFileSync("out/files.json", JSON.stringify(send.map((f) => ({ as: `project/${f}`, path: `${base}\\out\\project\\${f}` }))));
console.log(send.length, "files to send");
