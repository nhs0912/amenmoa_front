(() => {
  let installPrompt;
  let registration;
  let registrationPending;
  let deferredRelease;
  let latestRelease;
  let latestReleaseRequired = false;
  let checkingRelease = false;
  const currentRelease = document.documentElement.dataset.release;
  const appVersion = document.documentElement.dataset.version;
  window.amenmoaRelease = () => currentRelease === 'local' ? '' : currentRelease.slice(0, 7);
  window.amenmoaVersion = () => appVersion === 'local' ? '' : appVersion;
  window.amenmoaReleaseRequired = () =>
    latestReleaseRequired && latestRelease !== currentRelease;
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const standalone = () => matchMedia('(display-mode: standalone)').matches ||
    navigator.standalone === true;
  const timerActive = () => document.documentElement.hasAttribute('data-prayer-timer');
  const authCallback = () => new URL(location.href).searchParams.has('code');

  async function fetchLatestRelease() {
    const url = new URL('amenmoa-release.json', document.baseURI);
    url.searchParams.set('check', Date.now().toString());
    const response = await fetch(url, {cache: 'no-store'});
    if (!response.ok) throw new Error('Release check failed');
    const {release, forceUpdate = false} = await response.json();
    if (!/^[a-f0-9]{40}$/.test(release)) throw new Error('Invalid release');
    if (typeof forceUpdate !== 'boolean') throw new Error('Invalid update policy');
    latestRelease = release;
    latestReleaseRequired = forceUpdate;
    return release;
  }

  window.amenmoaCheckRelease = async () => {
    if (currentRelease === 'local') return '';
    try {
      return await fetchLatestRelease();
    } catch (_) {
      return '';
    }
  };

  window.amenmoaApplyLatestRelease = () => {
    if (!latestRelease || latestRelease === currentRelease || timerActive() || authCallback()) {
      return false;
    }
    const target = new URL(location.href);
    target.searchParams.set('amenmoaVersion', latestRelease);
    window.amenmoaShowStartup?.(true);
    location.replace(target);
    return true;
  };

  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    installPrompt = event;
  });

  function dialog(title, description, actions, {mandatory = false} = {}) {
    const currentDialog = document.querySelector('.amenmoa-pwa-dialog[open]');
    if (currentDialog) {
      if (!mandatory || currentDialog.dataset.mandatory === 'true') return false;
      currentDialog.close();
      currentDialog.remove();
    }
    const popup = document.createElement('dialog');
    popup.className = 'amenmoa-pwa-dialog';
    if (mandatory) popup.dataset.mandatory = 'true';
    popup.innerHTML = '<h2 id="amenmoa-pwa-heading"></h2><p></p><footer></footer>';
    popup.setAttribute('aria-labelledby', 'amenmoa-pwa-heading');
    popup.querySelector('h2').textContent = title;
    popup.querySelector('p').textContent = description;
    for (const [text, action, primary] of actions) {
      const button = document.createElement('button');
      button.textContent = text;
      if (primary) button.className = 'primary';
      button.onclick = () => {
        popup.close();
        action();
      };
      popup.querySelector('footer').append(button);
    }
    if (mandatory) popup.addEventListener('cancel', event => event.preventDefault());
    popup.addEventListener('close', () => popup.remove(), {once: true});
    document.body.append(popup);
    popup.showModal();
    return true;
  }

  window.amenmoaInstallApp = () => {
    if (standalone() || document.querySelector('.amenmoa-pwa-dialog[open]')) return;
    let en = document.documentElement.lang === 'en';
    try {
      const selected = JSON.parse(localStorage.getItem('flutter.appLanguage'));
      if (selected === 'en' || selected === 'ko') en = selected === 'en';
    } catch (_) { /* Keep the current app language. */ }
    const t = (ko, english) => en ? english : ko;
    const inApp = /KAKAOTALK|NAVER|Instagram|FBAN|FBAV|Line\//i.test(navigator.userAgent);
    const android = /Android/i.test(navigator.userAgent);
    const browser = ios ? 'Safari' : /Edg/i.test(navigator.userAgent) ? 'Edge' : 'Chrome';
    const steps = [];
    if (inApp || (ios && /CriOS|FxiOS|EdgiOS/i.test(navigator.userAgent))) {
      steps.push({
        surface: t('브라우저에서 열기', 'Open in a browser'),
        title: t(`${browser}에서 아멘모아 열기`, `Open AmenMoa in ${browser}`),
        detail: t('지금 열린 화면의 더보기 메뉴에서 브라우저로 열기를 찾으세요. 메뉴에 없으면 주소를 복사해 브라우저에 붙여넣으세요.',
          'Use the current app’s More menu to open this page in your browser. If that option is missing, copy the link and paste it into your browser.'),
        rows: [['↗', t(`${browser}에서 열기`, `Open in ${browser}`), true]],
        copyLink: true,
      });
    }
    if (ios) {
      steps.push({
        surface: t('Safari 도구 막대', 'Safari toolbar'),
        title: t('공유 버튼 누르기', 'Tap Share'),
        detail: t('주소창 근처에서 네모 위에 화살표가 있는 공유 버튼을 누르세요. 안 보이면 더보기(…)를 열고 ‘공유’를 누르세요.',
          'Tap the square with an upward arrow near the address bar. If it’s hidden, open More (…) and tap Share.'),
        rows: [['•••', t('더보기', 'More')], ['⇧', t('공유', 'Share'), true, 'Share']],
      }, {
        surface: t('Safari 공유 메뉴', 'Safari Share menu'),
        title: t('홈 화면에 추가 선택', 'Choose Add to Home Screen'),
        detail: t('공유 메뉴를 위로 밀어 아래쪽 항목을 보세요. ‘홈 화면에 추가’를 누르세요.',
          'Swipe up in the Share menu to reveal more actions. Tap Add to Home Screen.'),
        rows: [['♧', t('책갈피 추가', 'Add Bookmark')], ['⌕', t('페이지에서 찾기', 'Find on Page')],
          ['+', t('홈 화면에 추가', 'Add to Home Screen'), true, 'Add to Home Screen']],
      }, {
        surface: t('설치 확인 화면', 'Installation confirmation'),
        title: t('오른쪽 위의 추가 누르기', 'Tap Add in the upper-right'),
        detail: t('‘웹 앱으로 열기’가 보이면 켜고, 오른쪽 위에 있는 ‘추가’를 누르세요.',
          'If you see Open as Web App, turn it on. Then tap Add in the upper-right corner.'),
        rows: [['✓', t('웹 앱으로 열기', 'Open as Web App')], ['+', t('추가', 'Add'), true, 'Add']],
      });
    } else {
      steps.push({
        surface: browser,
        title: t(`${browser} 메뉴 열기`, `Open the ${browser} menu`),
        detail: android
          ? t('주소창 옆의 점 세 개(⋮)를 누르세요. 버튼이 화면 아래에 있을 수도 있어요.',
            'Tap the three-dot menu (⋮) near the address bar. It may be at the bottom of your screen.')
          : t('주소 표시줄에 설치 아이콘이 있으면 누르세요. 그 외에는 브라우저 메뉴를 여세요.',
            'If the address bar shows an install icon, click it. You can also open the browser menu.'),
        rows: [['⋮', t('브라우저 메뉴', 'Browser menu'), true]],
      }, {
        surface: t(`${browser} 메뉴`, `${browser} menu`),
        title: t('앱 설치 선택하고 확인', 'Choose Install app and confirm'),
        detail: t('‘앱 설치’ 또는 ‘홈 화면에 추가’를 선택하세요. 설치 확인 창이 나타나면 ‘설치’를 누르세요.',
          'Choose Install app or Add to Home screen. Tap Install if a confirmation appears.'),
        rows: [['+', t('앱 설치 / 홈 화면에 추가', 'Install app / Add to Home screen'), true]],
      });
    }
    steps.push({
      surface: android || ios ? t('홈 화면', 'Home screen') : t('앱 목록', 'Apps'),
      title: t('아멘모아 아이콘 열기', 'Open the AmenMoa icon'),
      detail: t('설치된 아이콘으로 아멘모아를 열고 로그인하세요. 알림을 받으려면 설정에서 ‘알림 켜기’를 누르세요.',
        'Open the installed app and sign in. In Settings, choose Turn on notifications if you’d like to receive alerts.'),
      rows: [[null, t('아멘모아', 'AmenMoa'), true]],
    });

    const guide = document.createElement('dialog');
    guide.className = 'amenmoa-pwa-dialog amenmoa-install-guide';
    guide.lang = en ? 'en' : 'ko';
    guide.setAttribute('aria-labelledby', 'amenmoa-install-heading');
    guide.innerHTML = `
      <header><h2 id="amenmoa-install-heading"></h2><button type="button" class="guide-close">×</button></header>
      <button type="button" class="primary guide-native"></button>
      <div class="guide-step" aria-live="polite">
        <div class="guide-progress"><span class="guide-count"></span><progress></progress></div>
        <h3></h3><p></p>
        <div class="guide-safari-preview" aria-hidden="true">
          <div class="guide-safari-header"><strong></strong><span>amenmoa.com</span></div>
          <ul class="guide-safari-rows"></ul>
        </div>
        <button type="button" class="guide-copy" hidden></button>
      </div>
      <footer><button type="button" class="guide-previous"></button><button type="button" class="primary guide-next"></button></footer>`;
    let step = 0;
    const previous = guide.querySelector('.guide-previous');
    const next = guide.querySelector('.guide-next');
    const native = guide.querySelector('.guide-native');
    const close = guide.querySelector('.guide-close');
    const copy = guide.querySelector('.guide-copy');
    const progress = guide.querySelector('progress');
    const rows = guide.querySelector('.guide-safari-rows');
    guide.querySelector('h2').textContent = t('아멘모아 앱 설치', 'Install AmenMoa');
    close.setAttribute('aria-label', t('설치 안내 닫기', 'Close installation guide'));
    close.onclick = () => guide.close();
    previous.textContent = t('이전', 'Back');
    native.textContent = t('바로 설치', 'Install now');
    progress.max = steps.length;
    progress.setAttribute('aria-label', t('설치 안내 진행률', 'Installation guide progress'));
    copy.onclick = async () => {
      try {
        await navigator.clipboard.writeText(new URL('/', location.href).href);
        copy.textContent = t('주소를 복사했어요', 'Link copied');
      } catch (_) {
        copy.textContent = t('주소창에서 amenmoa.com을 복사해 주세요', 'Copy amenmoa.com from the address bar');
      }
    };

    function renderStep() {
      const {surface, title, detail, rows: menuRows, copyLink} = steps[step];
      const last = step === steps.length - 1;
      guide.querySelector('.guide-count').textContent = t(`${steps.length}단계 중 ${step + 1}단계`, `Step ${step + 1} of ${steps.length}`);
      progress.value = step + 1;
      guide.querySelector('h3').textContent = title;
      guide.querySelector('p').textContent = detail;
      guide.querySelector('.guide-safari-header strong').textContent = surface;
      rows.replaceChildren();
      for (const [icon, label, target, english] of menuRows) {
        const row = document.createElement('li');
        row.classList.toggle('guide-safari-target', Boolean(target));
        const symbol = document.createElement('span');
        symbol.className = 'guide-safari-icon';
        if (icon == null) {
          const image = document.createElement('img');
          image.src = new URL('icons/amenmoa-192.png', document.baseURI);
          image.alt = '';
          symbol.append(image);
        } else if (icon === '⇧') {
          symbol.classList.add('guide-share-icon');
          symbol.textContent = '↑';
        } else {
          symbol.textContent = icon;
        }
        const name = document.createElement('span');
        name.className = 'guide-safari-label';
        name.textContent = label;
        row.append(symbol, name);
        if (!en && english) {
          const translation = document.createElement('small');
          translation.lang = 'en';
          translation.textContent = english;
          name.append(translation);
        }
        if (target) {
          const arrow = document.createElement('span');
          arrow.className = 'guide-arrow';
          arrow.textContent = '➜';
          row.append(arrow);
        }
        rows.append(row);
      }
      previous.hidden = step === 0;
      next.textContent = last ? t('닫기', 'Close') : t('다음 단계', 'Next step');
      native.hidden = !installPrompt || ios || inApp || last;
      copy.hidden = !copyLink;
      copy.textContent = t('아멘모아 주소 복사', 'Copy AmenMoa link');
    }

    previous.onclick = () => {
      step--;
      renderStep();
      if (previous.hidden) next.focus();
    };
    next.onclick = () => {
      if (step === steps.length - 1) {
        guide.close();
      } else {
        step++;
        renderStep();
      }
    };
    native.onclick = async () => {
      const prompt = installPrompt;
      installPrompt = undefined;
      if (!prompt) return;
      next.focus();
      renderStep();
      try {
        const {outcome} = await prompt.prompt();
        if (outcome === 'accepted' && guide.open) {
          step = steps.length - 1;
          renderStep();
        }
      } catch (_) { /* The manual steps are still available. */ }
    };
    guide.addEventListener('close', () => guide.remove(), {once: true});
    renderStep();
    document.body.append(guide);
    guide.showModal();
  };
  window.amenmoaInstallAvailable = () => !standalone();

  async function checkVersion() {
    if (currentRelease === 'local' || checkingRelease || document.hidden ||
        timerActive() || authCallback()) return;
    checkingRelease = true;
    try {
      const release = await fetchLatestRelease();
      const mandatory = latestReleaseRequired;
      if (release === currentRelease ||
          (!mandatory && release === deferredRelease) || timerActive() || authCallback()) return;
      if (mandatory) {
        const english = (() => {
          try { return JSON.parse(localStorage.getItem('flutter.appLanguage')) === 'en'; }
          catch (_) { return false; }
        })();
        dialog(
          english ? 'A required update is needed' : '긴급 업데이트가 필요해요',
          english
            ? 'Install this security or stability update to continue using AmenMoa.'
            : '보안과 안정성을 위한 업데이트예요. 업데이트를 마친 뒤 아멘모아를 계속 이용할 수 있어요.',
          [[english ? 'Update now' : '업데이트하기', () => {
            if (timerActive()) return;
            const target = new URL(location.href);
            target.searchParams.set('amenmoaVersion', release);
            window.amenmoaShowStartup?.(true);
            location.replace(target);
          }, true]],
          {mandatory: true},
        );
        return;
      }
      dialog('아멘모아 새 버전', '새 버전이 준비됐어요. 지금 업데이트하면 이 화면을 다시 열어요.', [
        ['나중에', () => deferredRelease = release],
        ['지금 업데이트', () => {
          if (timerActive()) return;
          const target = new URL(location.href);
          target.searchParams.set('amenmoaVersion', release);
          window.amenmoaShowStartup?.(true);
          location.replace(target);
        }, true],
      ]);
    } catch (_) {
      // Keep the current app usable when offline.
    } finally {
      checkingRelease = false;
    }
  }

  window.amenmoaSetLanguage = language => {
    document.documentElement.lang = language;
    window.caches?.open('amenmoa-preferences')
      .then(cache => cache.put('/amenmoa-language', new Response(language)))
      .catch(() => {});
  };

  window.amenmoaPushStatus = () => {
    if (ios && !standalone()) return 'install';
    if (!window.isSecureContext || !('PushManager' in window) || !('Notification' in window) || !('serviceWorker' in navigator)) return 'unsupported';
    if (Notification.permission === 'denied') return 'denied';
    return registration ? 'ready' : 'loading';
  };

  function initializePushWorker() {
    registrationPending ??= navigator.serviceWorker
      .register(new URL('amenmoa-worker.js', document.baseURI), {updateViaCache: 'none'})
      .then(() => navigator.serviceWorker.ready)
      .then(active => registration = active)
      .catch(error => {
        registrationPending = undefined;
        throw error;
      });
    return registrationPending;
  }

  async function readyPushWorker() {
    if (registration) return registration;
    let timeout;
    try {
      return await Promise.race([
        initializePushWorker(),
        new Promise((_, reject) => {
          timeout = setTimeout(() => reject(new Error('Push worker is not ready')), 8000);
        }),
      ]);
    } finally {
      clearTimeout(timeout);
    }
  }

  function pushKeyBytes(publicKey) {
    const base64 = publicKey.replace(/-/g, '+').replace(/_/g, '/');
    const bytes = Uint8Array.from(atob(base64), char => char.charCodeAt(0));
    if (bytes.length !== 65 || bytes[0] !== 4) throw new Error('Invalid push key');
    return bytes;
  }

  window.amenmoaCurrentPush = async publicKey => {
    const applicationServerKey = pushKeyBytes(publicKey);
    const active = await readyPushWorker();
    const existing = await active.pushManager.getSubscription();
    if (!existing) return '';
    const stored = existing.options?.applicationServerKey;
    // Replace an obsolete subscription before the next tap so that the
    // permission prompt and subscribe call can run on the user's gesture.
    if (stored && !new Uint8Array(stored).every(
        (byte, index, bytes) => bytes.length === applicationServerKey.length && byte === applicationServerKey[index])) {
      await existing.unsubscribe();
      return '';
    }
    return existing.endpoint;
  };

  window.amenmoaPushDetails = async () => {
    if (['install', 'denied', 'unsupported'].includes(window.amenmoaPushStatus())) return '{}';
    const active = await readyPushWorker();
    const subscription = await active.pushManager.getSubscription();
    if (!subscription) return '{}';
    const keys = subscription.toJSON?.().keys ?? {};
    const encode = name => {
      const raw = subscription.getKey?.(name);
      return raw ? btoa(String.fromCharCode(...new Uint8Array(raw)))
        .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '') : '';
    };
    const p256dh = keys.p256dh || encode('p256dh');
    const auth = keys.auth || encode('auth');
    return p256dh && auth ? JSON.stringify({endpoint: subscription.endpoint, p256dh, auth}) : '{}';
  };

  window.amenmoaSubscribePush = async publicKey => {
    if (!registration) return JSON.stringify({error: 'worker'});
    let applicationServerKey;
    try {
      applicationServerKey = pushKeyBytes(publicKey);
    } catch (_) {
      return JSON.stringify({error: 'key'});
    }
    try {
      // On iOS the subscribe call must run directly on the tap. The browser
      // asks for notification permission as part of the subscription.
      const subscription = await registration.pushManager.subscribe({userVisibleOnly: true, applicationServerKey});
      return JSON.stringify({endpoint: subscription.endpoint});
    } catch (error) {
      if (Notification.permission === 'denied') return JSON.stringify({error: 'denied'});
      const dismissed = Notification.permission === 'default' && error?.name === 'NotAllowedError';
      return JSON.stringify({error: dismissed ? 'dismissed' : 'subscribe'});
    }
  };

  window.amenmoaDisablePush = async () => {
    const active = await readyPushWorker();
    const subscription = await active.pushManager.getSubscription();
    if (subscription) await subscription.unsubscribe();
  };

  if (window.isSecureContext && 'serviceWorker' in navigator) {
    initializePushWorker().catch(() => {});
  }
  window.addEventListener('pageshow', checkVersion);
  document.addEventListener('visibilitychange', checkVersion);
  setInterval(checkVersion, 60000);

  window.addEventListener('load', () => {
    setTimeout(() => {
      if (standalone() || timerActive() || authCallback() ||
          !(ios || /Android/.test(navigator.userAgent))) return;
      try {
        if (localStorage.getItem('amenmoa-install-hint')) return;
        localStorage.setItem('amenmoa-install-hint', 'seen');
      } catch (_) { return; }
      const hint = document.createElement('aside');
      hint.className = 'amenmoa-install-hint';
      hint.innerHTML = '<button class="primary"></button><button></button>';
      const [add, close] = hint.querySelectorAll('button');
      const english = document.documentElement.lang === 'en';
      add.textContent = english ? 'Add to Home Screen' : '홈 화면에 추가';
      close.textContent = english ? 'Close' : '닫기';
      add.onclick = () => { hint.remove(); window.amenmoaInstallApp(); };
      close.onclick = () => hint.remove();
      window.addEventListener('appinstalled', () => hint.remove(), {once: true});
      document.body.append(hint);
    }, 10000);
  });
})();
