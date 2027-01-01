// 글 목록 검색·정렬·쪽 나누기. 첫 쪽은 HTML에 들어 있고, 검색 목록(index.json)은 뒤에서 받는다.
(function () {
  var script = document.currentScript;
  var PAGE_SIZE = Number(script.dataset.rows);
  var FIELDS = ['sequence', 'subject', 'write_date', 'category2', 'category3', 'category4', 'category5'];
  var form = document.getElementById('search-form');
  var rowsElement = document.getElementById('rows');
  var countElement = document.getElementById('result-count');
  var emptyElement = document.getElementById('no-results');
  var pager = document.getElementById('pager');
  var filters = document.getElementById('filters');
  var headers = Array.prototype.slice.call(document.querySelectorAll('[data-sort]'));
  var rows = null;
  var lowers = null;
  var state = readState();

  function readState() {
    var params = new URLSearchParams(location.search);
    var next = { q: params.get('q') || '', sort_by: params.get('sort_by') || '', sort_order: params.get('sort_order') || '', page: Math.max(1, parseInt(params.get('page'), 10) || 1) };
    FIELDS.forEach(function (f) { next[f] = params.get(f) || ''; });
    return next;
  }

  function fillForm() {
    Array.prototype.forEach.call(form.elements, function (e) { if (e.name) { e.value = state[e.name]; } });
    if (FIELDS.some(function (f) { return state[f]; })) { filters.open = true; }
  }

  function writeUrl(push) {
    var params = new URLSearchParams();
    ['q'].concat(FIELDS, 'sort_by', 'sort_order').forEach(function (k) { if (state[k]) { params.set(k, state[k]); } });
    if (state.page > 1) { params.set('page', state.page); }
    var query = params.toString();
    history[push ? 'pushState' : 'replaceState'](null, '', location.pathname + (query ? '?' + query : ''));
  }

  function search() {
    var words = state.q.trim().toLowerCase().split(/\s+/).filter(Boolean);
    var conditions = [];
    FIELDS.forEach(function (f, i) { if (state[f]) { conditions.push([i, state[f].toLowerCase()]); } });
    var result = [];
    for (var n = 0; n < rows.length; n++) {
      var row = lowers[n];
      var ok = conditions.every(function (c) { return row[c[0]].indexOf(c[1]) !== -1; });
      if (ok && words.length) {
        var all = row.join('\n');
        ok = words.every(function (w) { return all.indexOf(w) !== -1; });
      }
      if (ok) { result.push(n); }
    }
    var column = FIELDS.indexOf(state.sort_by);
    if (column >= 0 && (state.sort_order === 'asc' || state.sort_order === 'desc')) {
      // 기존 서버처럼 글자 코드 순서로 정렬하고, 같은 값은 최신 글 순서를 지킨다.
      var sign = state.sort_order === 'asc' ? 1 : -1;
      result.sort(function (a, b) {
        var x = lowers[a][column], y = lowers[b][column];
        return x < y ? -sign : x > y ? sign : a - b;
      });
    }
    return result;
  }

  // page_helper.py의 첫 쪽 행과 같은 모양이어야 한다.
  function renderRow(row) {
    var tr = document.createElement('tr');
    var td = tr.insertCell();
    var a = document.createElement('a');
    a.href = '/blog/dev/' + row[0].slice(0, 6) + '/' + row[0] + '.html';
    a.textContent = row[1];
    td.appendChild(a);
    for (var i = 2; i < FIELDS.length; i++) { tr.insertCell().textContent = row[i]; }
    return tr;
  }

  function addPagerButton(label, target, pages, ariaLabel) {
    var b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    if (ariaLabel) { b.setAttribute('aria-label', ariaLabel); }
    else if (target === state.page) { b.setAttribute('aria-current', 'page'); }
    b.disabled = target < 1 || target > pages;
    b.addEventListener('click', function () {
      state.page = target;
      writeUrl(true);
      render();
      window.scrollTo(0, 0);
    });
    pager.appendChild(b);
  }

  function render() {
    var result = search();
    var pages = Math.max(1, Math.ceil(result.length / PAGE_SIZE));
    state.page = Math.min(state.page, pages);
    var fragment = document.createDocumentFragment();
    result.slice((state.page - 1) * PAGE_SIZE, state.page * PAGE_SIZE).forEach(function (n) { fragment.appendChild(renderRow(rows[n])); });
    rowsElement.replaceChildren(fragment);
    countElement.textContent = result.length.toLocaleString() + '건';
    emptyElement.hidden = result.length !== 0;
    headers.forEach(function (h) {
      var on = h.dataset.sort === state.sort_by && state.sort_order;
      if (on) { h.parentNode.setAttribute('aria-sort', state.sort_order === 'asc' ? 'ascending' : 'descending'); }
      else { h.parentNode.removeAttribute('aria-sort'); }
    });
    pager.textContent = '';
    pager.hidden = pages === 1;
    addPagerButton('‹', state.page - 1, pages, '이전 쪽');
    var first = Math.max(1, Math.min(state.page - 2, pages - 4));
    if (first > 1) { addPagerButton('1', 1, pages); }
    for (var p = first; p <= Math.min(pages, first + 4); p++) { addPagerButton(String(p), p, pages); }
    if (first + 4 < pages) { addPagerButton(String(pages), pages, pages); }
    addPagerButton('›', state.page + 1, pages, '다음 쪽');
    document.documentElement.classList.remove('is-query');
  }

  function onInput() {
    Array.prototype.forEach.call(form.elements, function (e) { if (e.name) { state[e.name] = e.value; } });
    state.page = 1;
    if (!rows) { return; }
    writeUrl(false);
    render();
  }

  form.addEventListener('input', onInput);
  form.addEventListener('submit', function (e) { e.preventDefault(); onInput(); });
  document.getElementById('reset').addEventListener('click', function () {
    Object.keys(state).forEach(function (k) { state[k] = k === 'page' ? 1 : ''; });
    fillForm();
    filters.open = false;
    if (rows) { writeUrl(true); render(); }
  });
  headers.forEach(function (h) {
    h.addEventListener('click', function () {
      // 오름차순 → 내림차순 → 정렬 없음
      var order = state.sort_by !== h.dataset.sort ? 'asc' : state.sort_order === 'asc' ? 'desc' : '';
      state.sort_by = order ? h.dataset.sort : '';
      state.sort_order = order;
      state.page = 1;
      if (rows) { writeUrl(true); render(); }
    });
  });
  window.addEventListener('popstate', function () {
    state = readState();
    fillForm();
    if (rows) { render(); }
  });

  if (location.search) { fillForm(); }
  fetch(script.dataset.index).then(function (r) {
    if (!r.ok) { throw new Error(r.status); }
    return r.json();
  }).then(function (data) {
    lowers = data.map(function (row) { return row.map(function (v) { return v.toLowerCase(); }); });
    rows = data;
    render();
  }).catch(function () {
    document.documentElement.classList.remove('is-query');
    countElement.textContent = '검색 목록을 불러오지 못했어요. 새로 고침해 주세요.';
    countElement.style.visibility = 'visible';
  });
})();
