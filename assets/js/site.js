// 분류 필터, 검색, 언어·테마 기억
(function () {
  document.querySelectorAll('.lang-switch a[data-lang]').forEach(function (a) {
    a.addEventListener('click', function () {
      try { localStorage.setItem('lang', a.getAttribute('data-lang')); } catch (e) {}
    });
  });

  // 테마 전환: 기본은 다크이고, 고르면 기억한다.
  var root = document.documentElement;
  var toggle = document.getElementById('theme-toggle');
  function setTheme(theme) {
    root.setAttribute('data-theme', theme);
    toggle.setAttribute('aria-pressed', theme === 'dark' ? 'true' : 'false');
  }
  setTheme(root.getAttribute('data-theme'));
  toggle.addEventListener('click', function () {
    var theme = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    setTheme(theme);
    try { localStorage.setItem('theme', theme); } catch (e) {}
  });

  var grid = document.getElementById('grid');
  if (!grid) { return; }

  var cards = Array.prototype.slice.call(grid.querySelectorAll('.card'));
  var chips = Array.prototype.slice.call(document.querySelectorAll('.chip'));
  var search = document.getElementById('search');
  var searchClear = document.getElementById('search-clear');
  var empty = document.getElementById('no-results');
  var pager = document.getElementById('pager');
  var filter = 'all';
  var PAGE_SIZE = 50;
  var page = 1;

  function apply() {
    // 공백으로 나눈 단어가 모두 들어 있으면 보여 준다 ('big diff', '파일 비교').
    var words = (search.value || '').trim().toLowerCase().split(/\s+/).filter(Boolean);
    var matched = cards.filter(function (card) {
      var okCat = filter === 'all' || card.getAttribute('data-cat') === filter;
      var text = card.getAttribute('data-search').toLowerCase();
      return okCat && words.every(function (w) { return text.indexOf(w) !== -1; });
    });
    // 걸린 카드 중 현재 페이지의 50개만 보여 준다.
    var pages = Math.max(1, Math.ceil(matched.length / PAGE_SIZE));
    page = Math.min(page, pages);
    var start = (page - 1) * PAGE_SIZE;
    cards.forEach(function (card) { card.hidden = true; });
    matched.slice(start, start + PAGE_SIZE).forEach(function (card) { card.hidden = false; });
    empty.hidden = matched.length !== 0;
    renderPager(pages);
  }

  function pagerButton(label, target, pages, ariaLabel) {
    var b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    if (ariaLabel) { b.setAttribute('aria-label', ariaLabel); }
    else if (target === page) { b.setAttribute('aria-current', 'page'); }
    b.disabled = target < 1 || target > pages;
    b.addEventListener('click', function () {
      page = target;
      apply();
      grid.closest('.catalog').scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
    return b;
  }

  function renderPager(pages) {
    pager.textContent = '';
    pager.hidden = pages < 2;
    if (pager.hidden) { return; }
    pager.appendChild(pagerButton('‹', page - 1, pages, pager.getAttribute('data-prev')));
    for (var i = 1; i <= pages; i++) { pager.appendChild(pagerButton(String(i), i, pages)); }
    pager.appendChild(pagerButton('›', page + 1, pages, pager.getAttribute('data-next')));
  }

  function selectChip(chip) {
    filter = chip.getAttribute('data-filter');
    page = 1;
    chips.forEach(function (c) {
      var on = c === chip;
      c.classList.toggle('is-on', on);
      c.setAttribute('aria-pressed', on ? 'true' : 'false');
    });
  }

  chips.forEach(function (chip) {
    chip.addEventListener('click', function () {
      selectChip(chip);
      apply();
    });
  });

  // 검색어를 입력하면 분류와 상관없이 전체에서 찾는다 (입력 뒤 칩을 누르면 그 분류로 좁힌다).
  search.addEventListener('input', function () {
    if (search.value.trim() && filter !== 'all') {
      selectChip(document.querySelector('.chip[data-filter="all"]'));
    }
    searchClear.hidden = !search.value;
    page = 1;
    apply();
  });

  searchClear.addEventListener('click', function () {
    search.value = '';
    searchClear.hidden = true;
    page = 1;
    apply();
    search.focus();
  });

  apply();
})();
