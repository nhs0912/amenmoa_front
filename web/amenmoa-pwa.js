(() => {
  let installPrompt;
  let registration;
  let deferredRelease;
  let checkingRelease = false;
  const currentRelease = document.documentElement.dataset.release;
  const ios = /iPhone|iPad|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  const standalone = () => matchMedia('(display-mode: standalone)').matches ||
    navigator.standalone === true;
  const timerActive = () => document.documentElement.hasAttribute('data-prayer-timer');
  const authCallback = () => new URL(location.href).searchParams.has('code');

  window.addEventListener('beforeinstallprompt', event => {
    event.preventDefault();
    installPrompt = event;
  });

  function dialog(title, description, actions) {
    if (document.querySelector('.amenmoa-pwa-dialog[open]')) return false;
    const popup = document.createElement('dialog');
    popup.className = 'amenmoa-pwa-dialog';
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
    popup.addEventListener('close', () => popup.remove(), {once: true});
    document.body.append(popup);
    popup.showModal();
    return true;
  }

  window.amenmoaInstallApp = () => {
    if (standalone()) return;
    if (installPrompt) {
      const prompt = installPrompt;
      installPrompt = undefined;
      prompt.prompt().catch(() => window.amenmoaInstallApp());
      return;
    }
    dialog('홈 화면에 추가', ios
      ? 'Safari에서 공유 버튼을 누르고 ‘홈 화면에 추가’를 선택하세요. 추가한 아멘모아 아이콘을 열면 알림을 켤 수 있어요.'
      : 'Chrome 메뉴(⋮)에서 ‘앱 설치’ 또는 ‘홈 화면에 추가’를 선택하세요. 설치한 아멘모아를 열면 알림을 켤 수 있어요.',
      [['닫기', () => {}, true]]);
  };
  window.amenmoaInstallAvailable = () => !standalone();

  async function checkVersion() {
    if (currentRelease === 'local' || checkingRelease || document.hidden ||
        timerActive() || authCallback()) return;
    checkingRelease = true;
    try {
      const url = new URL('amenmoa-release.json', document.baseURI);
      url.searchParams.set('check', Date.now().toString());
      const response = await fetch(url, {cache: 'no-store'});
      if (!response.ok) return;
      const {release} = await response.json();
      if (!/^[a-f0-9]{40}$/.test(release) || release === currentRelease ||
          release === deferredRelease || timerActive() || authCallback()) return;
      dialog('아멘모아 새 버전', '새 버전이 준비됐어요. 지금 업데이트하면 이 화면을 다시 열어요.', [
        ['나중에', () => deferredRelease = release],
        ['지금 업데이트', () => {
          if (timerActive()) return;
          const target = new URL(location.href);
          target.searchParams.set('amenmoaVersion', release);
          location.replace(target);
        }, true],
      ]);
    } catch (_) {
      // Keep the current app usable when offline.
    } finally {
      checkingRelease = false;
    }
  }

  window.amenmoaPushStatus = () => {
    if (ios && !standalone()) return 'install';
    if (!('PushManager' in window) || !('Notification' in window) || !('serviceWorker' in navigator)) return 'unsupported';
    if (Notification.permission === 'denied') return 'denied';
    return registration ? 'ready' : 'loading';
  };

  window.amenmoaCurrentPush = async () => {
    if (!registration) return '';
    return (await registration.pushManager.getSubscription())?.endpoint ?? '';
  };

  window.amenmoaSubscribePush = async publicKey => {
    if (!registration) throw Error('Registration not ready');
    const base64 = publicKey.replace(/-/g, '+').replace(/_/g, '/');
    const applicationServerKey = Uint8Array.from(atob(base64), char => char.charCodeAt(0));
    const subscription = await registration.pushManager.subscribe({userVisibleOnly: true, applicationServerKey});
    return subscription.endpoint;
  };

  window.amenmoaDisablePush = async () => {
    if (!registration) return;
    const subscription = await registration.pushManager.getSubscription();
    if (subscription) await subscription.unsubscribe();
  };

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register(new URL('amenmoa-worker.js', document.baseURI), {updateViaCache: 'none'})
      .then(() => navigator.serviceWorker.ready)
      .then(active => registration = active)
      .catch(() => {});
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
      hint.innerHTML = '<button class="primary">홈 화면에 추가</button><button aria-label="닫기">닫기</button>';
      const [add, close] = hint.querySelectorAll('button');
      add.onclick = () => { hint.remove(); window.amenmoaInstallApp(); };
      close.onclick = () => hint.remove();
      window.addEventListener('appinstalled', () => hint.remove(), {once: true});
      document.body.append(hint);
    }, 10000);
  });
})();
