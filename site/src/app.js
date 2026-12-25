(function () {
  var root = document.documentElement;
  var reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (!reduced && 'IntersectionObserver' in window) {
    root.classList.add('js-anim');
  }

  // Theme initialization & toggle
  var savedTheme = null;
  try { savedTheme = localStorage.getItem('bd-theme'); } catch (e) {}
  if (savedTheme === 'light' || savedTheme === 'dark') {
    root.setAttribute('data-theme', savedTheme);
  }

  function currentIsDark() {
    var attr = root.getAttribute('data-theme');
    if (attr === 'dark') return true;
    if (attr === 'light') return false;
    return window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
  }

  function updateThemeButton() {
    var btn = document.getElementById('theme-toggle');
    if (!btn) return;
    var isDark = currentIsDark();
    btn.setAttribute('aria-label', isDark ? 'Switch to light mode' : 'Switch to dark mode');
    btn.setAttribute('title', isDark ? 'Switch to light mode' : 'Switch to dark mode');
    var sun = btn.querySelector('.icon-sun');
    var moon = btn.querySelector('.icon-moon');
    if (sun && moon) {
      sun.style.display = isDark ? 'block' : 'none';
      moon.style.display = isDark ? 'none' : 'block';
    }
    // Update Kids hills sun vs moon inside mockups
    document.querySelectorAll('.hills-sun-group').forEach(function (el) {
      el.style.display = isDark ? 'none' : 'block';
    });
    document.querySelectorAll('.hills-moon-group').forEach(function (el) {
      el.style.display = isDark ? 'block' : 'none';
    });
  }

  updateThemeButton();

  var themeBtn = document.getElementById('theme-toggle');
  if (themeBtn) {
    themeBtn.addEventListener('click', function () {
      var next = currentIsDark() ? 'light' : 'dark';
      root.setAttribute('data-theme', next);
      try { localStorage.setItem('bd-theme', next); } catch (e) {}
      updateThemeButton();
    });
  }

  if (window.matchMedia) {
    var mq = window.matchMedia('(prefers-color-scheme: dark)');
    if (mq.addEventListener) {
      mq.addEventListener('change', updateThemeButton);
    }
  }

  // Mobile nav drawer
  var menuBtn = document.getElementById('nav-menu-btn');
  var drawer = document.getElementById('mobile-drawer');
  if (menuBtn && drawer) {
    menuBtn.addEventListener('click', function () {
      var open = drawer.classList.toggle('open');
      menuBtn.setAttribute('aria-expanded', open ? 'true' : 'false');
    });
    drawer.querySelectorAll('a').forEach(function (link) {
      link.addEventListener('click', function () {
        drawer.classList.remove('open');
        menuBtn.setAttribute('aria-expanded', 'false');
      });
    });
  }

  // Interactive Hero iPhone Screen Switcher
  function selectHeroScreen(name) {
    document.querySelectorAll('.screen-tab-btn').forEach(function (btn) {
      var match = btn.getAttribute('data-screen') === name;
      btn.classList.toggle('active', match);
      btn.setAttribute('aria-selected', match ? 'true' : 'false');
    });
    document.querySelectorAll('.hero-pane').forEach(function (pane) {
      pane.classList.toggle('active', pane.getAttribute('data-pane') === name);
    });
    document.querySelectorAll('#hero-tabbar [data-tab]').forEach(function (tab) {
      tab.classList.toggle('active', tab.getAttribute('data-tab') === name);
    });
  }

  document.querySelectorAll('.screen-tab-btn').forEach(function (btn) {
    btn.addEventListener('click', function () {
      selectHeroScreen(btn.getAttribute('data-screen'));
    });
  });

  document.querySelectorAll('#hero-tabbar [data-tab]').forEach(function (tab) {
    tab.style.cursor = 'pointer';
    tab.addEventListener('click', function () {
      selectHeroScreen(tab.getAttribute('data-tab'));
    });
  });

  // Scroll Reveal
  if (!reduced && 'IntersectionObserver' in window) {
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          entry.target.classList.add('in-view');
          observer.unobserve(entry.target);
        }
      });
    }, { threshold: 0.08, rootMargin: '0px 0px -30px 0px' });

    document.querySelectorAll('.reveal').forEach(function (el) {
      observer.observe(el);
    });
  }

  // Where this visitor came from, for waitlist signup source tracking.
  // Keeps the first ?utm_source= / ?src= and the outside site that linked here,
  // so it still counts if they move to another page before signing up.
  var signupSource = (function () {
    var info = { utm_source: '', src: '', referrer: '' };
    try {
      var saved = JSON.parse(sessionStorage.getItem('bd-signup-source') || 'null');
      if (saved && typeof saved === 'object') {
        info.utm_source = saved.utm_source || '';
        info.src = saved.src || '';
        info.referrer = saved.referrer || '';
      }
    } catch (e) {}
    try {
      var params = new URLSearchParams(window.location.search);
      var utm = (params.get('utm_source') || '').trim();
      var src = (params.get('src') || '').trim();
      if (utm) info.utm_source = utm.slice(0, 100);
      if (src) info.src = src.slice(0, 100);
    } catch (e) {}
    try {
      var ref = document.referrer || '';
      if (ref && new URL(ref).hostname !== window.location.hostname && !info.referrer) {
        info.referrer = ref.slice(0, 500);
      }
    } catch (e) {}
    try { sessionStorage.setItem('bd-signup-source', JSON.stringify(info)); } catch (e) {}
    return info;
  })();

  // Waitlist sign-up (no third-party scripts)
  function setWaitlistStatus(form, message, isError) {
    var status = form.querySelector('.waitlist-status');
    if (!status) return;
    status.hidden = !message;
    status.textContent = message || '';
    status.classList.toggle('is-error', !!isError);
  }

  document.querySelectorAll('.waitlist-form').forEach(function (form) {
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      var emailInput = form.querySelector('input[name="email"]');
      var honeypot = form.querySelector('input[name="website"]');
      var button = form.querySelector('button[type="submit"]');
      var email = emailInput ? emailInput.value.trim() : '';
      if (!email || !/^[A-Z0-9._%+'!-]+@[A-Z0-9.-]+\.[A-Z]{2,}$/i.test(email)) {
        setWaitlistStatus(form, 'Please enter a valid email address.', true);
        if (emailInput) emailInput.focus();
        return;
      }
      if (button) button.disabled = true;
      setWaitlistStatus(form, 'Joining…', false);
      fetch('/api/waitlist', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          email: email,
          website: honeypot ? honeypot.value : '',
          utm_source: signupSource.utm_source,
          src: signupSource.src,
          referrer: signupSource.referrer
        })
      }).then(function (response) {
        return response.json().then(function (data) {
          return { ok: response.ok && data && data.ok, data: data || {}, status: response.status };
        }).catch(function () {
          return { ok: false, data: {}, status: response.status };
        });
      }).then(function (result) {
        if (result.ok) {
          setWaitlistStatus(form, result.data.message || "You're on the list. Your 50% off is saved for you.", false);
          form.reset();
        } else if (result.status === 429) {
          setWaitlistStatus(form, result.data.error || 'Please wait a bit before trying again.', true);
        } else {
          setWaitlistStatus(form, result.data.error || 'Something went wrong. Please try again, or email brightdoorapp@gmail.com.', true);
        }
      }).catch(function () {
        setWaitlistStatus(form, 'Something went wrong. Please try again, or email brightdoorapp@gmail.com.', true);
      }).then(function () {
        if (button) button.disabled = false;
      });
    });
  });
})();
