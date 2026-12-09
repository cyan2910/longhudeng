const splash = document.getElementById('intro-splash');
const video = document.getElementById('intro-video');
const soundBtn = document.getElementById('intro-sound');
const promptEl = document.getElementById('intro-prompt');
const errorEl = document.getElementById('intro-error');

if (splash && video) {
  document.body.classList.add('intro-active');

  let entered = false;

  function syncSoundUI() {
    if (!soundBtn) return;
    const isMuted = Boolean(video.muted);
    soundBtn.classList.toggle('is-muted', isMuted);
    soundBtn.setAttribute('aria-pressed', isMuted ? 'false' : 'true');
    soundBtn.setAttribute('aria-label', isMuted ? '开启视频声音' : '静音视频');
  }

  async function startPlayback() {
    video.loop = true;
    video.muted = false;
    try {
      await video.play();
    } catch {
      video.muted = true;
      try {
        await video.play();
      } catch {
        // Ignore if autoplay is blocked; user click will enter or play.
      }
    }
    syncSoundUI();
  }

  startPlayback();

  video.addEventListener('ended', () => {
    if (entered) return;
    video.currentTime = 0;
    video.play().catch(() => {});
  });

  if (soundBtn) {
    soundBtn.addEventListener('click', (e) => {
      e.stopPropagation();
      e.preventDefault();
      video.muted = !video.muted;
      video.play().catch(() => {});
      syncSoundUI();
    });
  }

  async function enterInteractive() {
    if (entered) return;
    entered = true;

    if (errorEl) {
      errorEl.hidden = true;
      errorEl.textContent = '';
    }
    if (promptEl) {
      promptEl.textContent = '正在进入…';
    }

    if (!video.muted) {
      video.muted = true;
      syncSoundUI();
    }

    try {
      await import('./index-B1FLOu3V.js');
    } catch (err) {
      entered = false;
      if (promptEl) {
        promptEl.textContent = '点击任意处进入';
      }
      if (errorEl) {
        errorEl.textContent =
          '请通过本地服务打开：双击「启动-Mac.command」或「启动-Windows.bat」。';
        errorEl.hidden = false;
      }
      console.error('进入交互页面失败', err);
      return;
    }

    // Trigger user-activation unlock inside the game's AudioContext listener.
    window.dispatchEvent(
      new KeyboardEvent('keydown', { key: 'Shift', code: 'ShiftLeft', shiftKey: true })
    );

    video.pause();
    splash.classList.add('is-leaving');
    document.body.classList.remove('intro-active');

    let cleaned = false;
    const cleanup = () => {
      if (cleaned) return;
      cleaned = true;
      video.removeAttribute('src');
      video.load();
      splash.remove();
    };

    splash.addEventListener('transitionend', cleanup, { once: true });
    setTimeout(cleanup, 700);
  }

  splash.addEventListener('click', (e) => {
    if (soundBtn && soundBtn.contains(e.target)) return;
    enterInteractive();
  });

  window.addEventListener('keydown', (e) => {
    if (entered) return;
    if (soundBtn && (e.target === soundBtn || soundBtn.contains(e.target))) {
      return;
    }
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      enterInteractive();
    }
  });
}

const restartTrigger = document.getElementById('restart-trigger');
const restartDialog = document.getElementById('restart-dialog');
const restartCancel = document.getElementById('restart-cancel');
const restartConfirm = document.getElementById('restart-confirm');

if (restartTrigger && restartDialog && restartCancel && restartConfirm) {
  const openRestartDialog = () => {
    restartDialog.hidden = false;
    restartCancel.focus();
  };

  const closeRestartDialog = () => {
    restartDialog.hidden = true;
    restartTrigger.focus();
  };

  restartTrigger.addEventListener('click', (e) => {
    e.stopPropagation();
    openRestartDialog();
  });

  restartCancel.addEventListener('click', (e) => {
    e.stopPropagation();
    closeRestartDialog();
  });

  restartDialog.addEventListener('click', (e) => {
    if (e.target === restartDialog) {
      e.stopPropagation();
      closeRestartDialog();
    }
  });

  window.addEventListener(
    'keydown',
    (e) => {
      if (restartDialog.hidden) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        closeRestartDialog();
      }
    },
    { capture: true }
  );

  restartConfirm.addEventListener('click', (e) => {
    e.stopPropagation();
    try {
      const keysToRemove = [];
      for (let i = 0; i < localStorage.length; i++) {
        const k = localStorage.key(i);
        if (k && k.startsWith('longhu-lantern-v1')) {
          keysToRemove.push(k);
        }
      }
      for (const k of keysToRemove) {
        localStorage.removeItem(k);
      }
    } catch {
      // Ignore storage errors
    }

    if (window.location.search || window.location.hash) {
      window.location.replace(window.location.pathname);
    } else {
      window.location.reload();
    }
  });
}
