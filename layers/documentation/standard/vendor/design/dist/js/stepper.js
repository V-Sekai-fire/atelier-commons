// Turns <input type="range" data-unit="px"> into a stepper: arrows, a value to type, and a fill that is dragged (Shift: ten times finer).
// The range input stays the source: read its value and listen to its input event. After the NixieFX stepper in atelier-editor (MIT, LICENSES/NixieFX.txt).
(() => {
  const make = (tag, cls) => Object.assign(document.createElement(tag), { className: cls || '' });
  function stepper(range) {
    const box = make('div', 'step'), fill = make('i'), track = make('span'), value = make('input'), unit = make('span'), name = range.getAttribute('aria-label') || '';
    range.replaceWith(box);
    Object.assign(value, { type: 'number', min: range.min, max: range.max, step: range.step });
    value.setAttribute('aria-label', name + ' value');
    const set = v => { range.value = v; range.dispatchEvent(new Event('input', { bubbles: true })); };
    const arrow = (icon, way) => { const b = make('button'); b.type = 'button'; b.ariaLabel = (way < 0 ? 'Decrease ' : 'Increase ') + name; b.append(make('i', 'ic ic-' + icon)); b.onclick = () => set(+range.value + way * (+range.step || 1)); return b; };
    unit.textContent = range.dataset.unit || '';
    track.append(value, unit, range);
    track.title = 'Drag to adjust, Shift for fine control, click to type';
    box.append(fill, arrow('chevron-left', -1), track, arrow('chevron-right', 1));
    const show = () => { if (document.activeElement !== value) value.value = range.value; box.style.setProperty('--amount', 100 * (range.value - range.min) / (range.max - range.min) + '%'); };
    range.addEventListener('input', show);
    value.onchange = () => set(value.value);
    value.onblur = show;
    value.onkeydown = e => { if (e.key === 'Enter') value.blur(); };
    range.addEventListener('pointerdown', e => {
      if (e.button) return;
      e.preventDefault();
      document.activeElement.blur();
      range.setPointerCapture(e.pointerId);
      let at = +range.value, x = e.clientX, moved = false;
      range.onpointermove = m => {
        if (!moved && Math.abs(m.clientX - x) < 3) return;
        moved = true;
        at = Math.max(+range.min, Math.min(+range.max, at + (m.clientX - x) * (range.max - range.min) / box.clientWidth * (m.shiftKey ? .1 : 1)));
        x = m.clientX;
        set(at);
      };
      range.onpointerup = () => { range.onpointermove = range.onpointerup = null; if (!moved) { value.focus(); value.select(); } };
    });
    show();
  }
  document.querySelectorAll('input[type=range][data-unit]').forEach(stepper);
})();
