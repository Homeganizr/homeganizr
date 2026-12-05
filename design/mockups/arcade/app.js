/* Homeganizr arcade mockups: shared behaviour.
   - who / room / search filters and the empty states they can lead to;
   - complete and discard with an Undo window, then the row leaves the list.
   The mockup pretends today is Wednesday 2 December 2026. No build step. */
(function () {
  'use strict';
  var HG = window.HG = window.HG || {};
  HG.TODAY = '2026-12-02';
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)');

  /* ---- screen reader announcements ------------------------------------ */
  var live = document.createElement('div');
  live.className = 'sr-only';
  live.setAttribute('aria-live', 'polite');
  live.id = 'announcer';
  document.body.appendChild(live);
  HG.say = function (text) {
    live.textContent = '';
    setTimeout(function () { live.textContent = text; }, 40);
  };

  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function arr(list) { return Array.prototype.slice.call(list); }

  /* ---- filters --------------------------------------------------------- */
  var form = document.querySelector('[data-filters]');
  function checked(name) {
    var el = form && form.querySelector('input[name="' + name + '"]:checked');
    return el ? el.value : 'all';
  }
  function setEmptyCopy(empty, filtered) {
    arr(empty.querySelectorAll('[data-when]')).forEach(function (el) {
      el.hidden = el.getAttribute('data-when') !== (filtered ? 'filtered' : 'base');
    });
  }
  HG.refresh = function () {
    var who = checked('who'), room = checked('room');
    var qEl = form && form.querySelector('[name="q"]');
    var q = qEl ? qEl.value.trim().toLowerCase() : '';
    var filtered = who !== 'all' || room !== 'all' || q !== '';
    var showLater = document.body.classList.contains('show-later');

    arr(document.querySelectorAll('[data-item]')).forEach(function (t) {
      var p = t.getAttribute('data-person') || '', r = t.getAttribute('data-room') || '';
      var title = (t.getAttribute('data-title') || t.textContent).toLowerCase();
      var ok = (who === 'all' || (who === 'none' ? p === '' : p === who)) &&
               (room === 'all' || r === room) &&
               (!q || title.indexOf(q) > -1);
      t.hidden = !ok;
    });

    var any = false;
    arr(document.querySelectorAll('[data-group]')).forEach(function (g) {
      if (g.classList.contains('is-later') && !showLater) { g.hidden = true; return; }
      var n = arr(g.querySelectorAll('[data-item]')).filter(function (t) { return !t.hidden; }).length;
      if (n) any = true;
      if (g.getAttribute('data-group') === 'keep') {
        var empty = g.querySelector('.empty');
        if (empty) { empty.hidden = n > 0; setEmptyCopy(empty, filtered); }
        g.hidden = false;
      } else {
        g.hidden = n === 0;
      }
    });
    var pageEmpty = document.querySelector('[data-page-empty]');
    if (pageEmpty) { pageEmpty.hidden = any; setEmptyCopy(pageEmpty, filtered); }
    document.dispatchEvent(new CustomEvent('hg:refresh', { detail: { any: any, filtered: filtered } }));
  };
  if (form) {
    form.addEventListener('change', HG.refresh);
    form.addEventListener('input', HG.refresh);
    form.addEventListener('submit', function (e) { e.preventDefault(); });
  }
  document.addEventListener('click', function (e) {
    var reset = e.target.closest('[data-reset-filters]');
    if (!reset || !form) return;
    form.reset();
    HG.refresh();
    var first = form.querySelector('input[name="who"]:checked') || form.querySelector('input');
    if (first) first.focus();
    HG.say('Filters cleared. Showing everything.');
  });

  /* ---- complete / discard with Undo ------------------------------------ */
  function undoMs() {
    var v = getComputedStyle(document.documentElement).getPropertyValue('--undo-ms');
    return parseFloat(v) || 6000;
  }
  function titleOf(row) { var t = row.querySelector('.task__title'); return t ? t.textContent.trim() : 'Task'; }

  function pend(row, kind) {
    if (row.classList.contains('is-pending')) return;
    var title = titleOf(row);
    var meta = row.querySelector('.task__meta');
    row.setAttribute('data-meta-was', meta ? meta.textContent : '');
    row.classList.add('is-pending', kind === 'done' ? 'is-done' : 'is-discarded');
    row.setAttribute('data-kind', kind);
    if (kind === 'done' && meta) meta.textContent = 'Done by Julien just now';

    var bar = document.createElement('div');
    bar.className = 'undobar';
    bar.innerHTML =
      '<p class="undobar__text">' + (kind === 'done' ? 'Done' : 'Discarded') +
      '<span class="px">Leaves the list in a few seconds</span></p>' +
      '<button type="button" class="btn btn--secondary btn--sm undobar__btn">Undo' +
      '<span class="sr-only"> ' + (kind === 'done' ? 'done' : 'discard') + ': ' + esc(title) + '</span></button>' +
      '<span class="undobar__timer" aria-hidden="true"></span>';
    row.appendChild(bar);

    row._hgTimer = setTimeout(function () { leave(row); }, undoMs());
    HG.say(title + (kind === 'done' ? ' marked done.' : ' discarded.') + ' Undo is available for a few seconds.');
    // The Discard key has just disappeared: put focus on its replacement.
    if (kind === 'discard') bar.querySelector('.undobar__btn').focus();
  }

  function undo(row) {
    if (!row.classList.contains('is-pending')) return;
    clearTimeout(row._hgTimer);
    var kind = row.getAttribute('data-kind');
    var bar = row.querySelector('.undobar');
    var focusWasInBar = bar && bar.contains(document.activeElement);
    row.classList.remove('is-pending', 'is-done', 'is-discarded');
    var meta = row.querySelector('.task__meta');
    if (meta) meta.textContent = row.getAttribute('data-meta-was');
    if (bar) bar.remove();
    var box = row.querySelector('.check__input');
    if (box) box.checked = false;
    if (focusWasInBar) {
      var target = kind === 'discard' ? row.querySelector('.task__discard') : box;
      if (target) target.focus();
    }
    HG.say(titleOf(row) + ' is back on the list.');
  }

  function nextFocus(row) {
    function ok(el) { return el && el.matches('[data-item]') && !el.hidden && !el.classList.contains('is-pending'); }
    var n = row.nextElementSibling;
    while (n && !ok(n)) n = n.nextElementSibling;
    if (!n) { n = row.previousElementSibling; while (n && !ok(n)) n = n.previousElementSibling; }
    if (n) return n.querySelector('.check__input, .task__title');
    var group = row.closest('[data-group]');
    var head = group && group.querySelector('h2, h3');
    if (head) head.setAttribute('tabindex', '-1');
    return head;
  }

  function leave(row) {
    var hadFocus = row.contains(document.activeElement);
    var target = nextFocus(row);
    function finish() {
      // a discarded row leaves no trace: not even in the screen reader live region
      if (live.textContent.indexOf(titleOf(row)) > -1) live.textContent = '';
      row.remove();
      HG.refresh();
      if (hadFocus && target && document.contains(target)) target.focus();
    }
    if (reduce.matches) { finish(); return; }
    row.style.height = row.offsetHeight + 'px';
    row.classList.add('is-leaving');
    void row.offsetHeight;
    row.style.height = '0px';
    row.style.paddingTop = row.style.paddingBottom = '0px';
    row.style.borderWidth = '0px';
    setTimeout(finish, 300);
  }

  document.addEventListener('change', function (e) {
    var box = e.target;
    if (!box.classList || !box.classList.contains('check__input')) return;
    var row = box.closest('.task[data-item]');
    if (!row) return;
    if (box.checked) pend(row, 'done'); else undo(row);
  });
  document.addEventListener('click', function (e) {
    var d = e.target.closest('.task__discard');
    if (d && d.closest('.task[data-item]')) { pend(d.closest('.task'), 'discard'); return; }
    var u = e.target.closest('.undobar__btn');
    if (u) undo(u.closest('.task'));
  });

  /* ---- editor back link: go back where you came from ------------------- */
  arr(document.querySelectorAll('[data-back]')).forEach(function (a) {
    var ref = document.referrer.split('/').pop().split('?')[0];
    if (/^(now|upcoming|tasks)\.html$/.test(ref)) a.setAttribute('href', ref);
  });

  if (form) HG.refresh();
})();
