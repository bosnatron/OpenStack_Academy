// The entrance control works even if chess code or puzzle data fails.
(() => {
  const initialize = document.getElementById('pa-init');
  const entrance = document.getElementById('pa-orbit');
  const gate = document.getElementById('academy-chess-gate');
  const board = document.getElementById('academy-chessboard');
  const notice = document.getElementById('academy-board-status');
  if (!initialize || !entrance || !gate || !board || !notice) return;

  initialize.addEventListener('click', () => {
    entrance.hidden = true;
    gate.hidden = false;
    board.focus();
    import('/js/academy-chess.js?v=i18n-1').catch(error => {
      const i18n = window.AcademyI18n;
      if (i18n) i18n.setStatus(notice, () => i18n.t('chess_files_failed'));
      else notice.textContent = 'Šahovski izazov nije dostupan.';
      console.error('Perl Academy chess loading failed:', error);
    });
  }, { once: true });
})();
