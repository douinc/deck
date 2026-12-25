({scene, layout}) => {
  const panel = document.querySelector('.on');
  const phone = panel.querySelector('.phone');
  const slide = panel.querySelector('.slide');
  const steps = panel.querySelector('.steps');
  const touch = document.createElement('div');
  touch.className = 'touch';
  phone.append(touch);
  const ease = x => .5 - .5 * Math.cos(Math.PI * Math.min(1, Math.max(0,x)));
  const pulse = (t,at) => Math.exp(-(((t-at)/.14)**2));

  // Positions come from the app itself (captures/layout.json), in percent of the screen
  function contact(button,dx,dy,intensity) {
    const {x: left, y: top, size} = layout[button];
    const x = left+dx, y = top+dy;
    touch.style.width = size+.5+'%';
    touch.style.left = x+'%';
    touch.style.top = y+'%';
    touch.style.opacity = intensity;
    touch.style.scale = 1.2-.22*intensity;
  }

  function caption(title, description, first, second) {
    panel.querySelector('h1').innerHTML = title;
    panel.querySelector('header p').textContent = description;
    steps.innerHTML = '<li>'+first+'</li><li>'+second+'</li>';
  }

  function pointerDemo() {
    const aim = scene === 'aim';
    panel.classList.replace('night', aim ? 'amber' : 'mint');
    if (aim) {
      caption('Aim your<br>phone.', 'Hold the pointer and aim. The cursor snaps to nearby buttons and links.', 'Aim.', 'Tap.');
    } else {
      caption('Use it as<br>a trackpad.', 'Slide your thumb from the pointer. Snap to Buttons helps you hit small targets.', 'Slide.', 'Tap.');
    }
    slide.innerHTML = '<h2>'+(aim?'Team meeting':'Project update')+'</h2><div class="target"></div>';
    const target = slide.querySelector('.target');
    const cursor = panel.querySelector('.cursor');
    slide.append(cursor);
    const start = aim ? 'Join meeting' : 'Present';
    const end = aim ? 'Joined ✓' : 'Presenting ✓';
    return t => {
      const move = ease((t-.47)/1.42);
      const snap = ease((t-1.84)/.21);
      const hold = ease((t-.21)/.18)*(1-ease((t-2.14)/.19));
      const click = pulse(t,2.67);
      if (aim) phone.style.transform = 'rotate('+(-8*move*(1-ease((t-2.95)/.73)))+'deg)';
      const drag = aim || t>2.36 ? 0 : move;
      contact('pointer',-25*drag,-21*drag,hold+click);
      // Approach from above the phone in Aim mode and beside it in Trackpad mode.
      const x = aim ? 882-398*move-213*snap : 443-118*move-54*snap;
      const y = aim ? 142+58*move+4*snap : 528-211*move-113*snap;
      cursor.style.left = x+'px';
      cursor.style.top = y+'px';
      cursor.style.transform = 'scale('+(1-.24*click)+')';
      target.classList.toggle('locked',t>=1.9 && t<2.68);
      target.classList.toggle('clicked',t>=2.68);
      target.textContent = t>=2.68 ? end : start;
      target.style.transform = 'scale('+(1-.075*click)+')';
    };
  }

  function createKeyboard() {
    const mask = document.createElement('div');
    mask.className = 'key-mask';
    phone.append(mask);
    mask.innerHTML = '<div class="keyboard"><div class="echo"><output></output></div></div>';
    const keyboard = mask.firstElementChild;
    const keys = new Map();
    for (const row of [[...'qwertyuiop'],[...'asdfghjkl'],['⇧',...'zxcvbnm','⌫'],['123','space','return']]) {
      const line = document.createElement('div');
      line.className = 'keys';
      for (const key of row) {
        const cap = document.createElement('span');
        cap.textContent = key;
        cap.dataset.key = key;
        if (key.length>1) cap.className = key==='space'?'space':'wide';
        line.append(cap);
        keys.set(key==='space'?' ':key,cap);
      }
      keyboard.append(line);
    }
    keyboard.insertAdjacentHTML('beforeend', `<div class="system-keys">
      <svg class="globe" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.4">
        <circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4.5" ry="10"/>
        <path d="M2 12h20M4 6.5Q12 10 20 6.5M4 17.5Q12 14 20 17.5"/>
      </svg>
      <div class="mic"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">
        <rect x="9" y="2" width="6" height="13" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v4M9 22h6"/>
      </svg></div>
    </div>`);
    const echo = keyboard.querySelector('output');
    return {keyboard, keys, echo};
  }

  function keyboardDemo() {
    const voice = scene === 'dictation';
    if (voice) {
      const galaxy = phone.classList.contains('android');
      const title = galaxy ? 'Use Galaxy<br>voice input.' : 'Use iPhone<br>Dictation.';
      const keyboardName = galaxy ? 'Samsung Keyboard' : 'your iPhone keyboard';
      caption(title, 'Tap the mic on '+keyboardName+'. Deck sends your words to your computer.', 'Speak.', 'Type.');
      slide.querySelector('h2').textContent = 'Meeting chat';
      steps.innerHTML = '<li>Speak.</li><li class="speech">'+('<i></i>'.repeat(23))+'</li>';
    } else {
      caption('Search from<br>the stage.', 'Tap the keyboard in Deck. Each key you press types on your computer.', 'Tap.', 'Type.');
    }
    const query = slide.querySelector('.query');
    const {keyboard, keys, echo} = createKeyboard();
    const mic = keyboard.querySelector('.mic');
    const bars = steps.querySelectorAll('i');
    const phrase = 'solar eclipse';
    return t => {
      keyboard.style.transform = 'translateY('+(100-100*ease((t-.33)/.4))+'%)';
      contact('keyboard',0,0,pulse(t,.3));
      const listening = t>=.95 && t<3.6;
      let text = '';
      if (voice) {
        mic.classList.toggle('live',listening);
        mic.style.transform = 'scale('+(1+.3*pulse(t,.95))+')';
        bars.forEach((bar,i)=>{
          bar.style.height = (listening ? 20+70*Math.abs(Math.sin(i*.61+t*7)*Math.cos(i*.28-t*4)) : 12)+'px';
        });
        text = ['Let’s','meet','at','three.'].slice(0,Math.max(0,Math.floor((t-.82)/.54))).join(' ');
      } else {
        const index = Math.floor((t-1)*6);
        for(const [key,cap] of keys) cap.classList.toggle('down',phrase[index]===key && (t-1)*6-index<.78);
        text = phrase.slice(0,Math.max(0,index+1));
      }
      query.textContent = text;
      echo.textContent = text || (listening && voice ? 'Listening…' : 'Type or dictate');
    };
  }

  function shortcutDemo() {
    const selection = slide.querySelector('.selection');
    steps.classList.add('combination');
    steps.innerHTML = '<li>Ctrl</li><li>+</li><li>A</li>';
    const [ctrl, plus, letter] = steps.children;
    const android = phone.classList.contains('android');
    let surface, modifier, key, echo;
    if (android) {
      const board = createKeyboard();
      surface = board.keyboard;
      echo = board.echo;
      key = board.keys.get('a');
      const strip = document.createElement('div');
      strip.className = 'keys modifiers';
      strip.innerHTML = '<span>⌘</span><span>esc</span><span>⇥</span><span>⌃</span><span>⌥</span><span>⇧</span>';
      surface.querySelector('.echo').after(strip);
      modifier = strip.children[3];
    } else {
      const mask = document.createElement('div');
      mask.className = 'key-mask';
      phone.append(mask);
      mask.innerHTML = `<div class="shortcut-board">
        <output></output><span class="control-cap">⌃</span><span class="a-cap">a</span>
      </div>`;
      surface = mask.firstElementChild;
      modifier = surface.querySelector('.control-cap');
      key = surface.querySelector('.a-cap');
      echo = surface.querySelector('output');
    }
    return t => {
      surface.style.transform = 'translateY('+(100-100*ease((t-.32)/.39))+'%)';
      contact('keyboard',0,0,pulse(t,.3));
      const armed = t>=1.1 && t<2.82;
      const pressed = t>=2.15 && t<2.72;
      modifier.classList.toggle('down',armed);
      key.classList.toggle('down',pressed);
      modifier.style.transform = 'scale('+(1+.18*pulse(t,1.1))+')';
      echo.textContent = pressed ? '⌃ A' : armed ? '⌃ + next key' : 'Type or dictate';
      ctrl.classList.toggle('lit',t>=1.1);
      letter.classList.toggle('lit',t>=2.15);
      plus.style.opacity = t>=1.1 ? 1 : .4;
      selection.classList.toggle('selected',t>=2.15);
    };
  }

  function scrollDemo(t) {
    const progress = ease((t-.45)/1.9);
    panel.querySelector('.questions').scrollTop = 222*progress;
    contact('scroll',0,-24*progress,ease((t-.2)/.22)*(1-ease((t-2.4)/.28)));
  }

  const demos = {
    aim: pointerDemo, trackpad: pointerDemo,
    keyboard: keyboardDemo, dictation: keyboardDemo,
    shortcut: shortcutDemo, scroll: () => scrollDemo
  };
  const animate = demos[scene]();
  const change = {aim:2.35,trackpad:2.35,keyboard:.8,scroll:.6}[scene];
  window.phoneFrame = t => {
    animate(t);
    if (change) steps.querySelectorAll('li').forEach((step,i)=>step.style.opacity=i===Number(t>change)?1:.48);
  };
}
