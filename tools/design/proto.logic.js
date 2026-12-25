constructor(props) {
super(props);
this.names = { L: '阿樹', R: '小滿' };
this.words = ['平靜', '開心', '想你', '興奮', '放鬆', '專心', '累了', '緊張', '難過', '煩躁', '生氣', '不適'];
this.acts = { heart: '感受心跳', breathe: '同步呼吸', workout: '一起運動', date: '約會紀錄' };
this.data = __DATA__;
this.timers = new Set();
this.loops = {};
this.rhythm = {};
this.kept = [];
this.holdIds = [];
this.acc = 0;
this.lastStep = 0;
this.skip = false;
this.count = 0;
this.m = this.fresh();
this.state = { t: 0 };
this.h = { L: this.handlers('L'), R: this.handlers('R') };
this.panel = {
worn: () => this.mode('worn'), app: () => this.mode('app'), quiet: () => this.mode('quiet'), offline: () => this.mode('offline'),
nudge: () => this.nudge(), morning: () => this.morning(), sound: () => this.toggleSound(), reset: () => this.reset()
};
this.listeners = {
pointerdown: (e) => this.down(e), pointermove: (e) => this.move(e), pointerup: (e) => this.up(e),
pointercancel: (e) => this.up(e), wheel: (e) => this.wheel(e)
};
this.rootRef = (el) => { this.root = el; };
}
fresh() {
const side = (view) => ({
view, prev: view, page: 0, taps: [], status: '', got: 0, gotTxt: '', pulse: 0, sent: 0, spin: 0, buzz: 0, mood: 1, oMood: '',
act: '', phase: '', n: null, info: { t: '', s: '' }, strokes: [], ink: 0, drawn: [], at: 0, rec: 0, play: -1, prog: 0, feel: false, metric: 0
});
return {
mode: 'worn', sound: false, cap: '點左邊的錶面，碰小滿一下', held: 0, dawn: false, sec: 0, cheer: '',
fly: { k: 0, dir: 1, ms: 0, part: '' },
beat: { L: [66, 66, 65, 64, 63, 64, 65, 66, 66, 65, 64, 64, 64], R: [70, 71, 71, 73, 75, 76, 74, 73, 71, 72, 74, 73, 72] },
L: side('app'), R: side('face')
};
}
handlers(i) {
const go = (fn) => () => { if (!this.skip) { fn(); this.draw(); } };
const view = (v) => go(() => { this.m[i].view = v; });
const out = {
tap: go(() => this.tap(i)), open: go(() => { this.m[i].view = 'app'; this.m[i].page = 0; }), crown: () => { this.crown(i); this.draw(); }, back: go(() => this.back(i)),
mood: view('mood'), doodle: go(() => { this.m[i].view = 'doodle'; this.m[i].strokes = []; }), voice: go(() => this.record(i, 'voice')), clip: go(() => this.record(i, 'clip')),
sendMood: go(() => this.sendMood(i)), sendDoodle: go(() => this.sendDoodle(i)), sendRec: go(() => this.sendRec(i)), undo: go(() => { this.m[i].strokes = this.m[i].strokes.slice(0, -1); }),
a: go(() => this.answer(i, 'a')), b: go(() => this.answer(i, 'b')), stop: go(() => this.stop(i)), cheer: go(() => this.cheer(i)), sleep: view('sleep'),
feelKey: (e) => { if (e && e.detail === 0) { if (this.m[i].feel) this.feelEnd(i); else this.feelStart(i); this.draw(); } }
};
Object.keys(this.acts).forEach((k) => { out[k] = go(() => this.invite(i, k)); });
this.words.forEach((w, n) => { out['pick' + n] = go(() => { this.m[i].mood = n; }); });
[0, 1, 2].forEach((n) => { out['ink' + n] = go(() => { this.m[i].ink = n; }); });
[0, 1, 2, 3, 4, 5, 6].forEach((n) => { out['metric' + n] = go(() => { this.m[i].metric = n; this.m[i].view = 'trend'; }); });
return out;
}
componentDidMount() {
Object.keys(this.listeners).forEach((k) => document.addEventListener(k, this.listeners[k], { passive: false }));
}
componentWillUnmount() {
Object.keys(this.listeners).forEach((k) => document.removeEventListener(k, this.listeners[k]));
this.quietDown();
cancelAnimationFrame(this.raf);
}
draw() {
if (this.raf) return;
this.raf = requestAnimationFrame(() => { this.raf = 0; this.count += 1; this.setState({ t: this.count }); });
}
later(ms, fn) {
const id = setTimeout(() => { this.timers.delete(id); fn(); this.draw(); }, ms);
this.timers.add(id);
return id;
}
drop(id) { clearTimeout(id); this.timers.delete(id); }
every(key, ms, fn) {
clearInterval(this.loops[key]);
this.loops[key] = setInterval(() => { fn(); this.draw(); }, ms);
}
quietDown() {
this.timers.forEach((id) => clearTimeout(id));
this.timers.clear();
Object.keys(this.loops).forEach((k) => clearInterval(this.loops[k]));
}
reset() {
const sound = this.m.sound;
this.quietDown();
this.rhythm = {};
this.kept = [];
this.m = this.fresh();
this.m.sound = sound;
this.draw();
}
other(i) { return i === 'L' ? 'R' : 'L'; }
say(text) { this.m.cap = text; }
busy(v) { return ['hands', 'heart', 'breathe', 'workout', 'date'].includes(v); }
home(i) { return i === 'R' && this.m.mode !== 'app' ? 'face' : 'app'; }
note(i, text, ms) {
const a = this.m[i];
a.status = text;
this.drop(a.noteId);
a.noteId = this.later(ms || 3200, () => { a.status = ''; });
}
fly(i, ms, part) { this.m.fly = { k: this.m.fly.k + 1, dir: i === 'L' ? 1 : -1, ms, part: part || '' }; }
buzz(i, kind) {
this.m[i].buzz += 1;
this.tone(kind);
}
toggleSound() {
this.m.sound = !this.m.sound;
if (this.m.sound) this.tone('notif');
this.draw();
}
tone(kind) {
if (!this.m.sound) return;
const Ctx = window.AudioContext || window.webkitAudioContext;
if (!Ctx) return;
if (!this.audio) this.audio = new Ctx();
const c = this.audio, hit = (at, hz, vol) => {
const o = c.createOscillator(), g = c.createGain(), t = c.currentTime + at;
o.frequency.setValueAtTime(hz, t);
o.frequency.exponentialRampToValueAtTime(45, t + 0.09);
g.gain.setValueAtTime(vol, t);
g.gain.exponentialRampToValueAtTime(0.001, t + 0.13);
o.connect(g);
g.connect(c.destination);
o.start(t);
o.stop(t + 0.15);
};
if (kind === 'beat') { hit(0, 120, 0.6); hit(0.17, 95, 0.4); } else if (kind === 'notif') { hit(0, 210, 0.5); hit(0.14, 210, 0.5); } else hit(0, 180, 0.5);
}
tap(i) {
const a = this.m[i], now = performance.now();
let r = this.rhythm[i];
if (!r) { r = { t0: now, taps: [], id: 0 }; this.rhythm[i] = r; }
const t = (now - r.t0) / 1000;
if (t > 6 || r.taps.length >= 24) return;
this.drop(r.id);
r.taps.push(t);
a.taps = r.taps.slice();
a.status = '';
a.gotTxt = '';
this.tone('tap');
r.id = this.later(800, () => {
this.rhythm[i] = null;
a.taps = [];
a.sent += 1;
a.spin += 360;
this.note(i, '已送出');
this.deliver(i, { kind: 'touch', taps: r.taps });
});
}
deliver(i, msg) {
const j = this.other(i), name = this.names[j], mode = j === 'R' ? this.m.mode : 'worn', open = this.m[j].view !== 'face';
if (mode === 'quiet' || mode === 'offline') {
this.fly(i, 900, 'h');
if (msg.live) {
this.later(1000, () => this.tell(i, mode === 'quiet' ? name + '在安靜時段' : name + '沒有網路', '晚點再一起', 2400, 'app'));
return;
}
this.kept.push(msg);
this.m.held = this.kept.length;
this.say(mode === 'quiet' ? '先收著，不吵醒小滿' : '先收著，小滿連上網路就送');
this.later(900, () => this.note(i, mode === 'quiet' ? '早上才送到' : '等' + name + '上線', 6000));
return;
}
const ms = open ? 400 : 1400;
this.fly(i, ms);
this.say(open ? 'App 開著：不到半秒' : '沒開 App：約 1 到 2 秒');
this.later(ms, () => this.arrive(j, msg));
}
arrive(j, msg) {
const i = this.other(j), b = this.m[j], who = this.names[i];
if (msg.kind !== 'invite' && msg.kind !== 'later') {
b.got += 1;
this.later(300, () => this.note(i, '已送達'));
}
if (msg.kind === 'touch') {
if (b.view === 'app' && b.page === 0) this.feelNow(j, msg.taps, who + '碰了你');
else if (this.busy(b.view)) this.feelNow(j, msg.taps, '');
else this.notify(j, { kind: 'touch', title: who + '碰了你', sub: msg.taps.length > 1 ? '剛剛・敲了 ' + msg.taps.length + ' 下' : '剛剛', taps: msg.taps, a: '回碰', b: '感受' });
} else if (msg.kind === 'mood') {
b.oMood = msg.word;
this.notify(j, { kind: 'mood', title: msg.word, sub: who + '的心情・剛剛', at: msg.at, a: '回碰', b: '知道了' });
} else if (msg.kind === 'doodle') {
this.notify(j, { kind: 'doodle', strokes: msg.strokes, a: '回碰', b: '重播' });
} else if (msg.kind === 'voice') {
this.notify(j, { kind: 'voice', title: '語音 0:' + String(msg.sec).padStart(2, '0'), sub: who + '・剛剛', sec: msg.sec, a: '播放', b: '回碰' });
} else if (msg.kind === 'clip') {
this.notify(j, { kind: 'clip', title: '15 秒心跳', sub: who + '・64 BPM', taps: msg.taps, a: '感受', b: '回碰' });
} else if (msg.kind === 'invite') {
this.notify(j, { kind: 'invite', act: msg.act, title: this.acts[msg.act], sub: who + '邀你一起', a: '一起', b: '晚點' });
} else if (msg.kind === 'later' && b.view === 'wait') {
this.tell(j, who + '晚點找你', '不急', 2400, 'app');
}
}
notify(j, n) {
const b = this.m[j];
if (b.view !== 'notif' && b.view !== 'drawn') b.prev = b.view === 'face' ? 'face' : b.view === 'info' ? this.home(j) : 'app';
clearInterval(this.loops['rec' + j]);
b.view = n.kind === 'doodle' ? 'drawn' : 'notif';
b.n = n;
b.play = -1;
b.prog = 0;
this.buzz(j, 'notif');
if (n.kind === 'doodle') this.replay(j);
}
tell(i, t, s, ms, next) {
const a = this.m[i];
a.view = 'info';
a.info = { t, s };
this.later(ms, () => { if (a.view === 'info') a.view = next; });
}
feelNow(j, taps, text) {
const b = this.m[j], last = taps[taps.length - 1];
taps.forEach((t) => this.later(t * 1000, () => { this.buzz(j, 'tap'); b.pulse += 1; if (text) b.gotTxt = text; }));
if (text) this.later(last * 1000 + 2200, () => { b.gotTxt = ''; });
}
answer(j, which) {
const b = this.m[j], n = b.n, label = n[which];
if (label === '回碰') {
b.sent += 1;
this.tell(j, '已回碰', this.names[this.other(j)], 1500, b.prev);
this.deliver(j, { kind: 'touch', taps: [0] });
} else if (label === '感受') this.playTaps(j);
else if (label === '播放') this.playVoice(j);
else if (label === '重播') this.replay(j);
else if (label === '一起') { this.fly(j, 400); this.later(400, () => this.begin(n.act)); }
else if (label === '晚點') { b.view = b.prev; this.deliver(j, { kind: 'later' }); }
else b.view = b.prev;
}
playTaps(j) {
const b = this.m[j], n = b.n, taps = n.felt || n.taps;
(b.playIds || []).forEach((id) => this.drop(id));
b.playIds = taps.map((t, k) => this.later(t * 1000, () => { b.play = k; this.buzz(j, n.kind === 'clip' ? 'beat' : 'tap'); }));
b.playIds.push(this.later(taps[taps.length - 1] * 1000 + 600, () => { b.play = -1; }));
}
playVoice(j) {
const b = this.m[j], sec = b.n.sec;
b.prog = 0;
this.every('voice' + j, 50, () => {
b.prog += 0.05 / sec;
if (b.prog >= 1) { b.prog = 1; clearInterval(this.loops['voice' + j]); }
});
}
replay(j) {
const b = this.m[j];
b.drawn = b.n.strokes;
b.at = 0;
const last = b.drawn[b.drawn.length - 1].p, end = last[last.length - 1][2];
this.every('draw' + j, 40, () => {
b.at += Math.max(40, end / 90);
if (b.at >= end) { b.at = end; clearInterval(this.loops['draw' + j]); }
});
}
crown(i) {
const a = this.m[i];
if (this.busy(a.view)) { this.stop(i, 'face'); return; }
if (a.view === 'wait') this.giveUp(i);
clearInterval(this.loops['rec' + i]);
a.view = 'face';
}
back(i) {
if (this.m[i].view === 'wait') this.giveUp(i);
clearInterval(this.loops['rec' + i]);
this.m[i].view = 'app';
}
giveUp(i) {
const b = this.m[this.other(i)];
if (b.view === 'notif' && b.n.kind === 'invite') b.view = b.prev;
}
sent(i, label, msg) {
this.m[i].sent += 1;
this.m[i].page = 0;
this.tell(i, '已送出', label, 1300, 'app');
this.deliver(i, msg);
}
sendMood(i) {
const n = ((this.m[i].mood % 12) + 12) % 12;
this.sent(i, '心情：' + this.words[n], { kind: 'mood', word: this.words[n], at: n });
}
sendDoodle(i) {
const strokes = this.m[i].strokes;
if (!strokes.length) return;
let clock = 0, prev = strokes[0].p[0][2];
const even = strokes.map((s) => ({ c: s.c, p: s.p.map((q) => { clock += Math.min(260, q[2] - prev); prev = q[2]; return [q[0], q[1], clock]; }) }));
this.sent(i, '塗鴉', { kind: 'doodle', strokes: even });
}
record(i, kind) {
const a = this.m[i], max = kind === 'voice' ? 30 : 15;
a.view = kind;
a.rec = 0;
this.every('rec' + i, 100, () => {
a.rec = Math.min(max, a.rec + (kind === 'voice' ? 0.1 : 0.3));
if (a.rec >= max) clearInterval(this.loops['rec' + i]);
});
}
sendRec(i) {
const a = this.m[i], kind = a.view;
clearInterval(this.loops['rec' + i]);
if (kind === 'voice') this.sent(i, '語音', { kind, sec: Math.max(1, Math.round(a.rec)) });
else this.sent(i, '15 秒心跳', { kind, taps: Array.from({ length: 16 }, (_, k) => k * 0.9375) });
}
invite(i, act) {
this.m[i].act = act;
this.m[i].view = 'wait';
this.deliver(i, { kind: 'invite', act, live: true });
}
begin(act) {
this.m.sec = 0;
this.m.cheer = '';
['L', 'R'].forEach((i) => { this.m[i].view = act; this.m[i].act = act; this.m[i].feel = false; });
this.say({ heart: '心率約每 5 秒更新一次', breathe: '兩支手錶用同一個時間', workout: '各自運動，看得到彼此', date: '只在你們按下開始後記錄' }[act]);
this.every('sec', 1000, () => {
this.m.sec += 1;
if ((act === 'heart' || act === 'workout') && this.m.sec % 5 === 0) {
['L', 'R'].forEach((i) => {
if (this.m[i].feel) return;
const v = this.m.beat[i], mid = i === 'L' ? 65 : 73, next = Math.round(v[v.length - 1] + (mid - v[v.length - 1]) * 0.35 + (Math.random() * 6 - 3));
this.m.beat[i] = v.slice(1).concat(next);
});
}
});
}
time(s) { return Math.floor(s / 60) + ':' + String(Math.floor(s % 60)).padStart(2, '0'); }
stop(i, to) {
const label = this.m[i].view === 'hands' ? '牽了 ' : '一起 ', t = label + this.time(this.m.sec);
clearInterval(this.loops.sec);
clearInterval(this.loops.hold);
['L', 'R'].forEach((k) => {
clearInterval(this.loops['feel' + k]);
if (this.busy(this.m[k].view)) this.tell(k, t, k === i ? '' : this.names[i] + (label === '牽了 ' ? '放開了' : '先結束了'), 2200, k === i && to ? to : this.home(k));
});
}
cheer(i) {
const j = this.other(i);
this.fly(i, 400);
this.later(400, () => { this.buzz(j, 'notif'); this.m[j].cheered = this.names[i] + '幫你打氣'; this.later(2200, () => { this.m[j].cheered = ''; }); });
}
holdStart(i) {
const a = this.m[i], j = this.other(i), b = this.m[j], mode = j === 'R' ? this.m.mode : 'worn', open = b.view !== 'face';
a.view = 'hands';
a.phase = 'alone';
this.m.sec = 0;
this.tone('tap');
if (mode === 'quiet' || mode === 'offline') {
this.fly(i, 900, 'h');
this.holdIds = [this.later(1400, () => { a.phase = 'none'; })];
return;
}
const ms = open ? 400 : 1400;
this.fly(i, ms);
this.say('等' + this.names[j] + '也按住');
this.holdIds = [this.later(ms, () => { b.view = 'hands'; b.phase = 'ask'; this.buzz(j, 'notif'); }), this.later(ms + 1700, () => {
a.phase = 'both';
b.phase = 'both';
this.say('示範：' + this.names[j] + '也按住了');
const both = () => { this.buzz('L', 'soft'); this.buzz('R', 'soft'); };
both();
this.every('sec', 1000, () => { this.m.sec += 1; });
this.every('hold', 1600, both);
})];
}
holdEnd(i) {
const a = this.m[i], j = this.other(i);
this.holdIds.forEach((id) => this.drop(id));
if (a.phase === 'both') { this.stop(i); return; }
a.view = 'app';
if (this.m[j].view === 'hands') this.m[j].view = this.home(j);
}
feelStart(i) {
const v = this.m.beat[this.other(i)];
this.m[i].feel = true;
this.buzz(i, 'beat');
this.every('feel' + i, 60000 / v[v.length - 1], () => this.buzz(i, 'beat'));
}
feelEnd(i) {
clearInterval(this.loops['feel' + i]);
this.m[i].feel = false;
}
find(e, key) {
const path = e.composedPath();
if (this.root && !path.includes(this.root)) return null;
return path.find((n) => n.dataset && n.dataset[key] !== undefined);
}
spot(e, el) {
const r = el.getBoundingClientRect(), q = (v) => Math.round(v * 10) / 10;
return [q(((e.clientX - r.left) / r.width) * 416), q(((e.clientY - r.top) / r.height) * 496), e.timeStamp];
}
down(e) {
const el = this.find(e, 'w');
if (!el || e.button > 0) return;
this.used = true;
const i = el.dataset.w, hold = this.find(e, 'hold'), pad = this.find(e, 'pad');
this.press = { i, x: e.clientX, y: e.clientY, moved: false, held: false, hold: hold ? hold.dataset.hold : '', pad };
if (pad) {
const a = this.m[i];
a.strokes = a.strokes.concat({ c: a.ink, p: [this.spot(e, pad)] });
this.draw();
} else if (this.press.hold === 'feel') {
this.press.held = true;
this.feelStart(i);
this.draw();
} else if (this.press.hold === 'dial' && !this.rhythm[i]) {
const press = this.press;
press.id = this.later(600, () => { press.held = true; this.holdStart(i); });
}
}
move(e) {
const p = this.press;
if (!p) return;
if (p.pad) {
const s = this.m[p.i].strokes, line = s[s.length - 1].p, q = this.spot(e, p.pad), z = line[line.length - 1];
if (Math.hypot(q[0] - z[0], q[1] - z[1]) > 3) { line.push(q); this.draw(); }
} else if (!p.held && Math.hypot(e.clientX - p.x, e.clientY - p.y) > 14) {
p.moved = true;
this.drop(p.id);
}
}
up(e) {
const p = this.press;
if (!p) return;
this.press = null;
this.drop(p.id);
if (p.pad) return;
const dx = e.clientX - p.x, dy = e.clientY - p.y;
if (p.held) {
if (p.hold === 'dial') this.holdEnd(p.i); else this.feelEnd(p.i);
} else if (p.moved && Math.abs(dy) > 30 && Math.abs(dy) > Math.abs(dx)) this.step(p.i, dy < 0 ? 1 : -1);
if (p.held || p.moved) {
this.skip = true;
setTimeout(() => { this.skip = false; }, 90);
this.draw();
}
}
wheel(e) {
const el = this.find(e, 'w');
if (!el) return;
if (this.used) e.preventDefault();
const i = el.dataset.w, now = performance.now(), mood = this.m[i].view === 'mood';
if (now - this.lastStep > 400) this.acc = 0;
this.acc += e.deltaY;
if (now - this.lastStep < (mood ? 90 : 320) || Math.abs(this.acc) < 24) return;
this.lastStep = now;
this.step(i, this.acc > 0 ? 1 : -1);
this.acc = 0;
this.draw();
}
step(i, d) {
const a = this.m[i];
if (a.view === 'app') a.page = Math.max(0, Math.min(4, a.page + d));
else if (a.view === 'mood') a.mood += d;
}
mode(x) {
const R = this.m.R;
if (this.busy(R.view)) this.stop('R');
if (this.m.L.view === 'wait') this.m.L.view = 'app';
this.m.mode = x;
R.view = x === 'app' ? 'app' : 'face';
R.page = 0;
this.say({ worn: '小滿戴著手錶，沒開 App', app: '小滿正看著你的錶盤', quiet: '小滿設定的安靜時段', offline: '小滿的手錶沒有網路' }[x]);
if (x !== 'quiet' && x !== 'offline' && this.kept.length) {
const list = this.kept.splice(0);
this.m.held = 0;
this.fly('L', 700, 'r');
list.forEach((msg, n) => this.later(700 + n * 2600, () => this.arrive('R', msg)));
}
this.draw();
}
morning() {
const list = this.kept.splice(0), n = list.length;
this.m.dawn = true;
this.m.mode = 'worn';
this.m.held = 0;
this.say('早上 7:32，昨晚的一次給');
this.later(1700, () => {
this.fly('L', 700, 'r');
this.later(700, () => {
this.notify('R', { kind: 'morning', title: '早安', sub: '昨晚阿樹傳了 ' + n + ' 次', taps: list.map((_, k) => 0.05 + k * 0.095), felt: list.map((_, k) => k * 0.5), a: '回碰', b: '感受' });
this.note('L', '已送達');
});
});
this.draw();
}
nudge() {
this.m.R.sent += 1;
this.deliver('R', { kind: 'touch', taps: [0, 0.32, 0.64] });
this.draw();
}
lines(list, c, until) {
return list.filter((s) => s.c === c).map((s) => {
const p = until === undefined ? s.p : s.p.filter((q) => q[2] <= until);
return p.length ? 'M' + p.map((q) => q[0] + ' ' + q[1]).join(' L') + (p.length === 1 ? ' l0.1 0' : '') : '';
}).join(' ');
}
side(i) {
const m = this.m, a = m[i], j = this.other(i), v = a.view, app = v === 'app', C = '#F4EBD3', M = '#9DBBC5', D = '#3E6470', RED = '#F0442E', r1 = (x) => Math.round(x * 10) / 10;
const hour = { L: 22.15, R: 23.15 }, shift = m.dawn ? 8.38 : 0, ang = (h) => r1((h / 24) * 360), clocks = m.dawn ? { L: '06:32', R: '07:32' } : { L: '22:09', R: '23:09' };
const n = a.n || { taps: [] }, taps = n.taps || [], small = n.kind === 'clip', kinds = { touch: 1, clip: 1, morning: 1 };
const span = (t) => Math.max(1.6, (t[t.length - 1] || 0) + 0.3), moodN = ((a.mood % 12) + 12) % 12;
const mine = m.beat[i], theirs = m.beat[j], X = (k) => r1(76 + k * 24.6), Y = (b) => r1(334 - (b - 60) * 5.4), line = (b) => 'M' + b.map((q, k) => X(k) + ' ' + Y(q)).join(' L');
const max = v === 'voice' ? 30 : 15, part = a.rec / max, both = a.phase === 'both', turn = m.sec * 6;
const w = this.data[j][a.metric], lo = Math.min(...w.week), hi = Math.max(...w.week), wx = (k) => r1(60 + k * 49), wy = (q) => r1(330 - ((q - lo) / (hi - lo)) * 110);
const out = Object.assign({}, this.h[i], {
face: v === 'face', p0: app && a.page === 0, p1: app && a.page === 1, p2: app && a.page === 2, p3: app && a.page === 3, p4: app && a.page === 4, pages: app,
isMood: v === 'mood', isDoodle: v === 'doodle', isDrawn: v === 'drawn', isVoice: v === 'voice', isClip: v === 'clip', isWait: v === 'wait', isHands: v === 'hands', isHeart: v === 'heart', isBreathe: v === 'breathe',
isWorkout: v === 'workout', isDate: v === 'date', isNotif: v === 'notif', isInfo: v === 'info', isSleep: v === 'sleep', isTrend: v === 'trend',
clock: clocks[i], otherClock: clocks[j], top: m.mode === 'quiet' && i === 'R' ? '安靜時段' : m.mode === 'offline' && i === 'R' ? '沒有網路' : m.dawn ? '12 月 27 日 週日' : '12 月 26 日 週六', dim: m.mode === 'quiet' && i === 'R' ? 0.62 : 0,
shake: a.buzz ? 'shake' + (a.buzz % 2) + ' .34s ease-out' : 'none', rip: a.buzz ? 'rip' + (a.buzz % 2) + ' .8s ease-out' : 'none',
oA: ang(hour[j] + shift), mA: ang(hour[i] + shift) + a.spin, sentO: a.sent ? 1 : 0, gotO: a.got ? 1 : 0,
cTap: a.taps.length > 0, cGot: !a.taps.length && !!a.gotTxt, cNum: !a.taps.length && !a.gotTxt, gotTxt: a.gotTxt, pulse: 'pulse' + (a.pulse % 2) + ' .5s ease-out',
sub: a.status || (i === 'L' ? '3 分鐘前' : '1 分鐘前'), subC: a.status ? C : M, tapN: a.taps.length, dots: a.taps.map((t) => ({ x: r1(9 + (t / span(a.taps)) * 162) })),
oMood: a.oMood || (i === 'L' ? '平靜' : '專心'),
moodA: a.mood * 30, moodWord: this.words[moodN],
dc: this.lines(a.strokes, 0), dr: this.lines(a.strokes, 1), db: this.lines(a.strokes, 2), blank: !a.strokes.length,
rc: this.lines(a.drawn, 0, a.at), rr: this.lines(a.drawn, 1, a.at), rb: this.lines(a.drawn, 2, a.at),
recT: this.time(a.rec), recA: r1(part * 360), recDash: r1(part * 2 * Math.PI * 128) + ' 2000',
act: this.acts[a.act] || '',
hT: both ? '牽著' : a.phase === 'ask' ? this.names[j] + '想牽手' : a.phase === 'none' ? '收不到' : '等' + this.names[j], hS: both ? this.time(m.sec) : a.phase === 'ask' ? '按住螢幕' : a.phase === 'none' ? this.names[j] + '晚點才看得到' : '也按住螢幕', hF: a.phase === 'ask' ? '' : '放開就結束',
meA: both ? turn + 2.6 : a.phase === 'ask' ? 180 : 0, otA: both ? turn - 2.6 : a.phase === 'ask' ? 0 : 180, arcO: both && m.sec > 3 ? 1 : 0, meO: a.phase === 'ask' ? 0.3 : 1, otO: both || a.phase === 'ask' ? 1 : 0.3, hD1: both ? r1((m.sec / 60) * 2 * Math.PI * 142) + ' 2000' : '0 2000', hD2: both ? r1((m.sec / 60) * 2 * Math.PI * 128) + ' 2000' : '0 2000',
hrO: theirs[12], hrM: mine[12], pO: line(theirs), pM: line(mine), yO: Y(theirs[12]), yM: Y(mine[12]), feelT: a.feel ? '感受中' : '按住感受', feelS: a.feel ? '量測暫停' : '60 秒前', beatO: r1(60 / theirs[12]) + 's', beatM: r1(60 / mine[12]) + 's',
hrRunO: theirs[12] + 62, hrRunM: mine[12] + 62, kmO: ((i === 'L' ? 2.41 : 2.21) + m.sec * 0.0022).toFixed(2), kmM: ((i === 'L' ? 2.21 : 2.41) + m.sec * 0.0022).toFixed(2), runT: this.time(1104 + m.sec), cheerT: a.cheered || '一起運動',
dateT: '0:' + String(Math.floor(m.sec / 60)).padStart(2, '0') + ':' + String(m.sec % 60).padStart(2, '0'),
nT: n.title, nS: n.sub, nA: n.a, nB: n.b, nLine: !!kinds[n.kind], nMood: n.kind === 'mood', nVoice: n.kind === 'voice', nMeet: n.kind === 'invite', nMoodX: r1(14 + (n.at || 0) * 27.3), nL: n.kind === 'morning' ? '23:00' : '', nR: n.kind === 'morning' ? '07:30' : '',
nDots: taps.map((t, k) => { const size = k === a.play ? (small ? 24 : 34) : small ? 13 : 22; return { x: r1(n.kind === 'morning' ? 14 + t * 300 : 14 + (t / span(taps)) * 300), z: size, g: -size / 2, o: a.play < 0 || k <= a.play ? 1 : 0.35 }; }), nW: r1(a.prog * 328),
iT: a.info.t, iS: a.info.s,
wName: w.name, wVal: w.val, wUnit: w.unit, wAge: w.age, wPath: 'M' + w.week.map((q, k) => wx(k) + ' ' + wy(q)).join(' L'), wY: wy(w.week[6]), wHi: w.hi, wLo: w.lo
});
[0, 1, 2, 3, 4].forEach((k) => { out['d' + k] = a.page === k ? C : D; });
this.words.forEach((_, k) => { out['m' + k] = k === moodN ? C : M; });
[0, 1, 2].forEach((k) => { out['i' + k] = a.ink === k ? C : 'transparent'; });
return out;
}
renderVals() {
const m = this.m, F = m.fly, dark = '#17323D', pick = (x) => (m.mode === x ? { bg: dark, fg: '#F4EBD3', on: true } : { bg: 'transparent', fg: dark, on: false });
return Object.assign({}, this.panel, {
rootRef: this.rootRef, cap: m.cap, isHeld: m.held > 0 && m.mode === 'quiet', soundOn: m.sound, soundT: m.sound ? '聲音：開' : '聲音：關',
flyA: F.k ? 'fly' + (F.dir > 0 ? 'R' : 'L') + F.part + (F.k % 2) + ' ' + F.ms + 'ms cubic-bezier(.4,0,.5,1) both' : 'none', flyO: F.k ? 1 : 0,
mWorn: pick('worn'), mApp: pick('app'), mQuiet: pick('quiet'), mOffline: pick('offline'), L: this.side('L'), R: this.side('R')
});
}