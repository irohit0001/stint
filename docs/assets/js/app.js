/* ==========================================================================
   Stint product site — interactions
   No dependencies. Everything is progressive enhancement on top of static HTML.
   ========================================================================== */

(function () {
  'use strict';

  var reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  var root = document.documentElement;

  function rafThrottle(fn) {
    var queued = false;
    return function () {
      if (queued) return;
      queued = true;
      window.requestAnimationFrame(function () {
        queued = false;
        fn();
      });
    };
  }

  /* ------------------------------------------------------------------------
     Theme
     ------------------------------------------------------------------------ */

  var themeToggle = document.getElementById('theme-toggle');

  function syncThemeButton() {
    if (!themeToggle) return;
    var isDark = root.getAttribute('data-theme') === 'dark';
    themeToggle.setAttribute('aria-label', isDark ? 'Switch to light theme' : 'Switch to dark theme');
    themeToggle.setAttribute('title', isDark ? 'Switch to light theme' : 'Switch to dark theme');
  }

  if (themeToggle) {
    syncThemeButton();
    themeToggle.addEventListener('click', function () {
      var next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
      root.setAttribute('data-theme', next);
      try {
        localStorage.setItem('stint-theme', next);
      } catch (error) {
        /* Private browsing: the theme still changes for this page view. */
      }
      syncThemeButton();
    });
  }

  /* ------------------------------------------------------------------------
     Header state + active nav link
     ------------------------------------------------------------------------ */

  var header = document.getElementById('site-header');
  var navLinks = Array.prototype.slice.call(document.querySelectorAll('.desktop-nav .nav-link'));
  var navSections = navLinks
    .map(function (link) {
      var id = link.getAttribute('href').slice(1);
      return { link: link, section: document.getElementById(id) };
    })
    .filter(function (item) {
      return item.section;
    });

  function updateHeader() {
    if (header) header.classList.toggle('is-scrolled', window.scrollY > 8);

    if (!navSections.length) return;
    var line = window.innerHeight * 0.38;
    var current = null;
    navSections.forEach(function (item) {
      var rect = item.section.getBoundingClientRect();
      if (rect.top <= line && rect.bottom > line) current = item;
    });
    navSections.forEach(function (item) {
      item.link.classList.toggle('is-active', item === current);
    });
  }

  /* ------------------------------------------------------------------------
     Mobile menu
     ------------------------------------------------------------------------ */

  var menuToggle = document.getElementById('menu-toggle');
  var mobileMenu = document.getElementById('mobile-menu');
  var menuOpen = false;

  function menuFocusables() {
    if (!mobileMenu) return [];
    return [menuToggle].concat(
      Array.prototype.slice.call(mobileMenu.querySelectorAll('a[href], button:not([disabled])'))
    );
  }

  function setMenu(open, options) {
    if (!menuToggle || !mobileMenu) return;
    options = options || {};
    menuOpen = open;
    menuToggle.setAttribute('aria-expanded', String(open));
    menuToggle.setAttribute('aria-label', open ? 'Close menu' : 'Open menu');
    root.classList.toggle('menu-open', open);

    if (open) {
      mobileMenu.hidden = false;
      window.requestAnimationFrame(function () {
        mobileMenu.classList.add('is-open');
      });
      var firstLink = mobileMenu.querySelector('.mobile-link');
      if (firstLink) window.setTimeout(function () { firstLink.focus(); }, 60);
    } else {
      mobileMenu.classList.remove('is-open');
      mobileMenu.hidden = true;
      if (options.restoreFocus) menuToggle.focus();
    }
  }

  if (menuToggle && mobileMenu) {
    menuToggle.addEventListener('click', function () {
      setMenu(!menuOpen);
    });

    mobileMenu.addEventListener('click', function (event) {
      if (event.target.closest('a')) setMenu(false);
    });

    document.addEventListener('keydown', function (event) {
      if (!menuOpen) return;

      if (event.key === 'Escape') {
        event.preventDefault();
        setMenu(false);
        return;
      }

      if (event.key !== 'Tab') return;
      var items = menuFocusables();
      if (!items.length) return;
      var first = items[0];
      var last = items[items.length - 1];

      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first.focus();
      }
    });

    var desktopQuery = window.matchMedia('(min-width: 901px)');
    var handleDesktop = function (event) {
      if (event.matches && menuOpen) setMenu(false, { restoreFocus: false });
    };
    if (desktopQuery.addEventListener) desktopQuery.addEventListener('change', handleDesktop);
    else if (desktopQuery.addListener) desktopQuery.addListener(handleDesktop);
  }

  /* ------------------------------------------------------------------------
     Scroll reveal
     ------------------------------------------------------------------------ */

  var revealItems = Array.prototype.slice.call(document.querySelectorAll('[data-reveal]'));

  if (revealItems.length) {
    if (reduceMotion.matches || !('IntersectionObserver' in window)) {
      revealItems.forEach(function (item) { item.classList.add('is-visible'); });
    } else {
      var revealObserver = new IntersectionObserver(
        function (entries) {
          entries.forEach(function (entry) {
            if (!entry.isIntersecting) return;
            entry.target.classList.add('is-visible');
            revealObserver.unobserve(entry.target);
          });
        },
        { rootMargin: '0px 0px -8% 0px', threshold: 0.06 }
      );
      revealItems.forEach(function (item) { revealObserver.observe(item); });
    }
  }

  /* ------------------------------------------------------------------------
     Tagline word-by-word reveal
     ------------------------------------------------------------------------ */

  var tagline = document.querySelector('[data-tagline]');

  function updateTagline() {
    if (!tagline) return;
    var words = tagline.querySelectorAll('.word');
    if (reduceMotion.matches) {
      words.forEach(function (word) { word.classList.add('is-lit'); });
      return;
    }
    var rect = tagline.getBoundingClientRect();
    var vh = window.innerHeight;
    var start = vh * 0.82;
    var end = vh * 0.4;
    var progress = (start - rect.top) / (start - end);
    progress = Math.max(0, Math.min(1, progress));
    var litCount = progress * (words.length + 2.5);
    words.forEach(function (word, index) {
      word.classList.toggle('is-lit', index < litCount);
    });
  }

  /* ------------------------------------------------------------------------
     Header, nav and tagline on scroll
     ------------------------------------------------------------------------ */

  var onScroll = rafThrottle(function () {
    updateHeader();
    updateTagline();
  });

  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll);
  if (reduceMotion.addEventListener) reduceMotion.addEventListener('change', onScroll);

  updateHeader();
  updateTagline();

  /* ------------------------------------------------------------------------
     Screens tabs
     ------------------------------------------------------------------------ */

  var tabList = document.querySelector('.screen-tabs');

  if (tabList) {
    var tabs = Array.prototype.slice.call(tabList.querySelectorAll('[role="tab"]'));

    var activateTab = function (tab, focus) {
      tabs.forEach(function (item) {
        var selected = item === tab;
        item.classList.toggle('is-active', selected);
        item.setAttribute('aria-selected', String(selected));
        item.tabIndex = selected ? 0 : -1;

        var panel = document.getElementById(item.getAttribute('aria-controls'));
        if (panel) {
          panel.classList.toggle('is-active', selected);
          panel.hidden = !selected;
        }
      });
      if (focus) tab.focus();
    };

    tabs.forEach(function (tab) {
      tab.addEventListener('click', function () { activateTab(tab, false); });
      tab.addEventListener('keydown', function (event) {
        var index = tabs.indexOf(tab);
        var next = null;

        if (event.key === 'ArrowDown' || event.key === 'ArrowRight') next = tabs[(index + 1) % tabs.length];
        else if (event.key === 'ArrowUp' || event.key === 'ArrowLeft') next = tabs[(index - 1 + tabs.length) % tabs.length];
        else if (event.key === 'Home') next = tabs[0];
        else if (event.key === 'End') next = tabs[tabs.length - 1];
        else return;

        event.preventDefault();
        activateTab(next, true);
      });
    });
  }

  /* ------------------------------------------------------------------------
     FAQ accordion
     ------------------------------------------------------------------------ */

  var faqItems = Array.prototype.slice.call(document.querySelectorAll('.faq-item'));

  faqItems.forEach(function (item) {
    var trigger = item.querySelector('.faq-trigger');
    if (!trigger) return;

    trigger.addEventListener('click', function () {
      var willOpen = !item.classList.contains('is-open');

      faqItems.forEach(function (other) {
        var otherTrigger = other.querySelector('.faq-trigger');
        if (!otherTrigger) return;
        var open = other === item && willOpen;
        other.classList.toggle('is-open', open);
        otherTrigger.setAttribute('aria-expanded', String(open));
      });
    });
  });

  /* ------------------------------------------------------------------------
     Copy buttons
     ------------------------------------------------------------------------ */

  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text).then(
        function () { return true; },
        function () { return legacyCopy(text); }
      );
    }
    return Promise.resolve(legacyCopy(text));
  }

  function legacyCopy(text) {
    var area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.style.position = 'fixed';
    area.style.top = '-1000px';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    var ok = false;
    try {
      ok = document.execCommand('copy');
    } catch (error) {
      ok = false;
    }
    area.remove();
    return ok;
  }

  Array.prototype.slice.call(document.querySelectorAll('[data-copy]')).forEach(function (button) {
    var label = button.querySelector('.copy-label');
    var original = label ? label.textContent : 'Copy';
    var resetTimer = null;

    button.addEventListener('click', function () {
      var text = button.getAttribute('data-copy');
      copyText(text).then(function (ok) {
        if (!ok) return;
        button.classList.add('is-copied');
        if (label) label.textContent = 'Copied';
        button.setAttribute('aria-label', 'Copied Stint link to clipboard');
        window.clearTimeout(resetTimer);
        resetTimer = window.setTimeout(function () {
          button.classList.remove('is-copied');
          if (label) label.textContent = original;
          button.setAttribute('aria-label', 'Copy example Stint link');
        }, 1800);
      });
    });
  });

  /* ------------------------------------------------------------------------
     Footer year
     ------------------------------------------------------------------------ */

  Array.prototype.slice.call(document.querySelectorAll('[data-year]')).forEach(function (el) {
    el.textContent = String(new Date().getFullYear());
  });

  /* ------------------------------------------------------------------------
     Interactive timer demo
     A browser-sized version of Stint's real decision flow:
     focus runs out -> it rings and keeps counting -> you choose.
     ------------------------------------------------------------------------ */

  var demo = document.getElementById('demo');

  if (demo) {
    var FOCUS_SECONDS = 10;
    var BREAK_SECONDS = 5;

    var demoEls = {
      badge: document.getElementById('demo-badge'),
      reset: document.getElementById('demo-reset'),
      task: document.getElementById('demo-task'),
      time: document.getElementById('demo-time'),
      sub: document.getElementById('demo-sub'),
      status: document.getElementById('demo-status'),
      controls: document.getElementById('demo-controls'),
      ring: document.getElementById('demo-ring-progress')
    };

    var demoState = {
      phase: 'focus',
      mode: 'idle', // idle | running | paused | ringing | kept | done
      totalMs: FOCUS_SECONDS * 1000,
      remainingMs: FOCUS_SECONDS * 1000,
      overMs: 0,
      endAt: 0,
      overAt: 0,
      endedCompleted: false,
      ticker: null,
      controlsKey: '',
      renderedTime: '',
      renderedSub: ''
    };

    var now = function () {
      return window.performance && window.performance.now ? window.performance.now() : Date.now();
    };

    var formatTime = function (totalSeconds) {
      var safe = Math.max(0, Math.floor(totalSeconds));
      var minutes = Math.floor(safe / 60);
      var seconds = safe % 60;
      return minutes + ':' + (seconds < 10 ? '0' : '') + seconds;
    };

    var iconUse = function (name) {
      return '<svg class="icon" aria-hidden="true"><use href="/assets/icons.svg#ph-' + name + '"></use></svg>';
    };

    var buttonHtml = function (action, label, icon, tone) {
      return (
        '<button class="btn ' + tone + '" type="button" data-action="' + action + '">' +
        iconUse(icon) +
        '<span>' + label + '</span>' +
        '</button>'
      );
    };

    var getControls = function () {
      var phase = demoState.phase;
      var mode = demoState.mode;

      if (mode === 'idle' || mode === 'done') {
        return [
          { action: 'start-focus', label: 'Start focus', icon: 'play', tone: 'btn-primary' },
          { action: 'start-break', label: 'Start a break', icon: 'coffee', tone: 'btn-ghost' }
        ];
      }

      if (mode === 'running') {
        return [
          { action: 'pause', label: 'Pause', icon: 'pause', tone: 'btn-ghost' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      if (mode === 'paused') {
        return [
          { action: 'resume', label: 'Resume', icon: 'play', tone: 'btn-primary' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      if (phase === 'focus' && mode === 'ringing') {
        return [
          { action: 'start-break', label: 'Start Break', icon: 'coffee', tone: 'btn-primary' },
          { action: 'keep-going', label: 'Keep Going', icon: 'arrow-right', tone: 'btn-ghost' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      if (phase === 'focus' && mode === 'kept') {
        return [
          { action: 'start-break', label: 'Start Break', icon: 'coffee', tone: 'btn-primary' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      if (phase === 'break' && mode === 'ringing') {
        return [
          { action: 'start-focus', label: 'Start Focus', icon: 'play', tone: 'btn-primary' },
          { action: 'keep-resting', label: 'Keep Resting', icon: 'coffee', tone: 'btn-ghost' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      if (phase === 'break' && mode === 'kept') {
        return [
          { action: 'start-focus', label: 'Start Focus', icon: 'play', tone: 'btn-primary' },
          { action: 'stop', label: 'Stop', icon: 'stop', tone: 'btn-quiet' }
        ];
      }

      return [];
    };

    var demoVisualState = function () {
      if (demoState.mode === 'kept') return 'overtime';
      return demoState.mode;
    };

    var demoCopy = function () {
      var phase = demoState.phase;
      var mode = demoState.mode;
      var focus = phase === 'focus';

      if (mode === 'idle') {
        return {
          task: focus ? 'Deep work' : 'Step away',
          sub: focus ? 'Focus time remaining' : 'Break time remaining',
          badge: focus ? 'Focus · 10 sec' : 'Break · 5 sec',
          status: focus
            ? 'Press start to try a short focus session.'
            : 'Press start to step away for a few seconds.'
        };
      }

      if (mode === 'running') {
        return {
          task: focus ? 'Deep work' : 'Step away',
          sub: focus ? 'Focus time remaining' : 'Break time remaining',
          badge: focus ? 'Focus · 10 sec' : 'Break · 5 sec',
          status: focus
            ? 'Focusing. Stint sits in the menu bar while you work.'
            : 'Break time. Step away from the screen.'
        };
      }

      if (mode === 'paused') {
        return {
          task: focus ? 'Deep work' : 'Step away',
          sub: 'Paused',
          badge: 'Paused',
          status: focus
            ? 'Paused. Pick up where you left off.'
            : 'Break paused. Take your time.'
        };
      }

      if (mode === 'ringing') {
        return {
          task: focus ? 'Deep work' : 'Step away',
          sub: 'Counted over',
          badge: focus ? 'Time is up' : 'Break is over',
          status: focus
            ? 'Focus time is up, and Stint keeps counting. What comes next?'
            : 'Break is over. Ready for the next round?'
        };
      }

      if (mode === 'kept') {
        return {
          task: focus ? 'Deep work' : 'Step away',
          sub: 'Counted over',
          badge: focus ? 'Still counting' : 'Still resting',
          status: focus
            ? 'Still counting. Press Stop when you are done.'
            : 'Still resting. Press Stop when you are ready.'
        };
      }

      // done
      return {
        task: focus ? 'Deep work' : 'Step away',
        sub: 'Session ended',
        badge: 'Demo complete',
        status: demoState.endedCompleted
          ? focus
            ? 'Session saved with its note and length. Nice work.'
            : 'Break done. Start a focus whenever you are ready.'
          : 'Session ended early. Start another whenever you like.'
      };
    };

    var currentDisplaySeconds = function () {
      var mode = demoState.mode;
      if (mode === 'ringing' || mode === 'kept') {
        return Math.floor(demoState.overMs / 1000);
      }
      if (mode === 'done') {
        if (demoState.endedCompleted) return 0;
        return Math.ceil(demoState.remainingMs / 1000);
      }
      return Math.ceil(demoState.remainingMs / 1000);
    };

    var currentRingOffset = function () {
      var mode = demoState.mode;
      if (mode === 'idle') return 100;
      if (mode === 'ringing' || mode === 'kept') return 0;
      if (mode === 'done') {
        if (demoState.endedCompleted) return 100;
      }
      var ratio = demoState.totalMs > 0 ? demoState.remainingMs / demoState.totalMs : 0;
      ratio = Math.max(0, Math.min(1, ratio));
      return 100 - ratio * 100;
    };

    var paintTime = function (force) {
      var seconds = currentDisplaySeconds();
      var text = formatTime(seconds);
      if (force || text !== demoState.renderedTime) {
        demoState.renderedTime = text;
        demoEls.time.textContent = text;
      }
      var ringOffset = currentRingOffset();
      if (force || demoEls.ring.getAttribute('data-offset') !== String(ringOffset)) {
        demoEls.ring.setAttribute('data-offset', String(ringOffset));
        demoEls.ring.style.strokeDashoffset = String(ringOffset);
      }
    };

    var renderDemo = function (force) {
      var copy = demoCopy();
      demo.setAttribute('data-phase', demoState.phase);
      demo.setAttribute('data-state', demoVisualState());

      demoEls.badge.textContent = copy.badge;

      if (force || demoEls.task.textContent !== copy.task) demoEls.task.textContent = copy.task;
      if (force || demoState.renderedSub !== copy.sub) {
        demoState.renderedSub = copy.sub;
        demoEls.sub.textContent = copy.sub;
      }

      if (force || demoEls.status.textContent !== copy.status) {
        demoEls.status.textContent = copy.status;
      }

      paintTime(force);

      var controls = getControls();
      var controlsKey = demoState.phase + ':' + demoState.mode;
      if (controlsKey !== demoState.controlsKey) {
        var active = document.activeElement;
        var hadFocus = !!(active && demoEls.controls.contains(active));
        var previousAction = hadFocus && active.getAttribute ? active.getAttribute('data-action') : null;

        demoEls.controls.innerHTML = controls
          .map(function (item) {
            return buttonHtml(item.action, item.label, item.icon, item.tone);
          })
          .join('');
        demoState.controlsKey = controlsKey;

        if (hadFocus) {
          var target =
            (previousAction &&
              demoEls.controls.querySelector('[data-action="' + previousAction + '"]')) ||
            demoEls.controls.querySelector('button');
          if (target) target.focus();
        }
      }
    };

    var stopTicker = function () {
      if (demoState.ticker !== null) {
        window.clearInterval(demoState.ticker);
        demoState.ticker = null;
      }
    };

    var advance = function () {
      var stamp = now();

      if (demoState.mode === 'running') {
        var left = demoState.endAt - stamp;
        if (left <= 0) {
          demoState.remainingMs = 0;
          demoState.overMs = 0;
          demoState.overAt = demoState.endAt;
          demoState.mode = 'ringing';
          demoState.endedCompleted = true;
          renderDemo(false);
          return;
        }
        demoState.remainingMs = left;
      } else if (demoState.mode === 'ringing' || demoState.mode === 'kept') {
        demoState.overMs = Math.max(0, stamp - demoState.overAt);
      }

      paintTime(false);
    };

    var ensureTicker = function () {
      if (demoState.ticker !== null) return;
      demoState.ticker = window.setInterval(advance, 100);
    };

    var resetDemo = function (phase) {
      stopTicker();
      demoState.phase = phase || 'focus';
      demoState.mode = 'idle';
      demoState.totalMs = (demoState.phase === 'focus' ? FOCUS_SECONDS : BREAK_SECONDS) * 1000;
      demoState.remainingMs = demoState.totalMs;
      demoState.overMs = 0;
      demoState.endAt = 0;
      demoState.overAt = 0;
      demoState.endedCompleted = false;
      renderDemo(true);
    };

    var startSession = function (phase) {
      stopTicker();
      demoState.phase = phase;
      demoState.mode = 'running';
      demoState.totalMs = (phase === 'focus' ? FOCUS_SECONDS : BREAK_SECONDS) * 1000;
      demoState.remainingMs = demoState.totalMs;
      demoState.overMs = 0;
      demoState.endedCompleted = false;
      demoState.endAt = now() + demoState.totalMs;
      renderDemo(true);
      ensureTicker();
    };

    var pauseSession = function () {
      if (demoState.mode !== 'running') return;
      demoState.remainingMs = Math.max(0, demoState.endAt - now());
      demoState.mode = 'paused';
      stopTicker();
      renderDemo(true);
    };

    var resumeSession = function () {
      if (demoState.mode !== 'paused') return;
      demoState.endAt = now() + demoState.remainingMs;
      demoState.mode = 'running';
      renderDemo(true);
      ensureTicker();
    };

    var keepGoing = function () {
      if (demoState.mode !== 'ringing') return;
      demoState.mode = 'kept';
      demoState.overMs = Math.max(0, now() - demoState.overAt);
      renderDemo(true);
      ensureTicker();
    };

    var stopSession = function () {
      if (demoState.mode === 'running') {
        demoState.remainingMs = Math.max(0, demoState.endAt - now());
      }
      stopTicker();
      demoState.mode = 'done';
      renderDemo(true);
    };

    demoEls.controls.addEventListener('click', function (event) {
      var button = event.target.closest('button[data-action]');
      if (!button) return;

      switch (button.getAttribute('data-action')) {
        case 'start-focus':
          startSession('focus');
          break;
        case 'start-break':
          startSession('break');
          break;
        case 'pause':
          pauseSession();
          break;
        case 'resume':
          resumeSession();
          break;
        case 'keep-going':
        case 'keep-resting':
          keepGoing();
          break;
        case 'stop':
          stopSession();
          break;
        default:
          break;
      }
    });

    if (demoEls.reset) {
      demoEls.reset.addEventListener('click', function () {
        resetDemo('focus');
      });
    }

    // Pause an unattended demo when the tab is hidden, then let the clock catch up.
    document.addEventListener('visibilitychange', function () {
      if (document.hidden) return;
      if (demoState.mode === 'running' || demoState.mode === 'ringing' || demoState.mode === 'kept') {
        advance();
      }
    });

    resetDemo('focus');
  }
})();
