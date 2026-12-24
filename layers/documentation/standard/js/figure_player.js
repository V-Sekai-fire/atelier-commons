// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: Apache-2.0
//
// figure_player.js: plays the Lottie form of a stepped figure with ThorVG's web canvas, from local files.
// A figure shows its static picture, which is its last frame, until the reader presses Play. It then
// plays once and stops. Step shows the figure up to the next step. Nothing starts by itself, so a reader
// who asks for less motion gets none.
(function () {
  var base = document.currentScript.src.replace(/[^/]*$/, '');
  var figures = document.querySelectorAll('.source-figure[data-lottie]');
  if (!figures.length) return;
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
    var set = document.documentElement.getAttribute('data-theme');
    if (set) return set === 'observatory' || set === 'dark';
    return window.matchMedia('(prefers-color-scheme: dark)').matches;
  }
  figures.forEach(function (figure) {
    var holder = figure.querySelector('.figure-picture');
    var controls = document.createElement('p');
    controls.className = 'figure-controls';
    var play = document.createElement('button');
    var step = document.createElement('button');
    var status = document.createElement('span');
    play.type = step.type = 'button';
    play.className = 'btn primary';
    step.className = 'btn';
    play.textContent = 'Play';
    step.textContent = 'Step';
    status.className = 'lab';
    status.setAttribute('aria-live', 'polite');
    controls.appendChild(play);
    controls.appendChild(step);
    controls.appendChild(status);
    holder.after(controls);

    var state = null;
    function open() {
      if (state) return Promise.resolve(state);
      var source = figure.querySelector('script.figure-lottie[data-scheme="' + (dark() ? 'dark' : 'light') + '"]');
      return Promise.all([load(), Promise.resolve(source.textContent)]).then(function (got) {
        var TVG = got[0];
        var lot = JSON.parse(got[1]);
        var element = document.createElement('canvas');
        element.className = 'figure-canvas';
        element.setAttribute('aria-hidden', 'true');
        holder.appendChild(element);
        var ratio = window.devicePixelRatio || 1;
        var width = Math.max(1, Math.round(holder.clientWidth * ratio));
        var height = Math.max(1, Math.round(width * lot.h / lot.w));
        var animation = new TVG.LottieAnimation();
        animation.load(got[1]);
        var picture = animation.picture;
        picture.size(width, height);
        var canvas = new TVG.Canvas(element, { width: width, height: height, enableDevicePixelRatio: false });
        canvas.add(picture);
        element.style.width = '100%';
        element.style.height = 'auto';
        figure.classList.add('figure-playing');
        state = { lot: lot, last: lot.op - lot.ip - 1, frame: 0, playing: false, at: 0,
          draw: function (frame) { state.frame = frame; animation.frame(frame); canvas.update().render(); } };
        return state;
      });
    }
    function label() {
      play.textContent = state && state.playing ? 'Pause' : state && state.frame >= state.last ? 'Replay' : 'Play';
    }
    function fail(error) {
      status.textContent = 'The figure could not be played: ' + error.message;
      document.documentElement.setAttribute('data-figure-test', 'error: ' + error.message);
    }
    function run(from) {
      var start = performance.now();
      state.playing = true;
      label();
      function tick(now) {
        if (!state.playing) return;
        var frame = Math.min(state.last, from + (now - start) / 1000 * state.lot.fr);
        state.draw(frame);
        if (frame >= state.last) { state.playing = false; label(); return; }
        requestAnimationFrame(tick);
      }
      requestAnimationFrame(tick);
    }
    play.addEventListener('click', function () {
      open().then(function () {
        if (state.playing) { state.playing = false; label(); return; }
        run(state.frame >= state.last ? 0 : state.frame);
      }).catch(fail);
    });
    step.addEventListener('click', function () {
      open().then(function () {
        state.playing = false;
        var markers = state.lot.markers || [];
        state.at = state.at >= markers.length ? 1 : state.at + 1;
        var marker = markers[state.at - 1];
        state.draw(Math.min(state.last, marker.tm + marker.dr - 1));
        status.textContent = 'Step ' + state.at + ' of ' + markers.length + ': ' + marker.cm;
        label();
      }).catch(fail);
    });
    // The gate opens a page with #figure-test: the first figure is stepped once and the result is written
    // on the root element, where a dump of the page shows it.
    if (location.hash === '#figure-test' && figure === figures[0]) {
      open().then(function () {
        var marker = state.lot.markers[0];
        state.draw(marker.tm + marker.dr - 1);
        document.documentElement.setAttribute('data-figure-test', 'drawn ' + state.lot.markers.length + ' steps');
      }).catch(fail);
    }
  });
})();
