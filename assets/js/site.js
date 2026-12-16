// 분류 필터, 검색, 언어·테마 기억
(function () {
  document.querySelectorAll('.lang-switch a[data-lang]').forEach(function (a) {
    a.addEventListener('click', function () {
      try { localStorage.setItem('lang', a.getAttribute('data-lang')); } catch (e) {}
    });
  });

  // 테마 전환: 고르면 기억하고, 고른 적 없으면 OS 설정이 바뀔 때 따라간다.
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
  var darkQuery = matchMedia('(prefers-color-scheme: dark)');
  darkQuery.addEventListener('change', function (e) {
    var saved = null;
    try { saved = localStorage.getItem('theme'); } catch (err) {}
    if (!saved) { setTheme(e.matches ? 'dark' : 'light'); }
  });

  var grid = document.getElementById('grid');
  if (!grid) { return; }

  var cards = Array.prototype.slice.call(grid.querySelectorAll('.card'));
  var chips = Array.prototype.slice.call(document.querySelectorAll('.chip'));
  var search = document.getElementById('search');
  var empty = document.getElementById('no-results');
  var filter = 'all';

  function apply() {
    // 공백으로 나눈 단어가 모두 들어 있으면 보여 준다 ('big diff', '파일 비교').
    var words = (search.value || '').trim().toLowerCase().split(/\s+/).filter(Boolean);
    var shown = 0;
    cards.forEach(function (card) {
      var okCat = filter === 'all' || card.getAttribute('data-cat') === filter;
      var text = card.getAttribute('data-search').toLowerCase();
      var okText = words.every(function (w) { return text.indexOf(w) !== -1; });
      card.hidden = !(okCat && okText);
      if (!card.hidden) { shown++; }
    });
    empty.hidden = shown !== 0;
  }

  function selectChip(chip) {
    filter = chip.getAttribute('data-filter');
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
    apply();
  });
})();
