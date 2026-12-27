// The welcome control must work even when chess code or puzzle data fails.
(() => {
  const dismiss = document.getElementById('academy-welcome-close');
  const overlay = document.getElementById('academy-welcome');
  const board = document.getElementById('academy-chessboard');
  const notice = document.getElementById('academy-board-status');
  if (!dismiss || !overlay || !board || !notice) return;

  dismiss.addEventListener('click', () => {
    overlay.hidden = true;
    board.focus();
  });

  import('/js/academy-chess.js?v=i18n-1').catch(error => {
    const i18n = window.AcademyI18n;
    if (i18n) i18n.setStatus(notice, () => i18n.t('chess_files_failed'));
    else notice.textContent = 'Šahovski izazov nije dostupan.';
    console.error('Perl Academy chess loading failed:', error);
  });
})();
