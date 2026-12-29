import { Game } from './Game';

async function bootstrap(): Promise<void> {
  const canvas = document.getElementById('game-canvas') as HTMLCanvasElement | null;
  const hudRoot = document.getElementById('hud-root') as HTMLElement | null;
  const splash = document.getElementById('loading-splash') as HTMLElement | null;
  const statusEl = document.getElementById('loading-status') as HTMLElement | null;

  if (!canvas || !hudRoot) {
    throw new Error('Missing #game-canvas or #hud-root mount elements in index.html');
  }

  const game = new Game({
    canvas,
    hudRoot,
    onStatus: (msg) => {
      if (statusEl) statusEl.textContent = msg;
    },
  });

  await game.init();

  if (splash) {
    splash.classList.add('hidden');
  }
}

bootstrap().catch((err) => {
  console.error('[USTC Campus Combat] Fatal bootstrap error:', err);
  const statusEl = document.getElementById('loading-status');
  if (statusEl) {
    statusEl.textContent = `启动失败: ${err instanceof Error ? err.message : String(err)}`;
    statusEl.style.color = '#ff7b7b';
  }
});
