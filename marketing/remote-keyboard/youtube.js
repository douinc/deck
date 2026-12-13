async ({scene, logo, stores}) => {
  const panel = document.querySelector('.on');
  panel.dataset.shot = scene;
  const title = panel.querySelector('h1');
  const copy = panel.querySelector('header p');
  const titles = {
    aim: ['Aim your phone.', 'Hold the pointer to aim. On Mac, the cursor snaps to buttons and links. Tap to click.'],
    trackpad: ['Or slide your thumb.', 'Use your phone as a trackpad. Tap the pointer to start presenting.'],
    keyboard: ['Type from the stage.', 'Search on your computer with your phone’s keyboard.'],
    dictation: ['Speak to type.', 'Use iPhone Dictation or Samsung voice input to type on your computer.'],
    shortcut: ['Keyboard shortcuts.', 'Tap Ctrl, then A to select all on Windows. Use Command and A on Mac.'],
    scroll: ['Take the next question.', 'Hold the scroll button and slide your thumb to browse the audience Q&A.'],
    watch: ['Present from<br>your wrist.', 'Double tap to advance. Flick your wrist to move forward or back.']
  };
  const icon = new Image();
  icon.alt = '';
  icon.src = logo;
  await icon.decode();
  if (scene === 'end') {
    panel.querySelector('.phone').remove();
    const downloads = document.createElement('div');
    downloads.className = 'downloads';
    for (const store of stores) {
      const column = document.createElement('div');
      const qr = new Image();
      qr.src = store.qr;
      const badge = new Image();
      badge.src = store.badge;
      await Promise.all([qr.decode(), badge.decode()]);
      column.append(qr, badge);
      downloads.append(column);
    }
    panel.append(downloads);
    title.replaceChildren(icon, 'Deck');
    copy.innerHTML = 'Control your Mac or Windows PC<br>from iPhone or Android.';
    panel.querySelector('header').insertAdjacentHTML('beforeend','<span class="site">deck.dou.so</span>');
  } else {
    const brand = document.createElement('div');
    brand.className = 'brand';
    brand.append(icon, 'Deck');
    panel.append(brand);
    [title.innerHTML,copy.textContent] = titles[scene];
  }
  if (scene === 'watch') {
    panel.querySelector('.watch').style.setProperty('top','68px','important');
    panel.querySelector('header p:last-child').textContent = 'On Apple Watch now. Wear OS coming soon.';
  }
  await document.fonts.ready;
  while (title.offsetHeight > 150 && parseFloat(getComputedStyle(title).fontSize)>100 && !['watch','end'].includes(scene)) {
    title.style.fontSize = (parseFloat(getComputedStyle(title).fontSize)-3)+'px';
  }
  const header = panel.querySelector('header');
  window.filmFrame = t => {
    if (scene === 'watch') window.watchFrame(t);
    else if (scene !== 'end') window.phoneFrame(t);
    const reveal = 1-Math.pow(1-Math.min(1,t/.36),3);
    header.style.transform = 'translateY('+(1-reveal)*24+'px)';
  };
}
