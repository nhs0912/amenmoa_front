import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const html = readFileSync(new URL('../web/index.html', import.meta.url), 'utf8');
const capture = html.match(/<script>\s*(\/\/ The original PWA[\s\S]*?)<\/script>/)[1];

test('the room token survives an OAuth round trip without rewriting the callback', () => {
  const stored = new Map();
  const replaced = [];
  const visit = (hash, search = '') => vm.runInNewContext(capture, {
    location: {pathname: '/', hash, search},
    sessionStorage: {setItem: (key, value) => stored.set(key, value)},
    history: {replaceState: (_, __, url) => replaced.push(url)},
  });
  const invite = 'invite=' + 'a-_'.repeat(14) + 'b';
  visit('#' + invite);
  visit('', '?code=callback');
  visit('#invite=invalid');
  assert.equal(stored.get('amenmoa.discovery'), invite);
  assert.deepEqual(replaced, ['/']);
});

test('HTTPS invite path is cleared before OAuth and takes precedence over the fragment', () => {
  const stored = new Map();
  const replaced = [];
  const visit = (pathname, hash = '') => vm.runInNewContext(capture, {
    location: {pathname, hash, search: ''},
    sessionStorage: {setItem: (key, value) => stored.set(key, value)},
    history: {replaceState: (_, __, url) => replaced.push(url)},
  });
  const token = 'a-_'.repeat(14) + 'b';
  visit('/invite/' + token + '/extra');
  assert.equal(stored.size, 0);
  visit('/invite/' + token, '#start');
  assert.equal(stored.get('amenmoa.discovery'), 'invite=' + token);
  assert.deepEqual(replaced, ['/']);
});
