import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import test from 'node:test';
import vm from 'node:vm';

const inlineScripts = file =>
  [...readFileSync(new URL(file, import.meta.url), 'utf8').matchAll(/<script>(.*?)<\/script>/gs)]
    .map((match) => match[1]);

const [, rootCallback] = inlineScripts('../web/index.html');
const confirmationScripts = inlineScripts('../web/auth/email-confirmed/index.html');
const origin = 'https://www.amenmoa.com';
const landing = origin + '/auth/email-confirmed/';
const code = '642933a4-3f41-4d7a-b600-8f03374750b1';
const attempt = '494f4f7c-0a0a-4974-944b-5a5655e5edc3';
const attemptKey = 'amenmoa.signupAttempt';

function page(url, {storage = new Map(), previousState = null, language = 'ko'} = {}) {
  const location = new URL(url);
  let destination;
  location.replace = (target) => destination = String(target);
  const history = {
    state: previousState,
    replaceState(state, _, path) {
      this.state = state;
      location.href = new URL(path, location.href);
    },
  };
  const elements = {
    title: {textContent: '이메일 인증 안내'},
    detail: {textContent: ''},
    continue: {hidden: true},
    brand: {textContent: '아멘모아'},
    'sign-in': {textContent: '아멘모아에서 로그인하기'},
  };
  const context = vm.createContext({
    URL, URLSearchParams, location, history,
    localStorage: {
      getItem: key => storage.get(key) ?? null,
      setItem: (key, value) => storage.set(key, value),
      removeItem: key => storage.delete(key),
    },
    crypto: {randomUUID: () => attempt},
    window: {},
    navigator: {language},
    document: {documentElement: {}, baseURI: location.origin + '/', getElementById: id => elements[id]},
  });
  return {
    run(scripts) {
      for (const source of scripts) vm.runInContext(source, context);
    },
    get destination() { return destination; },
    elements, location, history, window: context.window,
  };
}

test('a different device shows confirmation without attempting PKCE', () => {
  const receiver = page(landing + '?code=' + code + '&amenmoa_signup=' + attempt);
  receiver.run(confirmationScripts);
  assert.equal(receiver.elements.title.textContent, '이메일 인증이 완료됐어요');
  assert.match(receiver.elements.detail.textContent, /가입을 시작한 기기로/);
  assert.equal(receiver.elements.continue.hidden, true);
  assert.equal(receiver.destination, undefined);
  assert.equal(receiver.location.search, '');

  const refreshed = page(landing, {previousState: receiver.history.state});
  refreshed.run(confirmationScripts);
  assert.equal(refreshed.elements.title.textContent, '이메일 인증이 완료됐어요');
});

test('the landing page uses the app language or the browser language on another device', () => {
  const differentDevice = page(landing + '?code=' + code, {language: 'en-US'});
  differentDevice.run(confirmationScripts);
  assert.equal(differentDevice.elements.title.textContent, 'Your email is verified');
  const storage = new Map([['flutter.appLanguage', '"en"']]);
  const expired = page(landing + '?error_code=otp_expired', {storage});
  expired.run(confirmationScripts);
  assert.equal(expired.elements.title.textContent, 'Check your verification link');
});

test('the initiating browser can explicitly continue signup', () => {
  const storage = new Map();
  const sender = page(origin, {storage});
  sender.run([rootCallback]);
  const redirect = sender.window.amenmoaTrackSignupConfirmationRedirect(landing);
  assert.equal(redirect, landing + '?amenmoa_signup=' + attempt);

  const receiver = page(redirect + '&code=' + code, {storage});
  receiver.run(confirmationScripts);
  assert.equal(receiver.elements.title.textContent, '이메일 인증이 완료됐어요');
  assert.equal(receiver.elements.continue.hidden, false);
  assert.equal(receiver.location.search, '');
  assert.equal(receiver.destination, undefined);

  receiver.elements.continue.onclick();
  assert.equal(receiver.destination, origin + '/?code=' + code);
  assert.equal(storage.has(attemptKey), false);
});

test('an expired link is shown as an error even when a code parameter exists', () => {
  const receiver = page(landing + '?code=' + code + '#error_code=otp_expired');
  receiver.run(confirmationScripts);
  assert.equal(receiver.elements.title.textContent, '인증 링크를 확인해 주세요');
  assert.equal(receiver.elements.continue.hidden, true);
  assert.equal(receiver.location.hash, '');
});

test('opening an unmarked page or malformed code does not display success', () => {
  for (const url of [landing, landing + '?code=invalid']) {
    const receiver = page(url);
    receiver.run(confirmationScripts);
    assert.equal(receiver.elements.title.textContent, '이메일 인증 안내');
    assert.equal(receiver.elements.continue.hidden, true);
  }
});

test('root OAuth code is still available to the app; legacy signup is routed away', () => {
  const oauth = page(origin + '/?code=' + code);
  oauth.run([rootCallback]);
  assert.equal(oauth.location.searchParams.get('code'), code);
  assert.equal(oauth.destination, undefined);

  const legacy = page(origin + '/#type=signup&access_token=example');
  legacy.run([rootCallback]);
  assert.equal(legacy.destination, landing + '#email_confirmation=complete');
  assert.equal(legacy.location.hash, '');
});

test('the development host keeps its exact allowlisted callback URL', () => {
  const development = 'https://amenmoa-dev.duckdns.org';
  const sender = page(development);
  sender.run([rootCallback]);
  const redirect = development + '/auth/email-confirmed/';
  assert.equal(sender.window.amenmoaTrackSignupConfirmationRedirect(redirect), redirect);
});

test('password recovery removes tokens before startup and only hands them over once', () => {
  const callback = origin + '/#type=recovery&access_token=sample&refresh_token=sample';
  const receiver = page(callback);
  receiver.run([rootCallback]);
  assert.equal(receiver.location.hash, '');
  assert.equal(receiver.destination, undefined);
  assert.equal(receiver.window.amenmoaTakePasswordResetUrl(), callback);
  assert.equal(receiver.window.amenmoaTakePasswordResetUrl(), '');
});

test('an expired password reset can be routed separately from other auth callbacks', () => {
  const callback = origin + '/?password_reset=1#error_code=otp_expired';
  const receiver = page(callback);
  receiver.run([rootCallback]);
  assert.equal(receiver.location.href, origin + '/');
  assert.equal(receiver.window.amenmoaTakePasswordResetUrl(), callback);
});

test('email confirmation uses Japanese when selected', () => {
  const storage = new Map([['flutter.appLanguage', '"ja"']]);
  const receiver = page(landing + '?code=' + code, {storage});
  receiver.run(confirmationScripts);
  assert.equal(receiver.elements.title.textContent, 'メールアドレスの認証が完了しました');
});

test('contact confirmation on app origin clears the fragment and consumes the link only once', () => {
  const app = page('https://app.amenmoa.com/#contact_email_token=' + code);
  app.run([rootCallback]);
  assert.equal(app.location.hash, '');
  assert.equal(app.window.amenmoaTakeContactEmailToken(), code);
  assert.equal(app.window.amenmoaTakeContactEmailToken(), '');
});
