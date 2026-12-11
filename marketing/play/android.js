// Puts an Android status bar and gesture handle on every phone frame.
(function () {
  const icons =
    // Wi-Fi
    '<svg viewBox="0 0 24 20"><path d="M12 19 0 5a18 18 0 0 1 24 0z"/></svg>' +
    // Cellular
    '<svg viewBox="0 0 20 20"><path d="M20 0v20H0z"/></svg>' +
    // Battery
    '<svg viewBox="0 0 12 22"><path d="M3 0h6v2h2a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H1a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1h2z"/></svg>';
  for (const phone of document.querySelectorAll('.phone')) {
    const bar = document.createElement('div');
    bar.className = 'statusbar';
    bar.innerHTML = '<span>9:41</span><span class="icons">' + icons + '</span>';
    phone.append(bar);
    const nav = document.createElement('div');
    nav.className = 'navbar';
    phone.append(nav);
  }
})();
