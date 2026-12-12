async ({scene, apple, capture}) => {
  const panel = document.querySelector('.on');
  const heading = panel.querySelector('h1');
  const body = panel.querySelector('header p');
  const phone = panel.querySelector('.phone');
  const copy = {
    remote: ['Control your<br>computer.', 'Change slides, scroll and type on your Mac or Windows PC without leaving the stage.'],
    keyboard: ['Search from<br>the stage.', 'Click the search box on your computer. Tap Deck’s keyboard button to type or dictate.'],
    shortcut: ['Keyboard<br>shortcuts.', 'Tap Ctrl, then A to select all on Windows. On Mac, use Command and A.'],
    scroll: ['Take the next<br>question.', 'Hold the scroll button and slide your thumb to read questions on the big screen.'],
    watch: ['Or use<br>your wrist.', 'Double tap for the next slide. Flick your wrist to go forward or back.']
  };
  heading.innerHTML = copy[scene][0];
  body.textContent = copy[scene][1];
  if (scene === 'watch') {
    if (!apple) {
      heading.innerHTML = 'Coming to<br>Wear OS.';
      body.textContent = 'Soon you’ll be able to change slides from your Pixel Watch.';
      body.insertAdjacentHTML('afterend', '<p style="font-size:40px;margin-top:25px">Available now on Apple Watch.</p>');
      const product = panel.querySelector('.watch');
      const rings = panel.querySelector('.rings');
      rings.style.transformOrigin = '660px 1610px';
      window.watchFrame = t => {
        const reveal = 1 - Math.pow(1 - Math.min(t / .9, 1), 3);
        product.style.transform = 'translateY(' + (1-reveal)*110 + 'px) scale(' + (.88 + .12*reveal) + ')';
        rings.style.transform = 'scale(' + (.9 + .06*t) + ')';
      };
      return;
    }
    body.insertAdjacentHTML('afterend', '<p style="font-size:40px;margin-top:25px">Apple Watch supported now. Wear OS coming.</p>');
    return;
  }
  const screen = phone.querySelector('img');
  screen.src = capture;
  await screen.decode();
  const hero = scene === 'remote';
  const width = hero ? (apple ? 805 : 632) : (apple ? 619 : 502);
  const top = (apple ? 2868 : 2347) - Math.round(width * 2868 / 1320) - (apple ? 115 : 87);
  phone.style.cssText = '--w:'+width+'px;top:'+top+'px;left:'+(hero ? (1320-width)/2 : 1228-width)+'px';
  if (!hero) {
    const scroll = scene === 'scroll';
    const typing = scene === 'keyboard';
    if (scroll) panel.classList.replace('night','amber');
    if (scene === 'shortcut') panel.classList.replace('night','coral');
    const slide = panel.querySelector('.slide');
    panel.querySelector('.laptop').style.top = (apple ? 951 : 870)+'px';
    const steps = panel.querySelector('.steps');
    steps.style.top = (apple ? 1900 : 1690)+'px';
    const labels = typing ? ['Click.', 'Type.'] : scroll ? ['Hold.', 'Slide.'] : ['Ctrl', 'A'];
    steps.innerHTML = labels.map(label => '<li>'+label+'</li>').join('');
    if (scroll) {
      slide.innerHTML = '<h2>Audience Q&amp;A</h2><div class="questions"></div>';
      for (const question of ['Launch date?', 'Free trial?', 'Live demo?', 'Offline access?', 'How do I join?']) {
        const row = document.createElement('div');
        row.textContent = question;
        slide.querySelector('.questions').append(row);
      }
    } else if (typing) {
      slide.innerHTML = '<h2>Search the web</h2><div class="field"><span class="query">solar eclipse</span></div>';
    } else {
      slide.innerHTML = '<h2>Meeting notes</h2><div class="field"><span class="selection">Launch on Friday</span></div>';
    }
    if (!apple) {
      const button = document.createElement('div');
      button.className = 'focus-key';
      if (!scroll) phone.append(button);
    }
  }
  // Recompute the golden template's arc centers after moving the devices.
  panel.querySelector('.rings').remove();
}
