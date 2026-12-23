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

/* Places and items (planned feature): sample tree, shared rows, the place picker and the mockup-only variants.
   Query switches: ?name=things, ?nav=top, ?picker=tree. */
(function () {
  'use strict';
  var HG = window.HG;
  var params = new URLSearchParams(location.search);
  HG.params = params;
  function esc(s) { return String(s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  HG.esc = esc;

  /* ---- sample data ------------------------------------------------------ */
  var P = {};
  function place(id, name, parent) { P[id] = { id: id, name: name, parent: parent, kids: [] }; if (parent) P[parent].kids.push(id); }
  place('home', 'Home', null);
  place('kitchen', 'Kitchen', 'home');
  place('pantry', 'Pantry', 'kitchen');
  place('pantry-top', 'Top shelf', 'pantry');
  place('kitchen-top', 'Top shelf', 'kitchen');
  place('garage', 'Garage', 'home');
  place('cupboard', 'Left cupboard', 'garage');
  place('shelf', 'Top shelf', 'cupboard');
  place('low-shelf', 'Bottom shelf', 'cupboard');
  place('bench', 'Workbench', 'garage');
  place('wall', 'Storage wall', 'garage');
  place('unit', 'Unit B', 'wall');
  place('bay', 'Middle bay', 'unit');
  place('third', 'Third shelf', 'bay');
  place('crate', 'Blue crate', 'third');
  place('bag', 'Tool bag', 'crate');
  place('pocket', 'Side pocket', 'bag');
  place('tin', 'Small tin', 'pocket');
  place('attic', 'Attic', 'home');
  place('garden', 'Garden', 'home');
  place('shed', 'Shed', 'garden');

  var I = {};
  function item(id, name, at, more) { I[id] = Object.assign({ id: id, name: name, at: at }, more || {}); }
  item('tent', 'Tent', 'home', { pic: 1 });
  item('drill', 'Drill', 'shelf', { pic: 1, notes: 'The charger is in the same box.' });
  item('bits', 'Drill bits', 'shelf', {});
  item('bulbs', 'Light bulbs E27', 'shelf', { qty: 2, min: 4 });
  item('glue', 'Wood glue', 'shelf', { exp: '2026-12-04', qty: 1 });
  item('screws', 'Wall plugs and screws', 'tin', { qty: 40 });
  item('flour', 'Flour 1 kg', 'pantry-top', { qty: 1, min: 2, exp: '2027-03-02', pic: 1 });
  item('yeast', 'Yeast sachets', 'pantry-top', { qty: 3, exp: '2026-11-28' });
  item('tomatoes', 'Tinned tomatoes', 'pantry', { qty: 6, exp: '2027-08-14' });
  item('cream', 'Crème fraîche', 'kitchen', { exp: '2026-12-06', qty: 1 });
  item('tablets', 'Dishwasher tablets', 'kitchen', { qty: 8, min: 20 });
  item('seeds', 'Grass seed', 'shed', { exp: '2026-12-09' });

  if (params.has('empty')) { // a household with only Home and its rooms
    I = {};
    Object.keys(P).forEach(function (id) {
      if (P[id].parent && P[id].parent !== 'home') delete P[id]; else if (id !== 'home') P[id].kids = [];
    });
  }
  HG.P = P; HG.I = I;

  HG.chain = function (id) { var out = []; while (id) { out.unshift(P[id]); id = P[id].parent; } return out; };
  HG.pathText = function (id) { return HG.chain(id).map(function (p) { return p.name; }).join(' › '); };
  HG.pathHtml = function (id) { return '<span class="path">' + HG.chain(id).map(function (p) { return '<span>' + esc(p.name) + '</span>'; }).join('') + '</span>'; };
  HG.itemsIn = function (id) { return Object.keys(I).map(function (k) { return I[k]; }).filter(function (i) { return i.at === id; }); };
  function height(id) { return 1 + P[id].kids.reduce(function (m, k) { return Math.max(m, height(k)); }, 0); }

  var DAY = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'], MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  HG.date = function (iso) { var d = new Date(iso + 'T12:00:00Z'); return DAY[d.getUTCDay()] + ' ' + d.getUTCDate() + ' ' + MON[d.getUTCMonth()] + (d.getUTCFullYear() !== 2026 ? ' ' + d.getUTCFullYear() : ''); };
  HG.expText = function (i) { return (i.exp < HG.TODAY ? 'Expired ' : i.exp === HG.TODAY ? 'Expires today, ' : 'Expires ') + HG.date(i.exp); };

  /* ---- drawn stand-ins for pictures ------------------------------------ */
  HG.art = function (kind) {
    var shapes = kind === 'place'
      ? '<path fill="var(--ink-500)" d="M8 8h48v40H8z"/><path fill="var(--ink-950)" d="M12 12h40v10H12zM12 26h40v10H12zM12 40h40v4H12z"/><path fill="var(--cyan)" d="M16 16h8v6h-8z"/><path fill="var(--magenta)" d="M30 28h10v8H30z"/><path fill="var(--yellow)" d="M44 15h5v7h-5z"/>'
      : '<path fill="var(--cyan)" d="M12 18h34v12H12z"/><path fill="var(--magenta)" d="M46 20h10v8H46z"/><path fill="var(--ink-500)" d="M22 30h12v14H22z"/><path fill="var(--yellow)" d="M20 44h18v6H20z"/>';
    return '<svg viewBox="0 0 64 56" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><path fill="var(--ink-700)" d="M0 0h64v56H0z"/>' + shapes + '</svg>';
  };
  var NOPIC = '<svg viewBox="0 0 16 16" aria-hidden="true"><path fill="var(--text-faint)" d="M3 5h10v8H3zM5 3h6v2H5zM5 7v4h6V7z" fill-rule="evenodd"/></svg>';
  HG.GRIP = '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3 1h3v3H3zM10 1h3v3h-3zM3 6h3v3H3zM10 6h3v3h-3zM3 11h3v3H3zM10 11h3v3h-3z"/></svg>';

  HG.thumb = function (i) { return '<span class="thumb' + (i.pic ? '' : ' thumb--none') + '">' + (i.pic ? HG.art('item') : NOPIC) + '</span>'; };

  HG.itemRow = function (i, mark) {
    var sub = [];
    if (i.exp) sub.push(HG.expText(i));
    if (i.min !== undefined) sub.push('Keep at least ' + i.min);
    var qty = i.qty === undefined ? '' :
      '<span class="qty" role="group" aria-label="Quantity of ' + esc(i.name) + '">' +
      '<button class="btn btn--quiet btn--sm qty__key" type="button" data-step="-1" data-id="' + i.id + '" aria-label="One fewer ' + esc(i.name) + '">−</button>' +
      '<output class="qty__n">' + i.qty + '</output>' +
      '<button class="btn btn--quiet btn--sm qty__key" type="button" data-step="1" data-id="' + i.id + '" aria-label="One more ' + esc(i.name) + '">+</button></span>';
    return '<li class="lrow itemrow' + (mark ? ' is-marked' : '') + '">' + HG.thumb(i) +
      '<span class="lrow__main"><a class="lrow__name task__title" href="item.html?i=' + i.id + '">' + esc(i.name) + '</a>' +
      (sub.length ? '<span class="lrow__sub">' + sub.join(' · ') + '</span>' : '') + (mark ? '<span class="sr-only">Found item</span>' : '') + '</span>' + qty + '</li>';
  };

  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-step]');
    if (!b) return;
    var i = I[b.getAttribute('data-id')];
    i.qty = Math.max(0, Math.min(9999, i.qty + Number(b.getAttribute('data-step'))));
    b.parentNode.querySelector('.qty__n').textContent = i.qty;
    HG.say(i.name + ': ' + i.qty);
  });

  /* Reorder handles: arrow keys move the row among its neighbours (dragging is not drawn). */
  document.addEventListener('keydown', function (e) {
    var h = e.target.closest && e.target.closest('.lrow__handle[data-sort]');
    if (!h || (e.key !== 'ArrowUp' && e.key !== 'ArrowDown')) return;
    e.preventDefault();
    var li = h.closest('li'), other = e.key === 'ArrowUp' ? li.previousElementSibling : li.nextElementSibling;
    if (!other) return;
    li.parentNode.insertBefore(li, e.key === 'ArrowUp' ? other : other.nextElementSibling);
    h.focus();
    HG.say(h.getAttribute('aria-label') + ': moved ' + (e.key === 'ArrowUp' ? 'up' : 'down'));
  });

  /* ---- pictures --------------------------------------------------------- */
  HG.picture = function (host, has, kind, label) {
    function draw(on, focus) {
      host.innerHTML = on
        ? '<div class="pic"><div class="pic__frame" role="img" aria-label="Picture of ' + esc(label) + '">' + HG.art(kind) + '</div><div class="hkeys pic__keys">' +
          '<label class="btn btn--quiet btn--sm pic__file">Replace<span class="sr-only"> the picture</span><input type="file" accept="image/jpeg,image/png,image/webp" class="sr-only"></label>' +
          '<button type="button" class="btn btn--discard btn--sm" data-pic-remove>Remove<span class="sr-only"> the picture</span></button></div></div>'
        : '<div class="pic pic--none"><label class="btn btn--quiet btn--sm pic__file">Add a picture<input type="file" accept="image/jpeg,image/png,image/webp" class="sr-only"></label><span class="field__hint">Take a photo or choose a file.</span></div>';
      var input = host.querySelector('input');
      input.addEventListener('change', function () { draw(true, true); HG.say('Picture saved.'); });
      var rm = host.querySelector('[data-pic-remove]');
      if (rm) rm.addEventListener('click', function () {
        HG.confirm({ bar: 'Remove picture', title: 'Remove this picture?', text: 'The picture of ' + label + ' is erased. You can add another one.', keep: 'Keep it', go: 'Remove picture' }, function () { draw(false, true); HG.say('Picture removed.'); });
      });
      if (focus) host.querySelector('input, button').focus();
    }
    draw(has);
  };

  /* ---- confirmation dialog ---------------------------------------------- */
  HG.confirm = function (o, done) {
    var d = document.createElement('dialog');
    d.className = 'dialog';
    d.setAttribute('aria-labelledby', 'cf-title');
    d.innerHTML = '<div class="dialog__bar"><span>' + esc(o.bar) + '</span><span aria-hidden="true">■ ■</span></div><div class="dialog__body"><h2 class="h2" id="cf-title">' + esc(o.title) + '</h2><p>' + esc(o.text) + '</p></div>' +
      '<form class="dialog__actions" method="dialog"><button class="btn btn--quiet" value="keep" autofocus>' + esc(o.keep) + '</button><button class="btn btn--discard" value="go">' + esc(o.go) + '</button></form>';
    var from = document.activeElement;
    d.addEventListener('close', function () { var go = d.returnValue === 'go'; d.remove(); if (from) from.focus(); if (go && done) done(); });
    document.body.appendChild(d);
    d.showModal();
  };

  /* ---- choosing a place -------------------------------------------------
     o: { title, verb, start, moving (place id being moved), done(id), cancel() }
     Default "steps": one level at a time, with the path above and a search field. ?picker=tree: the whole tree. */
  HG.picker = function (host, o) {
    var tree = (o.mode || params.get('picker')) === 'tree';
    var here = o.start || 'home', q = '', open = {};
    HG.chain(here).forEach(function (p) { open[p.id] = true; });
    function inside(id) { return o.moving && HG.chain(id).some(function (p) { return p.id === o.moving; }); }
    function refusal(id) {
      if (inside(id)) return 'A place can’t go inside itself.';
      if (o.moving && HG.chain(id).length + height(o.moving) > 10) return 'That would make a path longer than 10 places.';
      if (o.moving && P[id].kids.some(function (k) { return k !== o.moving && P[k].name.toLowerCase() === P[o.moving].name.toLowerCase(); })) return P[id].name + ' already has a place called ' + P[o.moving].name + '. Rename one first.';
      return '';
    }
    host.innerHTML = '<div class="picker"><div class="picker__top"><label class="field"><span class="sr-only">Find a place</span><span class="search"><svg class="search__icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M2 2h8v2H4v6H2zM4 10h6v2H4zM10 4h2v6h-2zM12 12h2v2h-2zM10 10h2v2h-2z"/></svg><input class="input" type="search" placeholder="Find a place" autocomplete="off"></span></label><nav class="picker__path" aria-label="Path"></nav></div>' +
      '<ul class="picker__list"></ul><div class="picker__foot"><p class="picker__chosen" aria-live="polite"></p><p class="picker__note"></p><div class="picker__keys"><button type="button" class="btn btn--quiet" data-cancel>Cancel</button><button type="button" class="btn btn--primary" data-ok>' + esc(o.verb) + '</button></div></div></div>';
    var list = host.querySelector('.picker__list'), path = host.querySelector('.picker__path'), note = host.querySelector('.picker__note'), ok = host.querySelector('[data-ok]'), chosen = host.querySelector('.picker__chosen'), input = host.querySelector('input');
    function key(id, label, sub, extra) {
      return '<button type="button" class="btn btn--quiet picker__key' + (extra || '') + '" data-to="' + id + '"><span class="picker__name">' + label + (sub ? '<span class="lrow__sub">' + sub + '</span>' : '') + '</span>';
    }
    function branch(id, level) {
      var p = P[id], has = p.kids.length;
      var row = '<li style="--lvl:' + Math.min(level, 5) + '" class="picker__node">' +
        (has ? '<button type="button" class="btn btn--quiet btn--sm picker__fold" data-fold="' + id + '" aria-expanded="' + !!open[id] + '" aria-label="' + (open[id] ? 'Close ' : 'Open ') + esc(p.name) + '">' + (open[id] ? '−' : '+') + '</button>' : '<span class="picker__fold"></span>') +
        key(id, esc(p.name), inside(id) ? 'Can’t move here' : '', id === here ? ' is-on' : '') + '</button></li>';
      if (has && open[id]) p.kids.forEach(function (k) { row += branch(k, level + 1); });
      return row;
    }
    function draw(focus) {
      path.hidden = tree || !!q;
      path.innerHTML = HG.chain(here).map(function (p) { return '<button type="button" class="btn btn--quiet btn--sm" data-to="' + p.id + '"' + (p.id === here ? ' aria-current="location"' : '') + '>' + esc(p.name) + '</button>'; }).join('<span aria-hidden="true">›</span>');
      if (q) {
        var hits = Object.keys(P).filter(function (id) { return HG.matches(P[id].name, q); });
        list.innerHTML = hits.length ? hits.map(function (id) { return '<li>' + key(id, esc(P[id].name), esc(HG.pathText(id))) + '</button></li>'; }).join('') : '<li class="picker__none">No place is called that.</li>';
      } else if (tree) {
        list.innerHTML = branch('home', 0);
      } else {
        list.innerHTML = P[here].kids.length ? P[here].kids.map(function (id) { return '<li>' + key(id, esc(P[id].name), inside(id) ? 'Can’t move here' : '') + '<span class="picker__go" aria-hidden="true">›</span></button></li>'; }).join('') : '<li class="picker__none">No places inside ' + esc(P[here].name) + '.</li>';
      }
      var why = refusal(here);
      chosen.innerHTML = 'Chosen: <b>' + esc(HG.pathText(here)) + '</b>';
      note.textContent = why;
      note.hidden = !why;
      ok.setAttribute('aria-disabled', why ? 'true' : 'false');
      if (focus) { var f = list.querySelector(focus) || path.querySelector('[aria-current]') || list.querySelector('[data-to]'); if (f) f.focus(); }
    }
    host.firstChild.addEventListener('click', function (e) {
      var b = e.target.closest('button');
      if (!b) return;
      if (b.hasAttribute('data-fold')) { var id = b.getAttribute('data-fold'); open[id] = !open[id]; draw('[data-fold="' + id + '"]'); }
      else if (b.hasAttribute('data-to')) {
        here = b.getAttribute('data-to');
        if (q) { q = ''; input.value = ''; HG.chain(here).forEach(function (p) { open[p.id] = true; }); }
        draw(tree ? '.picker__key[data-to="' + here + '"]' : '.nothing');
        HG.say(HG.pathText(here) + ' chosen.');
      } else if (b.hasAttribute('data-cancel')) { if (o.cancel) o.cancel(); }
      else if (b.hasAttribute('data-ok') && ok.getAttribute('aria-disabled') !== 'true') o.done(here);
    });
    input.addEventListener('input', function () { q = input.value.trim(); draw(); });
    draw();
  };
  HG.pick = function (o) {
    var d = document.createElement('dialog'), from = document.activeElement;
    d.className = 'dialog dialog--sheet';
    d.setAttribute('aria-labelledby', 'pk-title');
    d.innerHTML = '<div class="dialog__bar"><span id="pk-title">' + esc(o.title) + '</span><span aria-hidden="true">■ ■</span></div><div class="dialog__host"></div>';
    document.body.appendChild(d);
    d.addEventListener('close', function () { d.remove(); if (from) from.focus(); });
    HG.picker(d.querySelector('.dialog__host'), { verb: o.verb, start: o.start, moving: o.moving, cancel: function () { d.close(); }, done: function (id) { d.close(); o.done(id); } });
    d.showModal();
    var at = d.querySelector('[aria-current="location"]') || d.querySelector('.picker__key.is-on');
    if (at) at.focus(); // not the search field: a phone would open its keyboard over the list
  };

  /* Search: ignores case and accents, and forgives one typing mistake. */
  function fold(s) { return s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase(); }
  function near(a, b) {
    if (Math.abs(a.length - b.length) > 1) return false;
    var i = 0; while (i < a.length && a[i] === b[i]) i++;
    return a.slice(i + 1) === b.slice(i + 1) || a.slice(i + 1) === b.slice(i) || a.slice(i) === b.slice(i + 1) ||
      (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2));
  }
  HG.matches = function (name, q) {
    var n = fold(name); q = fold(q);
    if (n.indexOf(q) > -1) return true;
    return q.length > 3 && n.split(/\s+/).some(function (w) { return near(w.slice(0, q.length), q) || near(w, q); });
  };

  /* ---- mockup-only variants: the screen's name and where it sits in the menu ---- */
  var link = document.querySelector('[data-places-link]');
  if (link) {
    if (params.get('name') === 'things') {
      document.querySelectorAll('[data-places-name]').forEach(function (el) { el.textContent = 'Things'; });
      document.title = document.title.replace(/^Places/, 'Things');
    }
    if (params.get('nav') === 'top') {
      var end = document.querySelector('.rail__end'), copy = document.createElement('a');
      copy.className = 'btn btn--quiet btn--sm rail__house';
      copy.href = link.getAttribute('href');
      if (link.hasAttribute('aria-current')) copy.setAttribute('aria-current', 'page');
      copy.textContent = link.textContent.trim();
      end.insertBefore(copy, end.firstChild);
      link.parentNode.classList.remove('nav--5');
      link.classList.add('nav__item--house'); // phone bar back to four; the computer rail keeps it
    }
    var keep = ['name', 'nav', 'picker'].filter(function (k) { return params.has(k); });
    if (keep.length) document.addEventListener('click', function (e) {
      var a = e.target.closest('a[href]');
      if (!a) return;
      var u = new URL(a.getAttribute('href'), location.href);
      if (!/\/(places|place|item|lists|label|choose|house)\.html$/.test(u.pathname)) return;
      keep.forEach(function (k) { if (!u.searchParams.has(k)) u.searchParams.set(k, params.get(k)); });
      a.href = u.href;
    }, true);
  }
})();
