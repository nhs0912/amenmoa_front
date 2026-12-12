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
    let en = false;
    try {
      en = JSON.parse(localStorage.getItem('flutter.appLanguage')) === 'en';
    } catch (_) { /* Use the app default if preferences are unavailable. */ }
    const t = (ko, english) => en ? english : ko;
    const steps = ios ? [
      ['share', 'Safari', t('공유 버튼 누르기', 'Tap Share'),
        t('Safari에서 공유 버튼을 누르세요. 버튼이 안 보이면 더보기(…)를 열고 ‘공유’를 선택하세요.',
          'Open AmenMoa in Safari and tap Share. If Share is hidden, open More (…) first.')],
      ['add', t('공유 메뉴', 'Share menu'), t('홈 화면에 추가', 'Add to Home Screen'),
        t('공유 메뉴에서 ‘홈 화면에 추가’를 누르세요. 다음 화면에서 ‘웹 앱으로 열기’가 보이면 켜고 ‘추가’를 누르세요.',
          'Scroll the Share menu and select Add to Home Screen. If Open as Web App appears, turn it on, then tap Add.')],
    ] : [
      ['menu', 'Chrome', t('Chrome 메뉴 열기', 'Open the Chrome menu'),
        t('Chrome 주소창 옆의 점 세 개(⋮)를 누르세요.',
          'Tap the three dots (⋮) next to the Chrome address bar.')],
      ['add', 'Chrome', t('앱 설치 또는 홈 화면에 추가', 'Install or add to Home Screen'),
        t('메뉴에서 ‘앱 설치’ 또는 ‘홈 화면에 추가’를 선택하고 설치를 확인하세요.',
          'Choose Install app or Add to Home screen from the menu, then confirm.')],
    ];
    steps.push(['app', t('홈 화면', 'Home screen'), t('아멘모아 아이콘 열기', 'Open AmenMoa'),
      t('홈 화면에서 아멘모아를 여세요. 로그인한 뒤 홈 상단의 종 아이콘을 누르면 모임 초대 알림을 켤 수 있어요.',
        'Open AmenMoa from your home screen. After signing in, tap the bell on Home to enable group invitation alerts.')]);

    const guide = document.createElement('dialog');
    guide.className = 'amenmoa-pwa-dialog amenmoa-install-guide';
    guide.lang = en ? 'en' : 'ko';
    guide.setAttribute('aria-labelledby', 'amenmoa-install-heading');
    guide.innerHTML = `
      <header><h2 id="amenmoa-install-heading"></h2><button type="button" class="guide-close">×</button></header>
      <div class="guide-step" aria-live="polite">
        <small class="guide-count"></small>
        <div class="guide-preview" aria-hidden="true">
          <span class="guide-surface"></span>
          <div class="guide-target"><span class="guide-symbol"></span><span class="guide-target-label"></span></div>
          <span class="guide-arrow">➜</span>
        </div>
        <div class="guide-safari-preview" aria-hidden="true" hidden>
          <div class="guide-safari-header">
            <strong></strong><span>amenmoa.com</span>
          </div>
          <ul class="guide-safari-rows"></ul>
        </div>
        <h3></h3><p></p>
      </div>
      <footer><button type="button" class="guide-previous"></button><button type="button" class="primary guide-next"></button></footer>
      <button type="button" class="guide-native"></button>`;
    let step = 0;
    const previous = guide.querySelector('.guide-previous');
    const next = guide.querySelector('.guide-next');
    const native = guide.querySelector('.guide-native');
    const close = guide.querySelector('.guide-close');
    guide.querySelector('h2').textContent = t('아멘모아 앱 설치', 'Install AmenMoa');
    close.setAttribute('aria-label', t('설치 안내 닫기', 'Close installation guide'));
    close.onclick = () => guide.close();
    previous.textContent = t('이전', 'Back');
    native.textContent = t('Chrome에서 바로 설치', 'Install directly in Chrome');

    const preview = guide.querySelector('.guide-preview');
    const safariPreview = guide.querySelector('.guide-safari-preview');
    const safariRows = guide.querySelector('.guide-safari-rows');
    // These menu labels match the English Safari examples in the guide.
    const safariMenus = {
      share: [
        ['文', 'Translate to English'],
        ['↑', 'Share', t('공유', 'Share')],
        ['⚐', 'Add Bookmark to…'],
        ['⌕', 'Find on Page'],
      ],
      add: [
        ['⚐', 'Add Bookmark to…'],
        ['▤', 'Add to Quick Note'],
        ['⌕', 'Find on Page'],
        ['+', 'Add to Home Screen', t('홈 화면에 추가', 'Add to Home Screen')],
      ],
    };

    function renderStep() {
      const [illustration, surface, title, description] = steps[step];
      guide.dataset.illustration = illustration;
      guide.querySelector('.guide-count').textContent = `${step + 1} / ${steps.length}`;
      const menuRows = ios && safariMenus[illustration];
      preview.hidden = Boolean(menuRows);
      safariPreview.hidden = !menuRows;
      if (menuRows) {
        safariPreview.querySelector('strong').textContent = illustration === 'share'
          ? t('Safari 더보기(…)', 'Safari More (…)') : t('Safari 공유 메뉴', 'Safari Share menu');
        safariRows.replaceChildren();
        for (const [icon, label, target] of menuRows) {
          const row = document.createElement('li');
          row.classList.toggle('guide-safari-target', Boolean(target));
          const symbol = document.createElement('span');
          symbol.className = 'guide-safari-icon';
          symbol.textContent = icon;
          const name = document.createElement('span');
          name.className = 'guide-safari-label';
          name.textContent = target || label;
          row.append(symbol, name);
          if (target) {
            if (!en) {
              const english = document.createElement('small');
              english.lang = 'en';
              english.textContent = label;
              name.append(english);
            }
            const arrow = document.createElement('span');
            arrow.className = 'guide-arrow';
            arrow.textContent = '➜';
            row.append(arrow);
          }
          safariRows.append(row);
        }
      } else {
        preview.querySelector('.guide-surface').textContent = surface;
        const symbol = preview.querySelector('.guide-symbol');
        symbol.textContent = '';
        if (illustration === 'app') {
          const icon = document.createElement('img');
          icon.src = new URL('icons/amenmoa-192.png', document.baseURI);
          icon.alt = '';
          symbol.append(icon);
        } else {
          symbol.textContent = {menu: '⋮', add: '+'}[illustration];
        }
        preview.querySelector('.guide-target-label').textContent = {
          menu: t('메뉴', 'Menu'), add: t('홈 화면에 추가', 'Add to Home Screen'), app: 'AmenMoa',
        }[illustration];
      }
      guide.querySelector('h3').textContent = title;
      guide.querySelector('p').textContent = description;
      previous.hidden = step === 0;
      next.textContent = step === steps.length - 1 ? t('완료', 'Done') : t('다음', 'Next');
      native.hidden = !installPrompt || ios || step === steps.length - 1;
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
