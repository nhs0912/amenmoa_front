import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const script = readFileSync(new URL('../web/amenmoa-pwa.js', import.meta.url), 'utf8');
const week = 7 * 24 * 60 * 60 * 1000;

function installPage({userAgent, installed = false, now = 100000, preferences = new Map(), visit = new Map()} = {}) {
  let guide;
  const timeout = [];
  const intervals = [];
  const windowEvents = {};
  class Element {
    open = false;
    nodes = new Map();
    dataset = {};
    classList = {add() {}, toggle() {}};
    listeners = {};
    querySelector(selector) {
      if (!this.nodes.has(selector)) this.nodes.set(selector, new Element());
      return this.nodes.get(selector);
    }
    setAttribute() {}
    append() {}
    focus() {}
    replaceChildren() {}
    addEventListener(type, handler) { this.listeners[type] = handler; }
    showModal() { this.open = true; }
    close() {
      this.open = false;
      this.listeners.close?.();
    }
    remove() { if (guide === this) guide = undefined; }
  }
  const document = {
    baseURI: 'https://www.amenmoa.com/',
    documentElement: {dataset: {release: 'local'}, lang: 'ko', hasAttribute: () => false},
    body: {append: element => { guide = element; }},
    createElement: () => new Element(),
    addEventListener() {},
    querySelector: () => guide?.open ? guide : null,
  };
  const window = {
    amenmoaCanUpdate: () => true,
    addEventListener: (type, handler) => { windowEvents[type] = handler; },
  };
  const storage = map => ({
    getItem: key => map.get(key) ?? null,
    setItem: (key, value) => map.set(key, value),
    removeItem: key => map.delete(key),
  });
  vm.runInNewContext(script, {
    document, window, URL,
    navigator: {userAgent}, location: {href: document.baseURI},
    matchMedia: () => ({matches: installed}),
    Date: {now: () => now},
    localStorage: storage(preferences), sessionStorage: storage(visit),
    setTimeout: callback => timeout.push(callback),
    setInterval: callback => intervals.push(callback),
  });
  windowEvents.load?.();
  const start = timeout.shift();
  start?.();
  return {
    get guide() { return guide; },
    manual: window.amenmoaInstallApp,
    advanceTo(time) { now = time; intervals.at(-1)(); },
    installed() { windowEvents.appinstalled(); },
  };
}

test('iPhone Chrome starts with Share and snoozes the guide for exactly a week', () => {
  const preferences = new Map();
  const userAgent = 'Mozilla/5.0 (iPhone) CriOS/138.0';
  const page = installPage({userAgent, preferences});
  assert.match(page.guide.querySelector('.guide-intro').textContent, /설정에서 알림을 켜면/);
  assert.match(page.guide.querySelector('.guide-step p').textContent, /Chrome 주소창 오른쪽/);
  page.guide.querySelector('.guide-next').onclick();
  assert.match(page.guide.querySelector('.guide-step p').textContent, /Safari/);
  page.guide.querySelector('.guide-snooze').onclick();
  assert.equal(page.guide, undefined);

  const reopened = installPage({userAgent, now: 100000 + week - 1, preferences});
  assert.equal(reopened.guide, undefined);
  reopened.advanceTo(100000 + week);
  assert.ok(reopened.guide);
});

test('Android Chrome uses its install menu and closing only suppresses the current visit', () => {
  const userAgent = 'Mozilla/5.0 (Linux; Android 16) Chrome/138.0';
  const visit = new Map();
  const page = installPage({userAgent, visit});
  assert.match(page.guide.querySelector('.guide-step p').textContent, /점 세 개/);
  page.guide.querySelector('.guide-next').onclick();
  assert.match(page.guide.querySelector('.guide-step p').textContent, /홈 화면에 추가.*설치/);
  page.guide.querySelector('.guide-dismiss').onclick();
  assert.equal(installPage({userAgent, visit}).guide, undefined);
  page.manual();
  assert.ok(page.guide);
  assert.equal(page.guide.querySelector('.guide-reminder-actions').hidden, undefined);
  assert.ok(installPage({userAgent}).guide);
});

test('installed mobile apps and desktop browsers are not prompted', () => {
  assert.equal(installPage({userAgent: 'iPhone Safari', installed: true}).guide, undefined);
  assert.equal(installPage({userAgent: 'Windows Chrome'}).guide, undefined);
  const preferences = new Map();
  const userAgent = 'Android Chrome';
  installPage({userAgent, preferences}).installed();
  assert.equal(installPage({userAgent, preferences}).guide, undefined);
});
