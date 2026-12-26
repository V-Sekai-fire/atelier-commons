// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: Apache-2.0
//
// card_player.js: the cards of an index page. A card has a picture side and a word side, and a button turns
// it over. The figure on the picture side is a Lottie loop, played with ThorVG's web canvas from local
// files: slowly while the card is in view, and further while the reader's pointer or focus is on the card.
// The card leans toward the pointer. A reader who asks for less motion gets none of it: no loop, no lean,
// and a turn with no flip. Without this script a card shows both sides, one under the other.
(function () {
  var base = document.currentScript.src.replace(/[^/]*$/, '');
  var cards = Array.prototype.slice.call(document.querySelectorAll('.term-card'));
  if (!cards.length) return;
  var root = document.documentElement;
  var still = window.matchMedia('(prefers-reduced-motion: reduce)');
  var said = document.querySelector('.term-said');
  // The most loops that are drawn at once, and how often they are drawn. A loop is small and slow, so a
  // low rate is enough, and a page of many cards costs what a few cost.
  var MOST = 8;
  var DRAWS_A_SECOND = 20;
  root.classList.add('cards-live');

  // ---- turning ---------------------------------------------------------------------------------------
  function turn(card, back) {
    var button = card.querySelector('.term-turn button');
    card.classList.toggle('turned', back);
    button.setAttribute('aria-pressed', back ? 'true' : 'false');
    button.textContent = back ? 'Turn back' : 'Turn over';
    if (said) said.textContent = card.querySelector('.term-title').textContent + ': ' + (back ? 'the word side' : 'the picture side');
  }
  cards.forEach(function (card) {
    card.querySelector('.term-turn button').addEventListener('click', function () {
      turn(card, !card.classList.contains('turned'));
    });
    // A press on the card itself turns it, unless it is on a link, on the button or on selected text.
    card.querySelector('.term-sides').addEventListener('click', function (event) {
      if (event.target.closest('a, button, .source-value')) return;
      if (String(window.getSelection())) return;
      turn(card, !card.classList.contains('turned'));
    });
    // Focus that reaches the side that is turned away brings that side forward.
    card.querySelector('.term-back').addEventListener('focusin', function () { turn(card, true); });
    card.querySelector('.term-front').addEventListener('focusin', function () { turn(card, false); });
    // The lean toward the pointer, and where the shine of a foil card is.
    card.addEventListener('pointermove', function (event) {
      if (still.matches) return;
      var box = card.getBoundingClientRect();
      var x = (event.clientX - box.left) / box.width, y = (event.clientY - box.top) / box.height;
      card.style.setProperty('--lean-x', ((0.5 - y) * 8).toFixed(2) + 'deg');
      card.style.setProperty('--lean-y', ((x - 0.5) * 8).toFixed(2) + 'deg');
      card.style.setProperty('--shine-x', (x * 100).toFixed(1) + '%');
      card.style.setProperty('--shine-y', (y * 100).toFixed(1) + '%');
    });
    function rest() {
      card.style.removeProperty('--lean-x');
      card.style.removeProperty('--lean-y');
      card.style.removeProperty('--shine-x');
      card.style.removeProperty('--shine-y');
    }
    card.addEventListener('pointerleave', rest);
    card.addEventListener('pointerenter', function () { card.dataset.near = '1'; });
    card.addEventListener('pointerleave', function () { delete card.dataset.near; });
    card.addEventListener('focusin', function () { card.dataset.near = '1'; });
    card.addEventListener('focusout', function () { delete card.dataset.near; rest(); });
  });

  // ---- the loops -------------------------------------------------------------------------------------
  var engine = null;
  function load() {
    if (engine) return engine;
    engine = new Promise(function (resolve, reject) {
      var script = document.createElement('script');
      script.src = base + 'webcanvas.js';
      script.onload = function () {
        ThorVG.init({ renderer: 'sw', locateFile: function (file) { return base + file; } }).then(resolve, reject);
      };
      script.onerror = function () { reject(new Error('the player did not load')); };
      document.head.appendChild(script);
    });
    return engine;
  }
  function dark() {
    var set = root.getAttribute('data-theme');
    if (set) return set === 'observatory' || set === 'dark';
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  // A loop is written in the colours of the light scheme. For the dark scheme each colour is exchanged
  // for the one of the same role.
  function coloured(source) {
    var text = source.textContent;
    if (!dark()) return text;
    var light = source.dataset.light.slice(1, -1).split(';'), night = source.dataset.dark.slice(1, -1).split(';');
    return text.split(/(\[[0-9.]+,[0-9.]+,[0-9.]+,1\])/).map(function (piece) {
      var at = light.indexOf(piece);
      return at < 0 ? piece : night[at];
    }).join('');
  }
  var running = new Map();
  var failed = false;
  function fail(error) {
    failed = true;
    root.setAttribute('data-card-test', 'error: ' + error.message);
  }
  function open(card) {
    if (running.has(card) || failed) return;
    var holder = card.querySelector('.term-picture');
    var source = holder.querySelector('script.figure-loop');
    var state = { ready: false, gone: false, range: null, since: 0 };
    running.set(card, state);
    load().then(function (TVG) {
      if (state.gone) return;
      var text = coloured(source);
      var lot = JSON.parse(text);
      var element = document.createElement('canvas');
      element.className = 'figure-canvas';
      element.setAttribute('aria-hidden', 'true');
      holder.appendChild(element);
      var ratio = Math.min(window.devicePixelRatio || 1, 2);
      var width = Math.max(1, Math.round(holder.clientWidth * ratio));
      var height = Math.max(1, Math.round(width * lot.h / lot.w));
      var animation = new TVG.LottieAnimation();
      animation.load(text);
      var picture = animation.picture;
      picture.size(width, height);
      var canvas = new TVG.Canvas(element, { width: width, height: height, enableDevicePixelRatio: false });
      canvas.add(picture);
      // ThorVG gives the element the size of its pixels. It is to be as large as the picture under it, on a
      // dense screen and after the card changes its width too.
      element.style.width = '100%';
      element.style.height = '100%';
      state.rate = lot.fr;
      state.ranges = {};
      lot.markers.forEach(function (marker) { state.ranges[marker.cm] = marker; });
      state.element = element;
      state.draw = function (frame) { animation.frame(frame); canvas.update().render(); };
      state.close = function () {
        element.remove();
        [canvas, animation].forEach(function (thing) {
          try { if (thing.destroy) thing.destroy(); else if (thing.delete) thing.delete(); } catch (error) { /* already freed */ }
        });
      };
      state.ready = true;
      card.classList.add('figure-playing');
      wake();
    }).catch(fail);
  }
  function close(card) {
    var state = running.get(card);
    if (!state) return;
    state.gone = true;
    running.delete(card);
    card.classList.remove('figure-playing');
    if (state.close) state.close();
  }
  var awake = false, last = 0;
  function wake() {
    if (awake) return;
    awake = true;
    requestAnimationFrame(tick);
  }
  function tick(now) {
    if (!running.size || still.matches || document.hidden) { awake = false; return; }
    if (now - last >= 1000 / DRAWS_A_SECOND) {
      last = now;
      running.forEach(function (state, card) {
        if (!state.ready) return;
        var name = card.dataset.near ? 'active' : 'idle';
        if (state.range !== name) { state.range = name; state.since = now; }
        var marker = state.ranges[name];
        // The last frame of a range is the first of its next turn, so it is not drawn twice.
        state.draw(marker.tm + ((now - state.since) / 1000 * state.rate) % marker.dr);
      });
    }
    requestAnimationFrame(tick);
  }
  var inView = new Set();
  // The card that the gate's test draws stays open, in view or not.
  var held = null;
  function settle() {
    if (still.matches) { Array.from(running.keys()).forEach(close); return; }
    Array.from(running.keys()).forEach(function (card) { if (!inView.has(card) && card !== held) close(card); });
    inView.forEach(function (card) { if (running.size < MOST) open(card); });
  }
  if ('IntersectionObserver' in window) {
    var watch = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) inView.add(entry.target); else inView.delete(entry.target);
      });
      settle();
    }, { threshold: 0.25 });
    cards.forEach(function (card) { watch.observe(card); });
  }
  if (still.addEventListener) still.addEventListener('change', settle);
  document.addEventListener('visibilitychange', function () { if (!document.hidden && running.size) wake(); });

  // The gate opens a page with #card-test: the first card's loop is drawn at the middle of each range, the
  // card is turned by its button, and the result is written on the root element, where a dump of the page
  // shows it. With #card-test-still the gate asks for less motion, and no loop may be open.
  if (location.hash === '#card-test' || location.hash === '#card-test-still') {
    var first = cards[0];
    if (location.hash === '#card-test-still' || still.matches) {
      turn(first, true);
      // The player is told that the card is in view, as the browser tells it, and must open no loop. Nothing
      // here waits for the browser, so a busy machine gives the same answer.
      inView.add(first);
      settle();
      root.setAttribute('data-card-test', 'still: ' + running.size + ' loops; turned: ' + first.classList.contains('turned'));
    } else {
      held = first;
      open(first);
      load().then(function () {
        var state = running.get(first);
        var names = Object.keys(state.ranges);
        names.forEach(function (name) { state.draw(state.ranges[name].tm + state.ranges[name].dr / 2); });
        var drawn = state.element, under = state.element.parentNode;
        var fits = Math.abs(drawn.offsetWidth - under.clientWidth) <= 1 && Math.abs(drawn.offsetHeight - under.clientHeight) <= 1;
        first.querySelector('.term-turn button').click();
        root.setAttribute('data-card-test', (fits ? 'whole; ' : 'cut off: ' + drawn.offsetWidth + ' by ' + drawn.offsetHeight +
          ' in ' + under.clientWidth + ' by ' + under.clientHeight + '; ') + 'drawn ' + names.join(' and ') + ' of ' + cards.length + ' cards; turned: ' +
          first.classList.contains('turned') + '; pressed: ' + first.querySelector('.term-turn button').getAttribute('aria-pressed'));
      }).catch(fail);
    }
  }
})();
