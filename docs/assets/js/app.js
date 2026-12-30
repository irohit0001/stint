/* ==========================================================================
   Stint product site — interactions
   No dependencies. Everything is progressive enhancement on top of static HTML.
   ========================================================================== */

(function () {
  'use strict';

  var reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  var root = document.documentElement;

  function clamp(value, min, max) {
    return Math.max(min, Math.min(max, value));
  }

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
    progress = clamp(progress, 0, 1);
    var litCount = progress * (words.length + 2.5);
    words.forEach(function (word, index) {
      word.classList.toggle('is-lit', index < litCount);
    });
  }

  /* ------------------------------------------------------------------------
     The film: scroll-scrubbed session
     Progress 0..1 over the tall track; four scenes share the range equally.
     ------------------------------------------------------------------------ */

  var film = document.querySelector('[data-film]');

  if (film) {
    var filmScenes = Array.prototype.slice.call(film.querySelectorAll('[data-film-scene]'));
    var filmChapters = Array.prototype.slice.call(film.querySelectorAll('[data-film-chapter]'));
    var filmCount = film.querySelector('[data-film-count]');
    var filmScene = -1;
    var filmStarted = false;
    var lastCount = '';

    var updateFilm = function () {
      var rect = film.getBoundingClientRect();
      var span = film.offsetHeight - window.innerHeight;
      var progress = span > 0 ? clamp(-rect.top / span, 0, 1) : 0;

      film.style.setProperty('--film-p', progress.toFixed(4));

      var started = progress > 0.02;
      if (started !== filmStarted) {
        filmStarted = started;
        film.setAttribute('data-started', String(started));
      }

      var index = Math.min(3, Math.floor(progress * 4));
      if (index !== filmScene) {
        filmScene = index;
        film.setAttribute('data-scene', String(index));
        filmScenes.forEach(function (scene, i) {
          scene.classList.toggle('is-active', i === index);
        });
        filmChapters.forEach(function (chapter, i) {
          chapter.classList.toggle('is-active', i === index);
        });
      }

      if (filmCount) {
        var countText = '+0:16';
        if (index === 2) {
          var local = clamp((progress - 0.5) / 0.25, 0, 1);
          var over = Math.min(59, 13 + Math.floor(local * 46));
          countText = '+' + Math.floor(over / 60) + ':' + String(over % 60).padStart(2, '0');
        }
        if (countText !== lastCount) {
          lastCount = countText;
          filmCount.textContent = countText;
        }
      }
    };

    var updateFilmScroll = rafThrottle(updateFilm);
    window.addEventListener('scroll', updateFilmScroll, { passive: true });
    window.addEventListener('resize', updateFilmScroll);
    if (reduceMotion.addEventListener) reduceMotion.addEventListener('change', updateFilmScroll);
    updateFilm();
  }

  /* ------------------------------------------------------------------------
     Header, nav, tagline and film on scroll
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

  var tabList = document.querySelector('[data-screen-tabs]');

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
    var originalAria = button.getAttribute('aria-label') || 'Copy link';
    var resetTimer = null;

    button.addEventListener('click', function () {
      var text = button.getAttribute('data-copy');
      copyText(text).then(function (ok) {
        if (!ok) return;
        button.classList.add('is-copied');
        if (label) label.textContent = 'Copied';
        button.setAttribute('aria-label', 'Copied to clipboard');
        window.clearTimeout(resetTimer);
        resetTimer = window.setTimeout(function () {
          button.classList.remove('is-copied');
          if (label) label.textContent = original;
          button.setAttribute('aria-label', originalAria);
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
})();
