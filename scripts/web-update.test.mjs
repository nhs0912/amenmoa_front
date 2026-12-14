import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const script = readFileSync(new URL('../web/amenmoa-pwa.js', import.meta.url), 'utf8');
const release = 'b'.repeat(40);

function page(forceUpdate = false) {
  const events = {};
  const intervals = {};
  const state = {safe: true, praying: false, downloads: [], progress: [], redirects: []};
  const listen = (type, callback) => { events[type] = callback; };
  vm.runInNewContext(script, {
    URL,
    location: {href: 'https://www.amenmoa.com/', replace: url => state.redirects.push(url)},
    navigator: {userAgent: 'Safari'},
    window: {
      addEventListener: listen,
      amenmoaCanUpdate: () => state.safe,
      amenmoaShowStartup: value => state.progress.push(value),
    },
    document: {
      baseURI: 'https://www.amenmoa.com/',
      documentElement: {dataset: {release: 'a'.repeat(40)}, hasAttribute: () => state.praying},
      addEventListener: listen,
      querySelector: () => null,
    },
    setInterval: (callback, delay) => { intervals[delay] = callback; },
    fetch: async url => {
      if (url.pathname.endsWith('.json')) {
        return Response.json({release, forceUpdate});
      }
      state.downloads.push(url.href);
      return new Response('main.dart.js?release=' + release, {
        headers: {'Content-Type': 'application/javascript'},
      });
    },
  });
  return {state, events, intervals};
}

test('ordinary update warms scripts once, then switches silently on a safe resume', async () => {
  const {state, events, intervals} = page();
  await events.pageshow({persisted: false});
  await intervals[1800000]();
  assert.equal(state.downloads.length, 3);
  assert.ok(state.downloads.every(url => url.endsWith('?release=' + release)));
  state.safe = false;
  await events.pageshow({persisted: true});
  assert.equal(state.redirects.length, 0);
  state.safe = true;
  await events.visibilitychange();
  assert.equal(state.redirects[0].searchParams.get('amenmoaVersion'), release);
  assert.deepEqual(state.progress, []);
});

test('urgent update waits for prayer and editing, then shows progress once', async () => {
  const {state, events, intervals} = page(true);
  state.praying = true;
  await events.pageshow({persisted: false});
  state.praying = false;
  state.safe = false;
  intervals[5000]();
  assert.equal(state.redirects.length, 0);
  state.safe = true;
  intervals[5000]();
  intervals[5000]();
  assert.equal(state.redirects.length, 1);
  assert.deepEqual(state.progress, [true]);
});
