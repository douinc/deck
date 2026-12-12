async ({scene, logo}) => {
  const panel = document.querySelector('.on');
  panel.dataset.shot = scene;
  const title = panel.querySelector('h1');
  const copy = panel.querySelector('header p');
  const phone = panel.querySelector('.phone');
  const titles = {
    aim: ['Aim your phone.', 'Hold the pointer to aim. On Mac, the cursor snaps to buttons and links. Tap to click.'],
    trackpad: ['Or slide your thumb.', 'Use your phone as a trackpad. Tap the pointer to start presenting.'],
    keyboard: ['Type from the stage.', 'Search on your computer with your phone’s keyboard.'],
    dictation: ['Speak to type.', 'Use iPhone Dictation or Samsung voice input to type on your computer.'],
    shortcut: ['Keyboard shortcuts.', 'Tap Ctrl, then A to select all on Windows. Use Command and A on Mac.'],
    scroll: ['Take the next question.', 'Hold the scroll button and slide your thumb to browse the audience Q&A.'],
    watch: ['Present from<br>your wrist.', 'Double tap to advance. Flick your wrist to move forward or back.']
  };
  if (scene === 'end') {
    title.innerHTML = '<img alt="">Deck';
    title.firstChild.src = logo;
    await title.firstChild.decode();
    copy.innerHTML = 'Control your Mac or Windows PC<br>from iPhone or Android.';
    panel.querySelector('header').insertAdjacentHTML('beforeend','<span class="site">deck.dou.so</span>');
  } else {
    panel.insertAdjacentHTML('beforeend','<div class="brand">Deck</div>');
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
    if (scene === 'end') phone.style.transform = 'translateX('+(1-reveal)*140+'px) rotate(7deg)';
  };
}
