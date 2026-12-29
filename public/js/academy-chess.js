// Perl Academy entrance: three legal solver moves, with automatic opponent defense.
// Chessground is the UI; chess.js validates legal moves and checkmate.
import { Chessground } from '/vendor/chessground/chessground.js';
import { Chess } from '/vendor/chess.js/chess.js';

async function loadPuzzles() {
  const response = await fetch('/data/mate-in-three.json', { cache: 'no-store' });
  if (!response.ok) throw new Error('Puzzle catalog unavailable');
  const data = await response.json();
  const extra = [];
  for (const p of data.puzzles || []) {
    try {
      if (![0, 1].includes(p.setup_plies) || !Array.isArray(p.moves)
          || p.moves.length !== p.setup_plies + 5) continue;
      const verify = new Chess(p.fen);
      for (const raw of p.moves.slice(0, p.setup_plies)) {
        verify.move({from:raw.slice(0,2),to:raw.slice(2,4),promotion:raw[4] || 'q'});
      }
      const start = verify.fen();
      for (const raw of p.moves.slice(p.setup_plies)) {
        verify.move({from:raw.slice(0,2),to:raw.slice(2,4),promotion:raw[4] || 'q'});
      }
      if (verify.isCheckmate()) extra.push({id:p.id,fen:start,line:p.moves.slice(p.setup_plies)});
    } catch (_) { /* Reject invalid puzzle data */ }
  }
  if (!extra.length) throw new Error('No verified puzzles available');
  return extra;
}

const board = document.getElementById('academy-chessboard');
const notice = document.getElementById('academy-board-status');
// A missing interface catalog must not prevent the chessboard from starting.
const i18n = window.AcademyI18n || { t: () => 'Šahovski izazov', setStatus: (node, draw) => { node.textContent = draw(); } };
const t = (key, values) => i18n.t(key, values);

if (board && notice) {
  try {
    const puzzles = await loadPuzzles();
    console.info('Perl Academy checkmate-in-three puzzles loaded:', puzzles.map(p => p.id));
    // A fresh page visit starts with a random challenge; only the three
    // attempts within this loaded challenge retain the same position.
    const forcedNext = sessionStorage.getItem('academy-next-on-failure');
    sessionStorage.removeItem('academy-next-on-failure');
    const puzzle = puzzles.find(p => p.id === forcedNext)
      || puzzles[Math.floor(Math.random() * puzzles.length)];
    const proof = new Chess(puzzle.fen);
    for (const uci of puzzle.line) {
      proof.move({ from: uci.slice(0, 2), to: uci.slice(2, 4), promotion: uci[4] || 'q' });
    }
    if (puzzle.line.length !== 5 || !proof.isCheckmate()) {
      throw new Error('Invalid puzzle solution: ' + puzzle.id);
    }

    let game = new Chess(puzzle.fen);
    const solverColor = game.turn();
    const solverName = () => t(solverColor === 'w' ? 'white' : 'black');
    let solverMoves = 0;
    let failedAttempts = 0;
    let played = [];
    let busy = false;
    let solved = false;
    let replyTimer;
    let resetTimer;
    const uciOf = m => m.from + m.to + (m.promotion || '');
    const show = draw => i18n.setStatus(notice, draw);
    function failAttempt(reason) {
      failedAttempts++;
      
      busy = true;
      redraw(undefined);
      if (failedAttempts >= 3) {
        if (puzzles.length < 2) {
          failedAttempts = 0;
          
          resetTimer = setTimeout(() => resetPuzzle(() => t('chess_retry')), 1100);
          return;
        }
        const alternatives = puzzles.filter(p => p.id !== puzzle.id);
        const next = alternatives[Math.floor(Math.random() * alternatives.length)];
        sessionStorage.setItem('academy-next-on-failure', next.id);
        show(() => t('chess_failure_new', { reason: t(reason) }));
        resetTimer = setTimeout(() => window.location.reload(), 1100);
      } else {
        const used = failedAttempts;
        show(() => t('chess_failure_used', { reason: t(reason), count: used }));
        resetTimer = setTimeout(() => resetPuzzle(() => t('chess_reset', { count: used + 1 })), 1100);
      }
    }

    function destinations() {
      const result = new Map();
      if (busy || solved || game.turn() !== solverColor) return result;
      for (const m of game.moves({ verbose: true })) {
        if (!result.has(m.from)) result.set(m.from, []);
        result.get(m.from).push(m.to);
      }
      return result;
    }

    function redraw(lastMove) {
      ground.set({
        fen: game.fen(),
        turnColor: game.turn() === 'w' ? 'white' : 'black',
        check: game.isCheck() ? (game.turn() === 'w' ? 'white' : 'black') : false,
        lastMove,
        movable: {
          free: false,
          color: !busy && !solved && game.turn() === solverColor ? (solverColor === 'w' ? 'white' : 'black') : undefined,
          dests: destinations(),
        },
      });
    }

    function resetPuzzle(message = () => t('chess_start', { color: solverName(), count: 1 })) {
      clearTimeout(replyTimer);
      clearTimeout(resetTimer);
      game = new Chess(puzzle.fen);
      solverMoves = 0;
      played = [];
      busy = false;
      solved = false;
      redraw(undefined);
      show(message);
    }

    // Defensive lookahead for deviations from the published line.
    // This is a small local search, not a full Stockfish engine.
    // White maximizes the score; Black minimizes it.
    const values = { p: 100, n: 320, b: 330, r: 500, q: 900, k: 0 };
    function evaluate() {
      if (game.isCheckmate()) return game.turn() === 'b' ? 100000 : -100000;
      if (game.isDraw()) return 0;
      let score = 0;
      for (const row of game.board()) {
        for (const piece of row) {
          if (piece) score += (piece.color === 'w' ? 1 : -1) * values[piece.type];
        }
      }
      return score;
    }
    function search(depth, alpha, beta) {
      if (depth === 0 || game.isGameOver()) return evaluate();
      const maximizing = game.turn() === 'w';
      let best = maximizing ? -Infinity : Infinity;
      for (const move of game.moves({ verbose: true })) {
        game.move(move);
        const value = search(depth - 1, alpha, beta);
        game.undo();
        if (maximizing) {
          best = Math.max(best, value);
          alpha = Math.max(alpha, best);
        } else {
          best = Math.min(best, value);
          beta = Math.min(beta, best);
        }
        if (beta <= alpha) break;
      }
      return best;
    }
    function defensiveReply(candidates) {
      // On the intended line, preserve the verified puzzle's reply.
      const expected = played.every((m, i) => m === puzzle.line[i])
        ? puzzle.line[played.length] : null;
      const published = candidates.find(m => uciOf(m) === expected);
      if (published) return published;

      // Else choose the reply that minimizes White's chances.
      // Search 2 additional plies: White's next move and Black's response.
      let best = candidates[0], bestScore = solverColor === 'w' ? Infinity : -Infinity;
      for (const move of candidates) {
        game.move(move);
        const value = search(2, -Infinity, Infinity);
        game.undo();
        if ((solverColor === 'w' && value < bestScore) || (solverColor === 'b' && value > bestScore)) { bestScore = value; best = move; }
      }
      return best;
    }

    function opponentReply() {
      const candidates = game.moves({ verbose: true });
      if (!candidates.length) {
        failAttempt('chess_no_reply');
        return;
      }
      const selected = defensiveReply(candidates);
      const move = game.move(selected);
      played.push(uciOf(move));
      if (game.isCheckmate()) {
        failAttempt('chess_opponent_mate');
        return;
      }
      if (game.isGameOver()) {
        failAttempt('chess_ended');
        return;
      }
      busy = false;
      redraw([move.from, move.to]);
      const moveNumber = solverMoves + 1;
      show(() => t('chess_your_move', { count: moveNumber }));
    }

    function afterSolverMove(from, to) {
      if (busy || solved) return;
      let move;
      try {
        move = game.move({ from, to, promotion: 'q' });
      } catch {
        redraw(undefined);
        show(() => t('chess_illegal'));
        return;
      }
      solverMoves++;
      played.push(uciOf(move));
      busy = true;
      redraw([from, to]);

      if (solverMoves === 3) {
        if (game.isCheckmate()) {
          solved = true;
          redraw([from, to]);
          show(() => t('chess_solved', { color: solverName() }));
          window.dispatchEvent(new CustomEvent('academy:chess-solved', {
            detail: { puzzleId: puzzle.id, line: [...played] },
          }));
        } else {
          failAttempt('chess_no_mate');
        }
        return;
      }
      if (game.isGameOver()) {
        failAttempt('chess_early_end');
        return;
      }
      show(() => t('chess_thinking'));
      replyTimer = setTimeout(opponentReply, 450);
    }

    const ground = Chessground(board, {
      fen: puzzle.fen,
      orientation: solverColor === 'w' ? 'white' : 'black',
      turnColor: solverColor === 'w' ? 'white' : 'black',
      viewOnly: false,
      coordinates: true,
      animation: { enabled: true },
      premovable: { enabled: false },
      movable: {
        free: false,
        color: solverColor === 'w' ? 'white' : 'black',
        dests: destinations(),
        showDests: true,
        events: { after: afterSolverMove },
      },
    });

    // After server confirmation, replace the chess challenge with a centered
    // congratulations screen for three seconds, then open Perl Academy.
    window.addEventListener('academy:chess-solved', async (event) => {
      show(() => t('chess_verifying'));
      try {
        const headers = { 'Content-Type': 'application/json' };
        const csrf = document.querySelector('meta[name="csrf-token"]')?.content;
        if (csrf) headers['X-CSRF-Token'] = csrf;
        const response = await fetch('/api/chess/unlock', {
          method: 'POST',
          headers,
          credentials: 'same-origin',
          body: JSON.stringify(event.detail),
        });
        if (!response.ok) throw new Error('Unlock request rejected');
        const result = await response.json();
        if (!result.ok || !result.unlocked) throw new Error('Access not confirmed');

        const gate = document.querySelector('.academy-gate');
        if (gate) gate.hidden = true;
        const celebration = document.createElement('div');
        celebration.setAttribute('role', 'status');
        celebration.setAttribute('aria-live', 'polite');
        celebration.style.cssText = 'position:fixed;inset:0;z-index:9999;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;background:#101d32;color:#fff;text-align:center;padding:24px;font-family:system-ui,sans-serif';
        const icon = document.createElement('div');
        icon.textContent = '✓';
        icon.style.cssText = 'font-size:64px;color:#9ee6b4;line-height:1';
        const heading = document.createElement('h1');
        heading.dataset.i18n = 'chess_congratulations';
        heading.textContent = t('chess_congratulations');
        heading.style.cssText = 'margin:0;font-size:clamp(30px,6vw,48px)';
        const subtitle = document.createElement('p');
        subtitle.dataset.i18n = 'chess_access';
        subtitle.textContent = t('chess_access');
        subtitle.style.cssText = 'margin:0;color:#9ee6b4;font-size:clamp(24px,4vw,34px);font-weight:700';
        const welcome = document.createElement('p');
        welcome.dataset.i18n = 'chess_welcome';
        welcome.textContent = t('chess_welcome');
        welcome.style.cssText = 'margin:0;color:#cbd5e1;font-size:16px';
        celebration.append(icon, heading, subtitle, welcome);
        document.body.appendChild(celebration);
        setTimeout(() => window.location.replace('/'), 3000);
      } catch (error) {
        console.error('Perl Academy unlock failed:', error);
        show(() => t('chess_unlock_failed'));
      }
    });

    show(() => t('chess_start', { color: solverName(), count: failedAttempts + 1 }));
  } catch (error) {
    i18n.setStatus(notice, () => t('chess_load_failed'));
    console.error('Perl Academy chess challenge failed:', error);
  }
}
