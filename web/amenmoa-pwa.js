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
  const android = /Android/i.test(navigator.userAgent);
  const iosChrome = ios && /CriOS/i.test(navigator.userAgent);
  const inApp = /KAKAOTALK|NAVER|Instagram|FBAN|FBAV|Line\//i.test(navigator.userAgent);
  const installSnoozeKey = 'amenmoa-install-snooze-until';
  const installDismissedKey = 'amenmoa-install-dismissed';
  const androidInstalledKey = 'amenmoa-android-installed';
  const installSnoozeDuration = 7 * 24 * 60 * 60 * 1000;
  let installSnoozedUntil = 0;
  let installDismissed = false;
  let installedInBrowser = false;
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
    if (android) {
      installedInBrowser = false;
      try { localStorage.removeItem(androidInstalledKey); } catch (_) { /* Storage may be unavailable. */ }
    }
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

  function appLanguage() {
    try {
      const selected = JSON.parse(localStorage.getItem('flutter.appLanguage'));
      if (['ko', 'en', 'ja'].includes(selected)) return selected;
    } catch (_) { /* Use the current document language. */ }
    return document.documentElement.lang;
  }

  function openInstallGuide({recommended = false} = {}) {
    if (standalone() || document.querySelector('.amenmoa-pwa-dialog[open]')) return;
    const language = appLanguage();
    const en = language === 'en';
    const ja = language === 'ja';
    const t = (ko, english, japanese) => ja ? japanese ?? english : en ? english : ko;
    const browser = ios && !iosChrome ? 'Safari' : /Edg/i.test(navigator.userAgent) ? 'Edge' : 'Chrome';
    const steps = [];
    if (inApp || (ios && /FxiOS|EdgiOS/i.test(navigator.userAgent))) {
      steps.push({
        surface: t('브라우저에서 열기', 'Open in a browser', 'ブラウザで開く'),
        title: t(`${browser}에서 아멘모아 열기`, `Open AmenMoa in ${browser}`, `${browser}でアーメンモアを開く`),
        detail: t('지금 열린 화면의 더보기 메뉴에서 브라우저로 열기를 찾으세요. 메뉴에 없으면 주소를 복사해 브라우저에 붙여넣으세요.',
          'Use the current app’s More menu to open this page in your browser. If that option is missing, copy the link and paste it into your browser.'),
        rows: [['↗', t(`${browser}에서 열기`, `Open in ${browser}`), true]],
        copyLink: true,
      });
    }
    if (ios) {
      steps.push({
        surface: t(`${browser} 도구 막대`, `${browser} toolbar`, `${browser}のツールバー`),
        title: t('공유 버튼 누르기', 'Tap Share', '共有ボタンをタップ'),
        detail: iosChrome
          ? t('Chrome 주소창 오른쪽에 있는 공유 버튼(네모 위 화살표)을 누르세요.',
            'Tap Share (the square with an upward arrow) on the right of the Chrome address bar.', 'Chromeのアドレスバー右側にある共有ボタン（上向き矢印）をタップします。')
          : t('Safari 주소창 근처의 공유 버튼(네모 위 화살표)을 누르세요. 안 보이면 더보기(…)에서 ‘공유’를 찾으세요.',
            'Tap Share (the square with an upward arrow) near the Safari address bar. If it’s hidden, look for Share under More (…).', 'Safariのアドレスバーの近くにある共有ボタンをタップします。見つからない場合は「…」から「共有」を選びます。'),
        rows: [['⇧', t('공유', 'Share', '共有'), true, 'Share']],
      }, {
        surface: t(`${browser} 공유 메뉴`, `${browser} Share menu`, `${browser}の共有メニュー`),
        title: t('홈 화면에 추가 선택', 'Choose Add to Home Screen', '「ホーム画面に追加」を選ぶ'),
        detail: iosChrome
          ? t('공유 메뉴를 아래로 스크롤해 ‘홈 화면에 추가’를 누르세요. 항목이 없으면 Safari에서 같은 주소를 열고 공유 버튼을 누르세요.',
            'Scroll down and tap Add to Home Screen. If it’s missing, open the same address in Safari and tap Share.', '共有メニューを下にスクロールして「ホーム画面に追加」をタップします。項目がなければ同じページをSafariで開いて「共有」をタップします。')
          : t('공유 메뉴를 아래로 스크롤해 ‘홈 화면에 추가’를 누르세요.',
            'Scroll down in the Share menu and tap Add to Home Screen.', '共有メニューを下にスクロールして「ホーム画面に追加」をタップします。'),
        rows: [['♧', t('책갈피 추가', 'Add Bookmark', 'ブックマークに追加')], ['⌕', t('페이지에서 찾기', 'Find on Page', 'ページ内検索')],
          ['+', t('홈 화면에 추가', 'Add to Home Screen', 'ホーム画面に追加'), true, 'Add to Home Screen']],
      }, {
        surface: t('설치 확인 화면', 'Installation confirmation', 'インストールの確認'),
        title: t('오른쪽 위의 추가 누르기', 'Tap Add in the upper-right', '右上の「追加」をタップ'),
        detail: t('‘웹 앱으로 열기’가 보이면 켜고, 오른쪽 위에 있는 ‘추가’를 누르세요.',
          'If you see Open as Web App, turn it on. Then tap Add in the upper-right corner.', '「Webアプリとして開く」が表示されたらオンにし、右上の「追加」をタップします。'),
        rows: [['✓', t('웹 앱으로 열기', 'Open as Web App', 'Webアプリとして開く')], ['+', t('추가', 'Add', '追加'), true, 'Add']],
      });
    } else {
      steps.push({
        surface: browser,
        title: t(`${browser} 메뉴 열기`, `Open the ${browser} menu`, `${browser}のメニューを開く`),
        detail: android
          ? t('주소창 옆의 점 세 개(⋮)를 누르세요. 버튼이 화면 아래에 있을 수도 있어요.',
            'Tap the three-dot menu (⋮) near the address bar. It may be at the bottom of your screen.', 'アドレスバーの横にあるメニュー（⋮）をタップします。画面下部にある場合もあります。')
          : t('주소 표시줄에 설치 아이콘이 있으면 누르세요. 그 외에는 브라우저 메뉴를 여세요.',
            'If the address bar shows an install icon, click it. You can also open the browser menu.'),
        rows: [['⋮', t('브라우저 메뉴', 'Browser menu', 'ブラウザのメニュー'), true]],
      }, {
        surface: t(`${browser} 메뉴`, `${browser} menu`),
        title: t('앱 설치 선택하고 확인', 'Choose Install app and confirm', '「インストール」を選んで確認'),
        detail: android
          ? t('‘홈 화면에 추가’ → ‘설치’를 누르세요. 메뉴에 ‘앱 설치’가 바로 보이면 그 항목을 누르세요.',
            'Choose Add to Home screen, then Install. If the menu shows Install app directly, choose it.', '「ホーム画面に追加」から「インストール」をタップします。「アプリをインストール」が直接表示されている場合は、その項目を選びます。')
          : t('‘앱 설치’ 또는 ‘홈 화면에 추가’를 선택하세요. 확인 창에서 ‘설치’를 누르세요.',
            'Choose Install app or Add to Home screen. Confirm with Install.', '「インストール」または「ホーム画面に追加」を選び、確認画面でインストールします。'),
        rows: [['+', t('앱 설치 / 홈 화면에 추가', 'Install app / Add to Home screen', 'インストール／ホーム画面に追加'), true]],
      });
    }
    steps.push({
      surface: android || ios ? t('홈 화면', 'Home screen', 'ホーム画面') : t('앱 목록', 'Apps', 'アプリ一覧'),
      title: t('아멘모아 아이콘 열기', 'Open the AmenMoa icon', 'アーメンモアのアイコンを開く'),
      detail: t('설치된 아이콘으로 아멘모아를 열고 로그인하세요. 알림을 받으려면 설정에서 ‘알림 켜기’를 누르세요.',
        'Open the installed app and sign in. In Settings, choose Turn on notifications if you’d like to receive alerts.', 'ホーム画面のアイコンからアプリを開いてログインします。通知を受け取るには、設定で「通知をオンにする」を選びます。'),
      rows: [[null, t('아멘모아', 'AmenMoa', 'アーメンモア'), true]],
    });

    const guide = document.createElement('dialog');
    guide.className = 'amenmoa-pwa-dialog amenmoa-install-guide';
    guide.lang = language;
    guide.setAttribute('aria-labelledby', 'amenmoa-install-heading');
    guide.innerHTML = `
      <header><h2 id="amenmoa-install-heading"></h2><button type="button" class="guide-close">×</button></header>
      <p class="guide-intro" hidden></p>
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
      <footer><button type="button" class="guide-previous"></button><button type="button" class="primary guide-next"></button></footer>
      <div class="guide-reminder-actions" hidden>
        <button type="button" class="guide-snooze"></button>
        <button type="button" class="guide-dismiss"></button>
      </div>`;
    let step = 0;
    const previous = guide.querySelector('.guide-previous');
    const next = guide.querySelector('.guide-next');
    const native = guide.querySelector('.guide-native');
    const close = guide.querySelector('.guide-close');
    const copy = guide.querySelector('.guide-copy');
    const progress = guide.querySelector('progress');
    const rows = guide.querySelector('.guide-safari-rows');
    guide.querySelector('h2').textContent = t('아멘모아 앱 설치', 'Install AmenMoa', 'アーメンモアをインストール');
    close.setAttribute('aria-label', t('설치 안내 닫기', 'Close installation guide', 'インストールガイドを閉じる'));
    const dismiss = () => {
      if (recommended) {
        installDismissed = true;
        try { sessionStorage.setItem(installDismissedKey, '1'); } catch (_) { /* This page still remembers. */ }
      }
      guide.close();
    };
    close.onclick = dismiss;
    guide.addEventListener('cancel', event => {
      event.preventDefault();
      dismiss();
    });
    if (recommended) {
      const intro = guide.querySelector('.guide-intro');
      intro.textContent = t('아멘모아를 홈 화면에 추가하고 설정에서 알림을 켜면, 앱을 닫아도 새 소식을 받을 수 있어요.',
        'Add AmenMoa to your Home Screen and turn on notifications in Settings to receive alerts even when the app is closed.', 'アーメンモアをホーム画面に追加し、設定で通知をオンにすると、アプリを閉じていてもお知らせを受け取れます。');
      intro.hidden = false;
      guide.querySelector('.guide-reminder-actions').hidden = false;
      const snooze = guide.querySelector('.guide-snooze');
      snooze.textContent = t('일주일 동안 보지 않기', 'Don’t show for a week', '1週間表示しない');
      snooze.onclick = () => {
        installSnoozedUntil = Date.now() + installSnoozeDuration;
        try { localStorage.setItem(installSnoozeKey, String(installSnoozedUntil)); } catch (_) { /* This page still remembers. */ }
        guide.close();
      };
      const dismissButton = guide.querySelector('.guide-dismiss');
      dismissButton.textContent = t('닫기', 'Close', '閉じる');
      dismissButton.onclick = dismiss;
    }
    previous.textContent = t('이전', 'Back', '戻る');
    native.textContent = t('바로 설치', 'Install now', '今すぐインストール');
    progress.max = steps.length;
    progress.setAttribute('aria-label', t('설치 안내 진행률', 'Installation guide progress', 'インストール手順の進み具合'));
    copy.onclick = async () => {
      try {
        await navigator.clipboard.writeText(new URL('/', location.href).href);
        copy.textContent = t('주소를 복사했어요', 'Link copied', 'リンクをコピーしました');
      } catch (_) {
        copy.textContent = t('주소창에서 amenmoa.com을 복사해 주세요', 'Copy amenmoa.com from the address bar');
      }
    };

    function renderStep() {
      const {surface, title, detail, rows: menuRows, copyLink} = steps[step];
      const last = step === steps.length - 1;
      guide.querySelector('.guide-count').textContent = t(`${steps.length}단계 중 ${step + 1}단계`, `Step ${step + 1} of ${steps.length}`, `${steps.length}ステップ中 ${step + 1}`);
      progress.value = step + 1;
      guide.querySelector('h3').textContent = title;
      guide.querySelector('.guide-step p').textContent = detail;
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
        if (language === 'ko' && english) {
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
      next.hidden = last && recommended;
      next.textContent = last ? t('닫기', 'Close', '閉じる') : t('다음 단계', 'Next step', '次の手順');
      native.hidden = !installPrompt || ios || inApp || last;
      copy.hidden = !copyLink;
      copy.textContent = t('아멘모아 주소 복사', 'Copy AmenMoa link', 'アーメンモアのリンクをコピー');
    }

    previous.onclick = () => {
      step--;
      renderStep();
      if (previous.hidden) next.focus();
    };
    next.onclick = () => {
      if (step === steps.length - 1) {
        dismiss();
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
  }
  window.amenmoaInstallApp = () => openInstallGuide();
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
        const language = appLanguage();
        const english = language === 'en';
        const japanese = language === 'ja';
        dialog(
          japanese ? 'アップデートが必要です' : english ? 'A required update is needed' : '긴급 업데이트가 필요해요',
          japanese ? '引き続きご利用いただくには、アップデートを適用してください。'
            : english ? 'Install this security or stability update to continue using AmenMoa.'
            : '보안과 안정성을 위한 업데이트예요. 업데이트를 마친 뒤 아멘모아를 계속 이용할 수 있어요.',
          [[japanese ? '今すぐ更新' : english ? 'Update now' : '업데이트하기', () => {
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
      const updates = {
        en: ['New AmenMoa version', 'An update is available. Updating now will reopen this page.', 'Later', 'Update now'],
        ja: ['アーメンモアの新しいバージョン', 'アップデートが利用できます。更新するとこのページが開き直ります。', '後で', '今すぐ更新'],
        ko: ['아멘모아 새 버전', '새 버전이 준비됐어요. 지금 업데이트하면 이 화면을 다시 열어요.', '나중에', '지금 업데이트'],
      };
      const [title, description, later, now] = updates[appLanguage()] ?? updates.ko;
      dialog(title, description, [
        [later, () => deferredRelease = release],
        [now, () => {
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

  window.addEventListener('appinstalled', () => {
    installedInBrowser = true;
    installPrompt = undefined;
    if (android) {
      try { localStorage.setItem(androidInstalledKey, '1'); } catch (_) { /* This page still remembers. */ }
    }
  });

  function recommendInstall() {
    if (!(ios || android) || standalone() || installedInBrowser || installDismissed ||
        document.hidden || timerActive() || authCallback() || checkingRelease ||
        window.amenmoaTakePasswordResetUrl || window.amenmoaTakeContactEmailToken ||
        document.querySelector('#amenmoa-startup:not([hidden]), .amenmoa-pwa-dialog[open]')) return;
    try {
      if (sessionStorage.getItem(installDismissedKey) ||
          (android && localStorage.getItem(androidInstalledKey))) return;
      const stored = Number(localStorage.getItem(installSnoozeKey));
      if (Number.isFinite(stored)) installSnoozedUntil = Math.max(installSnoozedUntil, stored);
    } catch (_) { /* Fall back to the choices saved for this page. */ }
    if (Date.now() < installSnoozedUntil) return;
    openInstallGuide({recommended: true});
  }

  if (ios || android) {
    window.addEventListener('load', () => {
      setTimeout(() => {
        recommendInstall();
        setInterval(recommendInstall, 60000);
        document.addEventListener('visibilitychange', recommendInstall);
      }, 10000);
    }, {once: true});
  }
})();
