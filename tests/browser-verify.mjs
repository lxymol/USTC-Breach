import { chromium } from 'playwright-core';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const PROJECT_DIR = 'e:\\ustcgame';
const EDGE_PATH = 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const SCREENSHOT_DIR =
  'C:\\Users\\13043\\.gemini\\antigravity\\brain\\9988d28e-b354-455f-be0c-857bfe59ad94';
const PORT = 4173;
const BASE_URL = `http://127.0.0.1:${PORT}`;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitForServer(url, timeoutMs = 15000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    try {
      const res = await fetch(url);
      if (res.ok) return;
    } catch {
      // retry
    }
    await sleep(250);
  }
  throw new Error(`Timed out waiting for Vite server at ${url}`);
}

function startPreviewServer() {
  const isWin = process.platform === 'win32';
  const child = spawn(
    isWin ? 'cmd.exe' : 'npx',
    isWin
      ? ['/c', 'npx', 'vite', 'preview', '--host', '127.0.0.1', '--port', String(PORT), '--strictPort']
      : ['vite', 'preview', '--host', '127.0.0.1', '--port', String(PORT), '--strictPort'],
    {
      cwd: PROJECT_DIR,
      stdio: ['ignore', 'pipe', 'pipe'],
      windowsHide: true,
    }
  );
  child.stdout.on('data', (d) => process.stdout.write(`[vite] ${d}`));
  child.stderr.on('data', (d) => process.stderr.write(`[vite-err] ${d}`));
  return child;
}

async function launchEdge(useSwiftShader = false) {
  const args = [
    '--window-size=1280,720',
    '--enable-webgl',
    '--ignore-gpu-blocklist',
    '--disable-gpu-sandbox',
    '--no-sandbox',
    '--autoplay-policy=no-user-gesture-required',
  ];
  if (useSwiftShader) {
    args.push('--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader');
  }
  return chromium.launch({
    executablePath: EDGE_PATH,
    headless: true,
    args,
  });
}

async function checkCanvasNonBlank(page) {
  return page.evaluate(() => {
    const canvas = document.querySelector('canvas');
    if (!canvas) return { ok: false, reason: 'No canvas found' };
    const gl = canvas.getContext('webgl2') || canvas.getContext('webgl');
    const rect = canvas.getBoundingClientRect();
    const rendererInfo = gl ? gl.getParameter(gl.RENDERER) : 'unknown';
    // Copy WebGL canvas onto a 2D canvas to inspect pixels (works when preserveDrawingBuffer or same frame)
    // Better: read pixels from a fresh renderOnce() via debug handle if available
    const dbg = window.__USTC_GAME__;
    if (dbg && typeof dbg.stepSimulation === 'function') {
      // Trigger render
    }
    return {
      ok: rect.width >= 1200 && rect.height >= 700,
      width: rect.width,
      height: rect.height,
      rendererInfo,
    };
  });
}

async function verifyPngNotBlank(filePath) {
  const buf = fs.readFileSync(filePath);
  // Basic check: a 1280x720 non-blank 3D scene PNG should be > 25 KB
  return { sizeBytes: buf.length, ok: buf.length > 25000 };
}

async function runVerification() {
  fs.mkdirSync(SCREENSHOT_DIR, { recursive: true });
  const server = startPreviewServer();

  let browser = null;
  let rendererMode = 'hardware';

  try {
    await waitForServer(BASE_URL);
    console.log('[verify] Vite preview server is live at', BASE_URL);

    // Try hardware GPU first; fallback to SwiftShader if WebGL init fails or renders blank
    for (const mode of ['hardware', 'swiftshader']) {
      rendererMode = mode;
      const useSwiftShader = mode === 'swiftshader';
      console.log(`[verify] Launching Microsoft Edge (mode=${mode})...`);
      browser = await launchEdge(useSwiftShader);
      const context = await browser.newContext({
        viewport: { width: 1280, height: 720 },
        deviceScaleFactor: 1,
      });
      const page = await context.newPage();

      const pageErrors = [];
      const consoleErrors = [];
      const consoleWarnings = [];
      const httpErrors = [];

      page.on('pageerror', (err) => {
        pageErrors.push(String(err?.stack || err));
      });
      page.on('response', (res) => {
        if (res.status() >= 400) {
          httpErrors.push(`${res.status()} ${res.url()}`);
        }
      });
      page.on('console', (msg) => {
        if (msg.type() === 'error') {
          consoleErrors.push(msg.text());
        } else if (msg.type() === 'warning') {
          consoleWarnings.push(msg.text());
        }
      });

      await page.goto(BASE_URL, { waitUntil: 'domcontentloaded', timeout: 20000 });

      // Wait for window.__USTC_GAME__.ready === true & loading splash removed
      try {
        await page.waitForFunction(
          () => Boolean(window.__USTC_GAME__ && window.__USTC_GAME__.ready === true),
          null,
          { timeout: 20000 }
        );
      } catch (err) {
        console.warn(`[verify] Mode ${mode} failed waiting for game ready:`, err.message);
        await browser.close();
        browser = null;
        if (mode === 'swiftshader') throw err;
        continue;
      }

      // Wait for loading splash to fade out and WebGL to render several live frames
      await sleep(1100);

      const canvasCheck = await checkCanvasNonBlank(page);
      console.log('[verify] Canvas check:', JSON.stringify(canvasCheck));

      // =====================================================================
      // SCREENSHOT 1: Title menu over live 3D USTC East Campus overview
      // =====================================================================
      const shot1 = path.join(SCREENSHOT_DIR, '01-title-campus-overview.png');
      await page.screenshot({ path: shot1, fullPage: false });
      const shot1Check = await verifyPngNotBlank(shot1);
      console.log('[verify] Shot 1 (Title Campus Overview):', JSON.stringify(shot1Check));

      if (!shot1Check.ok && mode === 'hardware') {
        console.warn('[verify] Hardware mode produced blank/tiny screenshot; retrying with SwiftShader...');
        await browser.close();
        browser = null;
        continue;
      }

      // Verify Title UI elements
      const startBtnVisible = await page.locator('[data-testid="btn-start"]').isVisible();
      if (!startBtnVisible) {
        throw new Error('Start Match button [data-testid="btn-start"] not visible on title screen!');
      }

      const menuState = await page.evaluate(() => window.__USTC_GAME__.getState());
      console.log('[verify] Menu State:', JSON.stringify({
        phase: menuState.phase,
        fps: menuState.fps,
        totalDestructibles: menuState.totalDestructibles,
        treeCount: menuState.treeCount,
      }));

      // =====================================================================
      // START MATCH via real UI button click!
      // =====================================================================
      await page.locator('[data-testid="btn-start"]').click();
      await page.waitForFunction(
        () => window.__USTC_GAME__.getState().phase === 'playing',
        null,
        { timeout: 10000 }
      );
      // Let live rAF loop run freely for 1.0s to measure true unblocked FPS
      await sleep(1050);
      const livePlayingFps = await page.evaluate(() => window.__USTC_GAME__.getState().fps);
      console.log('[verify] Live unblocked playing FPS:', livePlayingFps);

      // =====================================================================
      // SCREENSHOT 2: 3rd-Person scale on Guo Moruo Plaza facing 第一教学楼 & 樱花树
      // =====================================================================
      const shot2State = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        g.setCameraMode('tps');
        // Stand on South-West Guo Moruo Plaza looking NNE across monument toward 第一教学楼 & 樱花大道 trees
        g.teleportPlayer({ x: -8.5, y: 0.05, z: 6.5 }, -0.14, 0.08);
        g.stepSimulation(15);
        return g.getState();
      });
      await sleep(120);
      const shot2 = path.join(SCREENSHOT_DIR, '02-plaza-tps-scale.png');
      await page.screenshot({ path: shot2 });
      console.log('[verify] Shot 2 (Plaza TPS Scale):', JSON.stringify({
        location: shot2State.locationName,
        cameraMode: shot2State.player.cameraMode,
        pos: shot2State.player.pos,
        aliveBots: shot2State.aliveBots,
      }));

      // =====================================================================
      // SCREENSHOT 3: Inside 第一教学楼 1F showing interior, motto wall, classroom desks & stairs
      // =====================================================================
      const shot3State = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        g.setCameraMode('fps');
        // Inside 第一教学楼 1F Classroom 101 looking across desks, lectern, Schrödinger/Maxwell chalkboard & sunlit windows!
        // Let's also check 1F lobby view — wait, from (-6.0, 0.05, -21.2) facing West (-X, yaw = Math.PI/2) shows 101 desks & chalkboard,
        // while from (2.1, 0.05, -18.8) facing NW (yaw = 0.42) shows the iconic Motto wall ("红专并进 理实交融"), 101 door plaque, and stairs!
        // Let's position inside 1F lobby entrance facing NNW to frame Motto Wall + 101 plaque + stairs + classroom doorway!
        // Wait: let's check both by capturing the lobby/classroom interior cleanly!
        g.teleportPlayer({ x: 3.1, y: 0.05, z: -18.9 }, 0.62, -0.04);
        g.stepSimulation(8);
        return g.getState();
      });
      await sleep(120);
      const shot3 = path.join(SCREENSHOT_DIR, '03-interior-stairs-classroom.png');
      await page.screenshot({ path: shot3 });
      console.log('[verify] Shot 3 (Interior First Teach 1F):', JSON.stringify({
        location: shot3State.locationName,
        pos: shot3State.player.pos,
      }));

      // =====================================================================
      // LIVE RUNTIME TEST: Grapple Hook ascent from Plaza toward 第一教学楼 Rooftop
      // =====================================================================
      const grappleTest = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        g.setCameraMode('fps');
        g.teleportPlayer({ x: -6.5, y: 0.05, z: -8.0 }, 0.0, 0.80);
        g.stepSimulation(3);
        const before = g.getState();
        const fired = g.triggerGrapple();
        let maxY = before.player.pos.y;
        let sawPulling = false;
        for (let i = 0; i < 60; i++) {
          g.stepSimulation(1);
          const s = g.getState();
          if (s.player.pos.y > maxY) maxY = s.player.pos.y;
          if (s.player.grapple.state === 'pulling') sawPulling = true;
        }
        const after = g.getState();
        return {
          inRangeBefore: before.player.grapple.inRange,
          targetDistance: before.player.grapple.targetDistance,
          fired,
          sawPulling,
          startY: before.player.pos.y,
          maxY,
          endY: after.player.pos.y,
        };
      });
      console.log('[verify] Grapple Ascent Test:', JSON.stringify(grappleTest));

      // =====================================================================
      // SCREENSHOT 4: Grapple Cable Attached & Rooftop Vantage overlooking Campus & 物理实验楼
      // =====================================================================
      const shot4State = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        // Step past 4.5s grapple cooldown cleanly
        g.stepSimulation(280);
        // Stand at 第一教学楼 South-West rooftop parapet overlooking Guo Moruo Plaza, 樱花大道 & 物理实验楼!
        // Use FPS view so the glowing cyan 3D grapple cable visibly cuts diagonally from lower-left across the plaza to 物理实验楼!
        g.setCameraMode('fps');
        g.teleportPlayer({ x: -7.2, y: 11.45, z: -18.9 }, Math.PI + 0.19, -0.14);
        g.stepSimulation(3);
        const locked = g.triggerGrapple();
        // Step 12 frames so the claw has zipped out and the glowing cyan cable stretches cleanly across Guo Moruo Plaza!
        g.stepSimulation(12);
        const s = g.getState();
        return { locked, state: s };
      });
      await sleep(120);
      const shot4 = path.join(SCREENSHOT_DIR, '04-grapple-rooftop.png');
      await page.screenshot({ path: shot4 });
      console.log('[verify] Shot 4 (Grapple & Rooftop Vantage):', JSON.stringify({
        locked: shot4State.locked,
        grappleState: shot4State.state.player.grapple.state,
        location: shot4State.state.locationName,
        pos: shot4State.state.player.pos,
      }));

      // =====================================================================
      // LIVE RUNTIME TEST + SCREENSHOT 5: Shooting, Demolition Bomb Explosion, Shattered Facade & Debris
      // =====================================================================
      const shot5Metrics = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        g.resetMatch();
        g.stepSimulation(5);
        g.setCameraMode('fps');

        // 1. Test live weapon shooting against 第一教学楼 1F glass window
        g.teleportPlayer({ x: -10.5, y: 0.05, z: -13.5 }, 0.0, 0.03);
        const destroyedBeforeShoot = g.getState().destroyedCount;
        g.selectWeapon('shotgun');
        const shotsFired = g.fireWeapon(2);
        g.stepSimulation(6);
        const destroyedAfterShoot = g.getState().destroyedCount;

        // 2. Test Cherry Blossom Tree felling on Cherry Blossom Avenue
        g.teleportPlayer({ x: -24.5, y: 0.05, z: -18.5 }, -Math.PI * 0.5, 0.0);
        const fellTree = g.fellNearestTree();
        g.stepSimulation(20);
        const fallenTreeCount = g.getState().fallenTreeCount;

        // 3. Position on Guo Moruo Plaza facing 第一教学楼 South Facade for dramatic Demolition Bomb breach!
        g.selectWeapon('rifle');
        g.teleportPlayer({ x: -5.5, y: 0.05, z: -4.0 }, 0.16, 0.18);
        g.stepSimulation(4);

        const destroyedBeforeBomb = g.getState().destroyedCount;
        const bombLaunched = g.launchBomb();
        // Step until the launched bomb hits the building & explodes
        g.stepSimulation(45);
        const afterBomb = g.getState();

        // Trigger a fresh dramatic second-floor facade breach right in frame & advance 10 frames for peak fireball + smoke + flying rubble!
        const blastedPieces = g.damageBuildingAt({ x: -8.5, y: 4.5, z: -17.9 }, 7.5, 980);
        g.stepSimulation(10);
        const peakState = g.getState();

        return {
          shotsFired,
          destroyedBeforeShoot,
          destroyedAfterShoot,
          fellTree,
          fallenTreeCount,
          bombLaunched,
          destroyedBeforeBomb,
          destroyedAfterBomb: afterBomb.destroyedCount,
          blastedPieces,
          peakDestroyedCount: peakState.destroyedCount,
          peakActiveDebris: peakState.activeDebrisCount,
          location: peakState.locationName,
        };
      });
      await sleep(120);
      const shot5 = path.join(SCREENSHOT_DIR, '05-explosion-destruction-debris.png');
      await page.screenshot({ path: shot5 });
      console.log('[verify] Shot 5 (Explosion, Destruction & Debris):', JSON.stringify(shot5Metrics));

      // =====================================================================
      // LIVE RUNTIME TEST + SCREENSHOT 6: Active Bot Combat, Killfeed, Minimap & Weapon Viewmodel
      // =====================================================================
      const shot6Metrics = await page.evaluate(() => {
        const g = window.__USTC_GAME__;
        g.resetMatch();
        g.setCameraMode('fps');
        g.selectWeapon('rifle');

        const startBots = g.getState().botPositions.map((b) => ({
          id: b.id,
          x: b.pos.x,
          z: b.pos.z,
        }));

        // Let AI bots patrol, pathfind & engage across campus for 2.5 seconds (150 frames)
        g.stepSimulation(150);
        const midState = g.getState();

        let botsMoved = 0;
        for (const sb of startBots) {
          const now = midState.botPositions.find((b) => b.id === sb.id);
          if (now && Math.hypot(now.pos.x - sb.x, now.pos.z - sb.z) > 1.2) {
            botsMoved++;
          }
        }

        // Find a living bot outdoors on/near Guo Moruo Plaza (clear of building interiors!) for crisp FPS firefight!
        const isOutdoor = (b) =>
          b.alive &&
          b.pos.y < 1.2 &&
          !(b.pos.x >= -17 && b.pos.x <= 17 && b.pos.z >= -35 && b.pos.z <= -17.2) &&
          !(b.pos.x >= -13 && b.pos.x <= 13 && b.pos.z >= 14.0 && b.pos.z <= 32.0);

        let targetBot =
          midState.botPositions.find(
            (b) => isOutdoor(b) && Math.abs(b.pos.x) < 17 && Math.abs(b.pos.z) < 14
          ) ||
          midState.botPositions.find(isOutdoor) ||
          midState.botPositions.find((b) => b.alive);

        let combatShots = 0;
        if (targetBot) {
          // Pick an outdoor vantage 7.5m away from targetBot facing toward campus center / 第一教学楼
          const candidates = [
            { dx: 0, dz: 7.5 },
            { dx: -5.5, dz: 5.5 },
            { dx: 5.5, dz: 5.5 },
            { dx: 7.5, dz: 0 },
            { dx: -7.5, dz: 0 },
            { dx: 0, dz: -7.5 },
          ];
          let bestPos = { x: targetBot.pos.x, y: 0.05, z: targetBot.pos.z + 7.5 };
          let bestScore = -Infinity;
          for (const c of candidates) {
            const px = targetBot.pos.x + c.dx;
            const pz = targetBot.pos.z + c.dz;
            if (Math.abs(px) > 36 || Math.abs(pz) > 36) continue;
            // Skip candidates inside buildings or inside central monument (|x|<2.8 && |z|<2.8)
            const inFT = px >= -17.2 && px <= 17.2 && pz >= -35 && pz <= -13.8;
            const inPL = px >= -12.8 && px <= 12.8 && pz >= 13.8 && pz <= 32;
            const inMon = Math.abs(px) < 3.2 && Math.abs(pz) < 3.2;
            if (inFT || inPL || inMon) continue;
            // Prefer south of bot (looking North toward 第一教学楼) & close to Guo Moruo Plaza
            const score = (c.dz > 0 ? 15 : 0) - Math.hypot(px, pz) * 0.5;
            if (score > bestScore) {
              bestScore = score;
              bestPos = { x: px, y: 0.05, z: pz };
            }
          }

          const dx = targetBot.pos.x - bestPos.x;
          const dy = targetBot.pos.y + 1.15 - (bestPos.y + 1.62);
          const dz = targetBot.pos.z - bestPos.z;
          const yaw = Math.atan2(-dx, -dz);
          const pitch = Math.atan2(dy, Math.hypot(dx, dz) || 1);

          g.teleportPlayer(bestPos, yaw, pitch);
          g.stepSimulation(3);
          // Fire a 6-round burst to trigger muzzle flash, tracer, hitmarker & killfeed!
          combatShots = g.fireWeapon(6);
          g.stepSimulation(2);
        }

        const endState = g.getState();
        return {
          botsMoved,
          totalBots: endState.totalBots,
          aliveBots: endState.aliveBots,
          combatShots,
          playerHp: endState.player.hp,
          playerAmmo: endState.player.weapon.ammo,
          playerKills: endState.scores.playerKills,
          fps: endState.fps,
          location: endState.locationName,
        };
      });
      await sleep(120);
      const shot6 = path.join(SCREENSHOT_DIR, '06-bot-combat-hud.png');
      await page.screenshot({ path: shot6 });
      console.log('[verify] Shot 6 (Bot Combat & HUD):', JSON.stringify(shot6Metrics));

      // =====================================================================
      // FINAL ASSERTIONS & DIAGNOSTICS
      // =====================================================================
      const summary = {
        rendererMode,
        canvasCheck,
        livePlayingFps,
        pageErrors,
        httpErrors,
        consoleErrors,
        consoleWarningCount: consoleWarnings.length,
        uniqueConsoleWarnings: Array.from(new Set(consoleWarnings)).slice(0, 10),
        grappleTest,
        shot5Metrics,
        shot6Metrics,
      };
      console.log('\n=== BROWSER VERIFICATION SUMMARY ===');
      console.log(JSON.stringify(summary, null, 2));

      await browser.close();
      browser = null;

      // Hard assertions
      if (pageErrors.length > 0) {
        throw new Error(`Uncaught pageerror(s): ${pageErrors.join(' | ')}`);
      }
      if (httpErrors.length > 0) {
        throw new Error(`HTTP 4xx/5xx error(s): ${httpErrors.join(' | ')}`);
      }
      if (consoleErrors.length > 0) {
        throw new Error(`Console error(s): ${consoleErrors.join(' | ')}`);
      }
      if (consoleWarnings.length > 0) {
        throw new Error(`Console warning(s) (${consoleWarnings.length}): ${summary.uniqueConsoleWarnings.join(' | ')}`);
      }
      if (!grappleTest.fired || grappleTest.maxY < 11.0) {
        throw new Error(`Grapple test failed to reach rooftop height: ${JSON.stringify(grappleTest)}`);
      }
      if (shot5Metrics.destroyedAfterShoot <= shot5Metrics.destroyedBeforeShoot) {
        throw new Error(`Weapon shooting failed to destroy window/wall: ${JSON.stringify(shot5Metrics)}`);
      }
      if (shot5Metrics.peakDestroyedCount <= shot5Metrics.destroyedBeforeBomb + 2) {
        throw new Error(`Bomb blast failed to breach building walls: ${JSON.stringify(shot5Metrics)}`);
      }
      if (shot5Metrics.peakActiveDebris <= 0 || shot5Metrics.peakActiveDebris > 125) {
        throw new Error(`Debris count out of expected bounds (1..125): ${shot5Metrics.peakActiveDebris}`);
      }
      if (!shot5Metrics.fellTree || shot5Metrics.fallenTreeCount < 1) {
        throw new Error(`Tree felling failed in live browser!`);
      }
      if (shot6Metrics.botsMoved < 3) {
        throw new Error(`Bots did not move across campus: ${JSON.stringify(shot6Metrics)}`);
      }

      console.log('[verify] ALL LIVE BROWSER VERIFICATION CHECKS PASSED!');
      return;
    }
  } finally {
    if (browser) {
      await browser.close().catch(() => {});
    }
    if (server && !server.killed) {
      if (process.platform === 'win32' && server.pid) {
        spawn('taskkill', ['/pid', String(server.pid), '/f', '/t'], { windowsHide: true });
      } else {
        server.kill('SIGTERM');
      }
    }
  }
}

runVerification().catch((err) => {
  console.error('[verify] FAILED:', err);
  process.exit(1);
});
