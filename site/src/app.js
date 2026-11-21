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
})();
