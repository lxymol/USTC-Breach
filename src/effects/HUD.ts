import { DEFAULT_MATCH_CONFIG } from '../core/constants';
import type { EventBus } from '../core/events';
import type {
  DamageSource,
  GameMode,
  GamePhase,
  HUDState,
  KillFeedItem,
  MatchConfig,
  MinimapEntity,
  ScoreRow,
  TeamId,
  Vec3,
} from '../core/types';

// ============================================================================
// PUBLIC TYPES & CALLBACK CONTRACTS
// ============================================================================

export type BotDifficulty = 'normal' | 'tactical' | 'elite';

export interface HUDStartOptions extends MatchConfig {
  difficulty?: BotDifficulty;
}

export interface HUDCallbacks {
  onStartMatch: (config: HUDStartOptions) => void;
  onResume?: () => void;
  onRestart?: () => void;
  onReturnToMenu?: () => void;
  onSensitivityChange?: (sensitivity: number) => void;
  onVolumeChange?: (volume: number) => void;
  onMuteToggle?: (muted: boolean) => void;
  onDifficultyChange?: (difficulty: BotDifficulty) => void;
}

export interface MinimapLandmark {
  label: string;
  x: number;
  z: number;
  w: number;
  d: number;
  kind: 'building' | 'plaza' | 'road';
  accent?: string;
}

interface RadarExplosionPing {
  x: number;
  z: number;
  radius: number;
  createdAt: number;
  duration: number;
}

interface DamageArcState {
  sourcePos: Vec3;
  createdAt: number;
  duration: number;
  intensity: number;
}

// ============================================================================
// DEFAULT USTC EAST CAMPUS MINIMAP SCHEMATIC
// ============================================================================

const DEFAULT_LANDMARKS: MinimapLandmark[] = [
  { label: '樱花大道', x: -27, z: 0, w: 8.5, d: 90, kind: 'road' },
  { label: '东区主干道', x: 24, z: 0, w: 48, d: 7.5, kind: 'road' },
  { label: '郭沫若广场', x: 0, z: 0, w: 36, d: 29, kind: 'plaza' },
  { label: '第一教学楼', x: 0, z: -26, w: 33, d: 16, kind: 'building', accent: '#c96b53' },
  { label: '物理实验楼', x: 0, z: 24, w: 24, d: 14, kind: 'building', accent: '#38bdf8' },
  { label: '单车棚', x: 31, z: -19, w: 12, d: 6, kind: 'building', accent: '#94a3b8' },
];

const STYLE_ID = 'ustc-hud-styles';

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatTimer(seconds: number): string {
  const s = Math.max(0, Math.ceil(seconds));
  const mins = Math.floor(s / 60);
  const rem = s % 60;
  return `${String(mins).padStart(2, '0')}:${String(rem).padStart(2, '0')}`;
}

function teamColor(team: TeamId): string {
  if (team === 'blue') return '#38bdf8';
  if (team === 'red') return '#f87171';
  return '#fbbf24';
}

function teamLabel(team: TeamId): string {
  if (team === 'blue') return '蓝队';
  if (team === 'red') return '红队';
  return '混战';
}

function sourceBadgeHtml(source: DamageSource, isHeadshot: boolean): string {
  const hs = isHeadshot ? '<span class="kf-hs" title="爆头">🎯</span>' : '';
  switch (source) {
    case 'rifle':
      return `<span class="kf-weapon kf-rifle">▬ 步枪</span>${hs}`;
    case 'shotgun':
      return `<span class="kf-weapon kf-shotgun">═ 霰弹</span>${hs}`;
    case 'bomb':
      return `<span class="kf-weapon kf-bomb">💥 爆破炸弹</span>`;
    case 'debris':
      return `<span class="kf-weapon kf-debris">🧱 建筑碎块砸杀</span>`;
    case 'fall':
      return `<span class="kf-weapon kf-fall">⬇ 坠落</span>`;
  }
}

// ============================================================================
// SCOPED TACTICAL HUD STYLESHEET
// ============================================================================

const HUD_CSS = /* css */ `
.ustc-hud {
  position: relative;
  width: 100%;
  height: 100%;
  overflow: hidden;
  pointer-events: none;
  font-family: 'Segoe UI', 'PingFang SC', 'Microsoft YaHei', system-ui, -apple-system, sans-serif;
  color: #eef5ff;
  font-variant-numeric: tabular-nums;
}

.ustc-hud * {
  box-sizing: border-box;
}

.ustc-hud .hidden {
  display: none !important;
}

/* Glass tactical card base */
.hud-glass {
  background: linear-gradient(155deg, rgba(8, 17, 33, 0.8), rgba(6, 12, 24, 0.72));
  border: 1px solid rgba(56, 189, 248, 0.24);
  box-shadow: 0 10px 30px rgba(0, 0, 0, 0.42), inset 0 1px 0 rgba(255, 255, 255, 0.06);
  backdrop-filter: blur(10px);
  -webkit-backdrop-filter: blur(10px);
}

/* ========================================================================== */
/* SCREEN VIGNETTE, DAMAGE ARC & DEBRIS CRUSH ALERT                           */
/* ========================================================================== */

.hud-damage-vignette {
  position: absolute;
  inset: 0;
  pointer-events: none;
  opacity: 0;
  background: radial-gradient(circle at center, transparent 48%, rgba(220, 38, 38, 0.72) 100%);
  transition: opacity 0.08s linear;
}

.hud-lowhp-pulse {
  position: absolute;
  inset: 0;
  pointer-events: none;
  opacity: 0;
  background: radial-gradient(circle at center, transparent 58%, rgba(185, 28, 28, 0.55) 100%);
  animation: ustc-heartbeat 1.1s ease-in-out infinite;
}

@keyframes ustc-heartbeat {
  0%, 100% { opacity: 0.22; }
  50% { opacity: 0.65; }
}

.hud-damage-arc-wrap {
  position: absolute;
  top: 50%;
  left: 50%;
  width: 240px;
  height: 240px;
  margin-left: -120px;
  margin-top: -120px;
  pointer-events: none;
  opacity: 0;
  transform: rotate(0deg);
}

.hud-damage-arc {
  position: absolute;
  top: 0;
  left: 50%;
  width: 84px;
  height: 22px;
  margin-left: -42px;
  border-top: 6px solid #ef4444;
  border-radius: 50% 50% 0 0 / 100% 100% 0 0;
  filter: drop-shadow(0 0 10px rgba(239, 68, 68, 0.9));
}

.hud-debris-banner {
  position: absolute;
  top: 16%;
  left: 50%;
  transform: translateX(-50%) scale(0.95);
  padding: 10px 26px;
  border-radius: 6px;
  background: linear-gradient(90deg, rgba(180, 42, 16, 0.9), rgba(220, 38, 38, 0.92), rgba(180, 42, 16, 0.9));
  border: 1px solid rgba(251, 191, 36, 0.85);
  box-shadow: 0 0 28px rgba(239, 68, 68, 0.65);
  color: #fff8e7;
  font-weight: 800;
  font-size: 16px;
  letter-spacing: 0.1em;
  text-shadow: 0 2px 6px rgba(0, 0, 0, 0.5);
  opacity: 0;
  pointer-events: none;
  transition: opacity 0.14s ease, transform 0.14s ease;
  z-index: 18;
  white-space: nowrap;
}

.hud-debris-banner.active {
  opacity: 1;
  transform: translateX(-50%) scale(1);
}

/* ========================================================================== */
/* ACTIVE COMBAT HUD LAYER                                                    */
/* ========================================================================== */

.hud-combat {
  position: absolute;
  inset: 0;
  pointer-events: none;
}

/* Pointer lock gentle banner */
.hud-lock-hint {
  position: absolute;
  top: 14px;
  left: 50%;
  transform: translateX(-50%);
  padding: 6px 16px;
  border-radius: 999px;
  background: rgba(0, 76, 151, 0.82);
  border: 1px solid rgba(56, 189, 248, 0.55);
  font-size: 12px;
  font-weight: 600;
  letter-spacing: 0.06em;
  color: #e6f4ff;
  box-shadow: 0 6px 18px rgba(0, 0, 0, 0.35);
}

/* Respawn Banner */
.hud-respawn-banner {
  position: absolute;
  top: 50%;
  left: 50%;
  transform: translate(-50%, -50%);
  padding: 18px 36px;
  border-radius: 12px;
  text-align: center;
  border-color: rgba(239, 68, 68, 0.55);
}

.hud-respawn-title {
  font-size: 20px;
  font-weight: 800;
  color: #fca5a5;
  letter-spacing: 0.1em;
}

.hud-respawn-sub {
  margin-top: 6px;
  font-size: 14px;
  color: #cbd5e1;
}

/* Dynamic Crosshair + Grapple Diamond + Hitmarker */
.hud-reticle-center {
  position: absolute;
  top: 50%;
  left: 50%;
  width: 0;
  height: 0;
  pointer-events: none;
}

.hud-crosshair {
  position: relative;
  transition: opacity 0.12s ease;
}

.hud-ch-dot {
  position: absolute;
  width: 3px;
  height: 3px;
  margin-left: -1.5px;
  margin-top: -1.5px;
  border-radius: 50%;
  background: rgba(255, 255, 255, 0.92);
  box-shadow: 0 0 3px rgba(0, 0, 0, 0.9);
}

.hud-ch-tick {
  position: absolute;
  background: rgba(248, 252, 255, 0.92);
  box-shadow: 0 0 2px rgba(0, 0, 0, 0.95);
}

.hud-ch-top { width: 2px; height: 10px; margin-left: -1px; bottom: 7px; }
.hud-ch-bottom { width: 2px; height: 10px; margin-left: -1px; top: 7px; }
.hud-ch-left { width: 10px; height: 2px; margin-top: -1px; right: 7px; }
.hud-ch-right { width: 10px; height: 2px; margin-top: -1px; left: 7px; }

/* Grapple Lock-On Diamond */
.hud-grapple-diamond {
  position: absolute;
  left: -16px;
  top: -16px;
  width: 32px;
  height: 32px;
  border: 2px solid #38bdf8;
  transform: rotate(45deg) scale(0.7);
  opacity: 0;
  transition: opacity 0.12s ease, transform 0.14s ease, border-color 0.14s ease;
  box-shadow: 0 0 12px rgba(56, 189, 248, 0.65), inset 0 0 8px rgba(56, 189, 248, 0.25);
}

.hud-grapple-diamond.locked {
  opacity: 0.95;
  transform: rotate(45deg) scale(1);
}

.hud-grapple-diamond.pulling {
  opacity: 1;
  border-color: #34d399;
  transform: rotate(45deg) scale(1.16);
  box-shadow: 0 0 16px rgba(52, 211, 153, 0.85);
}

.hud-grapple-dist {
  position: absolute;
  top: 26px;
  left: 50%;
  transform: translateX(-50%);
  white-space: nowrap;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.06em;
  color: #7dd3fc;
  text-shadow: 0 1px 4px rgba(0, 0, 0, 0.95);
  background: rgba(6, 14, 28, 0.65);
  padding: 2px 7px;
  border-radius: 4px;
  border: 1px solid rgba(56, 189, 248, 0.4);
  opacity: 0;
  transition: opacity 0.1s ease;
}

.hud-grapple-dist.visible {
  opacity: 1;
}

/* Hitmarker X */
.hud-hitmarker {
  position: absolute;
  left: -14px;
  top: -14px;
  width: 28px;
  height: 28px;
  opacity: 0;
  transform: scale(0.85);
  transition: transform 0.07s ease-out;
}

.hud-hm-arm {
  position: absolute;
  top: 50%;
  left: 50%;
  width: 9px;
  height: 2.4px;
  background: #ffffff;
  border-radius: 1px;
  box-shadow: 0 0 4px rgba(0, 0, 0, 0.85);
}

.hud-hm-1 { transform: translate(-50%, -50%) rotate(45deg) translateX(7px); }
.hud-hm-2 { transform: translate(-50%, -50%) rotate(135deg) translateX(7px); }
.hud-hm-3 { transform: translate(-50%, -50%) rotate(225deg) translateX(7px); }
.hud-hm-4 { transform: translate(-50%, -50%) rotate(315deg) translateX(7px); }

.hud-hitmarker.headshot .hud-hm-arm {
  background: #fbbf24;
  box-shadow: 0 0 8px rgba(251, 191, 36, 0.95);
}

.hud-hitmarker.kill .hud-hm-arm {
  background: #ef4444;
  width: 11px;
  height: 2.8px;
  box-shadow: 0 0 10px rgba(239, 68, 68, 0.95);
}

.hud-hitmarker.debris .hud-hm-arm {
  background: #f97316;
  box-shadow: 0 0 8px rgba(249, 115, 22, 0.95);
}

/* ========================================================================== */
/* TOP-LEFT: CIRCULAR CAMPUS RADAR MINIMAP                                    */
/* ========================================================================== */

.hud-top-left {
  position: absolute;
  top: 16px;
  left: 16px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 6px;
}

.hud-minimap-frame {
  position: relative;
  width: 166px;
  height: 166px;
  border-radius: 50%;
  padding: 4px;
  background: radial-gradient(circle, rgba(10, 22, 42, 0.85) 0%, rgba(5, 11, 22, 0.92) 100%);
  border: 2px solid rgba(56, 189, 248, 0.45);
  box-shadow: 0 8px 24px rgba(0, 0, 0, 0.5), inset 0 0 18px rgba(0, 76, 151, 0.35);
}

.hud-minimap-canvas {
  width: 154px;
  height: 154px;
  border-radius: 50%;
  display: block;
}

.hud-minimap-n {
  position: absolute;
  top: 3px;
  left: 50%;
  transform: translateX(-50%);
  font-size: 9px;
  font-weight: 800;
  color: #38bdf8;
  background: rgba(6, 14, 28, 0.88);
  padding: 0 4px;
  border-radius: 3px;
  line-height: 13px;
}

.hud-destruction-chip {
  padding: 3px 10px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 600;
  color: #b8cde8;
  letter-spacing: 0.04em;
  display: flex;
  gap: 8px;
}

/* ========================================================================== */
/* TOP-RIGHT: MATCH SCORE, TIMER, FPS & KILL FEED                             */
/* ========================================================================== */

.hud-top-right {
  position: absolute;
  top: 16px;
  right: 16px;
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 8px;
  max-width: 390px;
}

.hud-match-bar {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 7px 14px;
  border-radius: 8px;
}

.hud-score-block {
  display: flex;
  align-items: baseline;
  gap: 6px;
  font-size: 13px;
  font-weight: 700;
}

.hud-score-blue { color: #38bdf8; font-size: 18px; font-weight: 800; }
.hud-score-red { color: #f87171; font-size: 18px; font-weight: 800; }
.hud-score-ffa { color: #fbbf24; font-size: 18px; font-weight: 800; }
.hud-score-sep { color: #64748b; font-size: 12px; }

.hud-timer {
  padding: 2px 9px;
  border-radius: 5px;
  background: rgba(0, 76, 151, 0.45);
  border: 1px solid rgba(56, 189, 248, 0.35);
  font-size: 14px;
  font-weight: 800;
  color: #f1f7ff;
  letter-spacing: 0.06em;
}

.hud-fps-pill {
  font-size: 11px;
  font-weight: 700;
  color: #86efac;
  background: rgba(15, 23, 42, 0.65);
  padding: 2px 7px;
  border-radius: 4px;
  border: 1px solid rgba(134, 239, 172, 0.25);
}

.hud-killfeed {
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 5px;
  width: 100%;
}

.kf-row {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: 5px;
  background: rgba(8, 15, 28, 0.78);
  border-right: 3px solid rgba(56, 189, 248, 0.6);
  font-size: 12px;
  font-weight: 600;
  white-space: nowrap;
  box-shadow: 0 3px 10px rgba(0, 0, 0, 0.32);
}

.kf-row.kf-debris-row {
  border-right-color: #f59e0b;
  background: rgba(34, 18, 8, 0.85);
}

.kf-row.kf-bomb-row {
  border-right-color: #ef4444;
}

.kf-weapon {
  padding: 1px 6px;
  border-radius: 4px;
  font-size: 11px;
  font-weight: 700;
}

.kf-rifle { background: rgba(148, 163, 184, 0.2); color: #e2e8f0; }
.kf-shotgun { background: rgba(251, 146, 60, 0.2); color: #fdba74; }
.kf-bomb { background: rgba(239, 68, 68, 0.28); color: #fca5a5; }
.kf-debris { background: rgba(245, 158, 11, 0.3); color: #fde68a; }
.kf-fall { background: rgba(100, 116, 139, 0.28); color: #cbd5e1; }
.kf-hs { font-size: 12px; }

/* ========================================================================== */
/* BOTTOM-LEFT: HEALTH BAR, LOCATION & CAMERA PILL                            */
/* ========================================================================== */

.hud-bottom-left {
  position: absolute;
  bottom: 20px;
  left: 20px;
  display: flex;
  flex-direction: column;
  gap: 8px;
  min-width: 248px;
}

.hud-meta-pills {
  display: flex;
  align-items: center;
  gap: 8px;
}

.hud-loc-badge {
  padding: 4px 11px;
  border-radius: 6px;
  font-size: 12px;
  font-weight: 700;
  color: #e0f2fe;
  border-left: 3px solid #004C97;
}

.hud-cam-pill {
  padding: 4px 9px;
  border-radius: 6px;
  font-size: 11px;
  font-weight: 700;
  color: #93c5fd;
  letter-spacing: 0.04em;
}

.hud-hp-card {
  padding: 11px 15px;
  border-radius: 10px;
  display: flex;
  flex-direction: column;
  gap: 7px;
}

.hud-hp-header {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
}

.hud-hp-label {
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.12em;
  color: #7dd3fc;
}

.hud-hp-num {
  font-size: 30px;
  font-weight: 900;
  line-height: 1;
  color: #f8fafc;
}

.hud-hp-max {
  font-size: 13px;
  font-weight: 600;
  color: #94a3b8;
  margin-left: 3px;
}

.hud-hp-track {
  position: relative;
  height: 10px;
  border-radius: 5px;
  background: rgba(15, 23, 42, 0.85);
  overflow: hidden;
  border: 1px solid rgba(148, 163, 184, 0.2);
}

.hud-hp-drain {
  position: absolute;
  inset: 0 auto 0 0;
  width: 100%;
  background: rgba(248, 113, 113, 0.85);
  transition: width 0.42s cubic-bezier(0.22, 1, 0.36, 1);
}

.hud-hp-fill {
  position: absolute;
  inset: 0 auto 0 0;
  width: 100%;
  background: linear-gradient(90deg, #004C97, #38bdf8);
  transition: width 0.08s linear;
}

.hud-hp-fill.warn {
  background: linear-gradient(90deg, #d97706, #fbbf24);
}

.hud-hp-fill.critical {
  background: linear-gradient(90deg, #b91c1c, #ef4444);
}

/* ========================================================================== */
/* BOTTOM-CENTER: TACTICAL ABILITY CARDS (GRAPPLE + BOMB)                     */
/* ========================================================================== */

.hud-bottom-center {
  position: absolute;
  bottom: 20px;
  left: 50%;
  transform: translateX(-50%);
  display: flex;
  gap: 12px;
}

.hud-ability-card {
  position: relative;
  width: 162px;
  padding: 9px 12px 11px;
  border-radius: 10px;
  overflow: hidden;
  transition: border-color 0.15s ease, box-shadow 0.15s ease;
}

.hud-ability-card.ready {
  border-color: rgba(56, 189, 248, 0.65);
  box-shadow: 0 6px 20px rgba(0, 76, 151, 0.45);
}

.hud-ability-card.active {
  border-color: #34d399;
  box-shadow: 0 0 22px rgba(52, 211, 153, 0.55);
}

.hud-ability-card.flight {
  border-color: #f97316;
  box-shadow: 0 0 22px rgba(249, 115, 22, 0.6);
}

.hud-ability-card.cooling {
  opacity: 0.78;
  border-color: rgba(148, 163, 184, 0.22);
}

.hud-ab-top {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 6px;
}

.hud-keycap {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-width: 24px;
  height: 22px;
  padding: 0 6px;
  border-radius: 5px;
  background: linear-gradient(180deg, #0a5dc2, #004C97);
  border: 1px solid rgba(125, 211, 252, 0.6);
  font-size: 12px;
  font-weight: 800;
  color: #ffffff;
}

.hud-ab-title {
  font-size: 13px;
  font-weight: 800;
  color: #f1f7ff;
  flex: 1;
}

.hud-ab-charges {
  display: flex;
  gap: 4px;
}

.hud-charge-pip {
  width: 8px;
  height: 8px;
  border-radius: 50%;
  background: rgba(148, 163, 184, 0.25);
  border: 1px solid rgba(148, 163, 184, 0.45);
}

.hud-charge-pip.filled {
  background: #fbbf24;
  border-color: #fde68a;
  box-shadow: 0 0 6px rgba(251, 191, 36, 0.8);
}

.hud-ab-status {
  margin-top: 6px;
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.05em;
  color: #7dd3fc;
  display: flex;
  justify-content: space-between;
  align-items: center;
}

.hud-ability-card.active .hud-ab-status { color: #6ee7b7; }
.hud-ability-card.flight .hud-ab-status { color: #fdba74; }
.hud-ability-card.cooling .hud-ab-status { color: #94a3b8; }

.hud-ab-progress {
  position: absolute;
  left: 0;
  right: 0;
  bottom: 0;
  height: 3px;
  background: rgba(15, 23, 42, 0.8);
}

.hud-ab-progress-fill {
  height: 100%;
  width: 100%;
  background: linear-gradient(90deg, #004C97, #38bdf8);
  transition: width 0.08s linear;
}

.hud-ability-card.flight .hud-ab-progress-fill {
  background: linear-gradient(90deg, #ea580c, #fbbf24);
}

/* ========================================================================== */
/* BOTTOM-RIGHT: ACTIVE WEAPON & AMMO                                         */
/* ========================================================================== */

.hud-bottom-right {
  position: absolute;
  bottom: 20px;
  right: 20px;
  min-width: 244px;
  padding: 12px 16px;
  border-radius: 10px;
  display: flex;
  flex-direction: column;
  gap: 6px;
  text-align: right;
}

.hud-weapon-slots {
  display: flex;
  justify-content: flex-end;
  gap: 6px;
  font-size: 11px;
  font-weight: 700;
}

.hud-slot-tag {
  padding: 2px 7px;
  border-radius: 4px;
  background: rgba(15, 23, 42, 0.6);
  color: #64748b;
  border: 1px solid rgba(148, 163, 184, 0.18);
}

.hud-slot-tag.active {
  background: rgba(0, 76, 151, 0.68);
  color: #e0f2fe;
  border-color: rgba(56, 189, 248, 0.65);
}

.hud-weapon-name {
  font-size: 14px;
  font-weight: 800;
  color: #dbeafe;
  letter-spacing: 0.04em;
}

.hud-ammo-row {
  display: flex;
  align-items: baseline;
  justify-content: flex-end;
  gap: 6px;
}

.hud-ammo-cur {
  font-size: 38px;
  font-weight: 900;
  line-height: 1;
  color: #ffffff;
}

.hud-ammo-cur.low {
  color: #f87171;
}

.hud-ammo-sep {
  font-size: 18px;
  color: #64748b;
}

.hud-ammo-res {
  font-size: 19px;
  font-weight: 700;
  color: #94a3b8;
}

.hud-reload-wrap {
  margin-top: 2px;
}

.hud-reload-label {
  font-size: 11px;
  font-weight: 700;
  color: #fbbf24;
  letter-spacing: 0.08em;
  margin-bottom: 3px;
}

.hud-reload-track {
  height: 5px;
  border-radius: 3px;
  background: rgba(15, 23, 42, 0.85);
  overflow: hidden;
}

.hud-reload-fill {
  height: 100%;
  width: 0%;
  background: linear-gradient(90deg, #f59e0b, #fde047);
}

/* ========================================================================== */
/* TAB SCOREBOARD OVERLAY                                                     */
/* ========================================================================== */

.hud-scoreboard-overlay {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(5, 10, 20, 0.45);
  z-index: 25;
}

.hud-scoreboard-panel {
  width: min(720px, 90vw);
  padding: 20px 24px;
  border-radius: 14px;
}

.hud-sb-title {
  display: flex;
  justify-content: space-between;
  align-items: center;
  margin-bottom: 14px;
  padding-bottom: 10px;
  border-bottom: 1px solid rgba(56, 189, 248, 0.25);
}

.hud-sb-title h3 {
  font-size: 18px;
  font-weight: 800;
  letter-spacing: 0.08em;
}

.hud-sb-table {
  width: 100%;
  border-collapse: collapse;
  font-size: 13px;
}

.hud-sb-table th {
  text-align: left;
  padding: 8px 10px;
  font-size: 11px;
  color: #7dd3fc;
  letter-spacing: 0.08em;
  border-bottom: 1px solid rgba(148, 163, 184, 0.22);
}

.hud-sb-table td {
  padding: 8px 10px;
  border-bottom: 1px solid rgba(148, 163, 184, 0.1);
}

.hud-sb-table tr.is-player {
  background: rgba(0, 76, 151, 0.36);
  font-weight: 700;
}

.hud-sb-table tr.is-dead {
  opacity: 0.58;
}

.sb-team-badge {
  display: inline-block;
  padding: 2px 7px;
  border-radius: 4px;
  font-size: 11px;
  font-weight: 700;
}

/* ========================================================================== */
/* MAIN MENU OVERLAY (SEMI-TRANSPARENT OVER LIVE 3D USTC FLYOVER)             */
/* ========================================================================== */

.hud-menu-overlay {
  position: absolute;
  inset: 0;
  pointer-events: auto;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  padding: clamp(20px, 3.6vh, 42px) clamp(24px, 4vw, 56px);
  background: linear-gradient(
    90deg,
    rgba(6, 13, 27, 0.84) 0%,
    rgba(6, 13, 27, 0.52) 48%,
    rgba(6, 13, 27, 0.14) 100%
  );
  z-index: 30;
}

.menu-header {
  max-width: 640px;
}

.menu-eyebrow {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 4px 12px;
  border-radius: 999px;
  background: rgba(0, 76, 151, 0.45);
  border: 1px solid rgba(56, 189, 248, 0.45);
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.2em;
  color: #7dd3fc;
}

.menu-title {
  margin-top: 12px;
  font-size: clamp(34px, 4.8vw, 56px);
  font-weight: 900;
  letter-spacing: 0.06em;
  line-height: 1.08;
  background: linear-gradient(135deg, #ffffff 0%, #bae6fd 58%, #ffd1a6 100%);
  -webkit-background-clip: text;
  background-clip: text;
  color: transparent;
  text-shadow: 0 8px 32px rgba(0, 76, 151, 0.35);
}

.menu-subtitle {
  margin-top: 8px;
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 0.12em;
  color: #b7cce6;
}

.menu-card {
  width: min(470px, 92vw);
  padding: 20px 22px;
  border-radius: 14px;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.menu-field {
  display: flex;
  flex-direction: column;
  gap: 7px;
}

.menu-label {
  font-size: 11px;
  font-weight: 700;
  letter-spacing: 0.12em;
  color: #7dd3fc;
  display: flex;
  justify-content: space-between;
}

.menu-pills {
  display: flex;
  gap: 8px;
  flex-wrap: wrap;
}

.menu-pill {
  flex: 1;
  min-width: 72px;
  padding: 8px 12px;
  border-radius: 7px;
  border: 1px solid rgba(148, 163, 184, 0.25);
  background: rgba(12, 22, 42, 0.72);
  color: #cbd5e1;
  font-size: 13px;
  font-weight: 700;
  cursor: pointer;
  transition: all 0.14s ease;
}

.menu-pill:hover {
  border-color: rgba(56, 189, 248, 0.6);
  color: #ffffff;
}

.menu-pill.selected {
  background: linear-gradient(135deg, #004C97, #0284c7);
  border-color: #7dd3fc;
  color: #ffffff;
  box-shadow: 0 0 16px rgba(56, 189, 248, 0.35);
}

.menu-btn-primary {
  margin-top: 4px;
  padding: 14px 22px;
  border-radius: 9px;
  border: 1px solid rgba(125, 211, 252, 0.8);
  background: linear-gradient(135deg, #004C97 0%, #0369a1 52%, #0284c7 100%);
  color: #ffffff;
  font-size: 17px;
  font-weight: 900;
  letter-spacing: 0.14em;
  cursor: pointer;
  box-shadow: 0 10px 26px rgba(0, 76, 151, 0.55);
  transition: transform 0.12s ease, box-shadow 0.12s ease, filter 0.12s ease;
}

.menu-btn-primary:hover {
  transform: translateY(-1px);
  filter: brightness(1.12);
  box-shadow: 0 14px 32px rgba(2, 132, 199, 0.65);
}

.menu-btn-primary:active {
  transform: translateY(1px);
}

.menu-controls-bar {
  padding: 10px 16px;
  border-radius: 9px;
  font-size: 12px;
  line-height: 1.65;
  color: #cbd5e1;
  max-width: 1040px;
}

.menu-controls-bar strong {
  color: #7dd3fc;
}

/* ========================================================================== */
/* PAUSE & VICTORY MODAL OVERLAYS                                             */
/* ========================================================================== */

.hud-modal-overlay {
  position: absolute;
  inset: 0;
  pointer-events: auto;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(5, 11, 22, 0.68);
  backdrop-filter: blur(6px);
  z-index: 35;
}

.hud-modal-card {
  width: min(440px, 90vw);
  padding: 26px 28px;
  border-radius: 14px;
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.hud-victory-card {
  width: min(740px, 92vw);
  max-height: 88vh;
  overflow-y: auto;
}

.modal-title {
  font-size: 26px;
  font-weight: 900;
  letter-spacing: 0.1em;
  text-align: center;
}

.modal-sub {
  text-align: center;
  font-size: 13px;
  color: #93c5fd;
  letter-spacing: 0.08em;
}

.hud-slider-row {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.hud-slider-head {
  display: flex;
  justify-content: space-between;
  font-size: 13px;
  font-weight: 700;
  color: #dbeafe;
}

.hud-slider {
  width: 100%;
  accent-color: #38bdf8;
  cursor: pointer;
}

.hud-btn-stack {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.hud-btn-row {
  display: flex;
  gap: 12px;
}

.hud-btn-row > button {
  flex: 1;
}

.hud-btn-secondary {
  padding: 11px 18px;
  border-radius: 8px;
  border: 1px solid rgba(148, 163, 184, 0.35);
  background: rgba(15, 23, 42, 0.8);
  color: #e2e8f0;
  font-size: 14px;
  font-weight: 700;
  letter-spacing: 0.08em;
  cursor: pointer;
  transition: all 0.14s ease;
}

.hud-btn-secondary:hover {
  border-color: rgba(56, 189, 248, 0.7);
  background: rgba(0, 76, 151, 0.45);
  color: #ffffff;
}

.victory-stats-grid {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 10px;
}

.victory-stat-box {
  padding: 12px 10px;
  border-radius: 9px;
  background: rgba(10, 20, 38, 0.75);
  border: 1px solid rgba(56, 189, 248, 0.22);
  text-align: center;
}

.victory-stat-val {
  font-size: 24px;
  font-weight: 900;
  color: #38bdf8;
}

.victory-stat-lbl {
  margin-top: 4px;
  font-size: 11px;
  color: #94a3b8;
  font-weight: 600;
}

.mvp-badge {
  display: inline-block;
  margin-left: 6px;
  padding: 1px 6px;
  border-radius: 4px;
  background: rgba(251, 191, 36, 0.22);
  border: 1px solid rgba(251, 191, 36, 0.6);
  color: #fde68a;
  font-size: 10px;
  font-weight: 800;
}
`;

// ============================================================================
// MAIN TACTICAL HUD CLASS
// ============================================================================

/**
 * Decoupled Tactical HUD & Campus Radar for USTC Campus Combat.
 * Renders cleanly inside `#hud-root` from `HUDState` snapshots and communicates
 * user actions solely through `HUDCallbacks`. Optionally listens to `EventBus`
 * for real-time directional damage arcs, debris impact alerts, and radar blast pings.
 */
export class HUD {
  private readonly root: HTMLElement;
  private readonly callbacks: HUDCallbacks;
  private readonly events?: EventBus;
  private readonly unsubscribers: Array<() => void> = [];

  private readonly container: HTMLDivElement;
  private styleEl: HTMLStyleElement | null = null;

  // Menu state
  private selectedMode: GameMode = DEFAULT_MATCH_CONFIG.mode;
  private selectedBotCount: number = DEFAULT_MATCH_CONFIG.botCount;
  private selectedDifficulty: BotDifficulty = 'tactical';
  private selectedScoreLimit: number = DEFAULT_MATCH_CONFIG.scoreLimit;

  // Pause settings state
  private sensitivity = 1.0;
  private volume = 0.8;
  private muted = false;

  // Live combat transient cues
  private tabHeld = false;
  private lastPhase: GamePhase | null = null;
  private debrisBannerUntil = 0;
  private bombInFlightUntil = 0;
  private damageArc: DamageArcState | null = null;
  private readonly radarPings: RadarExplosionPing[] = [];
  private landmarks: MinimapLandmark[] = [...DEFAULT_LANDMARKS];
  private lastMinimapDraw = 0;
  private lastPlayerEntity: MinimapEntity | null = null;

  // Dirty-check caches for zero wasted DOM mutations
  private prevHp = -1;
  private prevMaxHp = -1;
  private prevAlive: boolean | null = null;
  private prevRespawnText = '';
  private prevLocation = '';
  private prevCameraMode = '';
  private prevWeaponId = '';
  private prevWeaponName = '';
  private prevAmmo = -1;
  private prevReserve = -1;
  private prevReloading: boolean | null = null;
  private prevFps = -1;
  private prevMatchText = '';
  private prevTimerText = '';
  private prevDestructionText = '';
  private prevKillFeedSig = '';
  private prevScoreboardSig = '';
  private prevVictorySig = '';
  private prevPointerLocked: boolean | null = null;

  // Cached DOM references
  private readonly menuOverlay: HTMLDivElement;
  private readonly combatLayer: HTMLDivElement;
  private readonly pauseOverlay: HTMLDivElement;
  private readonly victoryOverlay: HTMLDivElement;
  private readonly scoreboardOverlay: HTMLDivElement;

  private readonly damageVignetteEl: HTMLDivElement;
  private readonly lowHpPulseEl: HTMLDivElement;
  private readonly damageArcWrapEl: HTMLDivElement;
  private readonly debrisBannerEl: HTMLDivElement;
  private readonly lockHintEl: HTMLDivElement;
  private readonly respawnBannerEl: HTMLDivElement;
  private readonly respawnTimerEl: HTMLSpanElement;

  private readonly crosshairEl: HTMLDivElement;
  private readonly chTop: HTMLDivElement;
  private readonly chBottom: HTMLDivElement;
  private readonly chLeft: HTMLDivElement;
  private readonly chRight: HTMLDivElement;
  private readonly grappleDiamondEl: HTMLDivElement;
  private readonly grappleDistEl: HTMLDivElement;
  private readonly hitmarkerEl: HTMLDivElement;

  private readonly minimapCanvas: HTMLCanvasElement;
  private readonly minimapCtx: CanvasRenderingContext2D | null;
  private readonly destructionChipEl: HTMLDivElement;

  private readonly matchScoreEl: HTMLDivElement;
  private readonly timerEl: HTMLDivElement;
  private readonly fpsEl: HTMLDivElement;
  private readonly killFeedEl: HTMLDivElement;

  private readonly locationBadgeEl: HTMLDivElement;
  private readonly cameraPillEl: HTMLDivElement;
  private readonly hpNumEl: HTMLSpanElement;
  private readonly hpMaxEl: HTMLSpanElement;
  private readonly hpDrainEl: HTMLDivElement;
  private readonly hpFillEl: HTMLDivElement;

  private readonly grappleCardEl: HTMLDivElement;
  private readonly grappleStatusEl: HTMLDivElement;
  private readonly grappleBarEl: HTMLDivElement;

  private readonly bombCardEl: HTMLDivElement;
  private readonly bombChargesEl: HTMLDivElement;
  private readonly bombStatusEl: HTMLDivElement;
  private readonly bombBarEl: HTMLDivElement;

  private readonly slotRifleEl: HTMLSpanElement;
  private readonly slotShotgunEl: HTMLSpanElement;
  private readonly weaponNameEl: HTMLDivElement;
  private readonly ammoCurEl: HTMLSpanElement;
  private readonly ammoResEl: HTMLSpanElement;
  private readonly reloadWrapEl: HTMLDivElement;
  private readonly reloadFillEl: HTMLDivElement;

  private readonly scoreboardBodyEl: HTMLTableSectionElement;
  private readonly victoryTitleEl: HTMLDivElement;
  private readonly victorySubEl: HTMLDivElement;
  private readonly victoryStatsEl: HTMLDivElement;
  private readonly victoryBodyEl: HTMLTableSectionElement;

  private readonly boundKeyDown: (e: KeyboardEvent) => void;
  private readonly boundKeyUp: (e: KeyboardEvent) => void;
  private readonly boundBlur: () => void;

  constructor(root: HTMLElement, callbacks: HUDCallbacks, events?: EventBus) {
    this.root = root;
    this.callbacks = callbacks;
    this.events = events;

    this.injectStyles();

    this.container = document.createElement('div');
    this.container.className = 'ustc-hud';
    this.container.innerHTML = this.buildMarkup();
    this.root.innerHTML = '';
    this.root.appendChild(this.container);

    // Query required DOM elements once
    this.menuOverlay = this.q('.hud-menu-overlay');
    this.combatLayer = this.q('.hud-combat');
    this.pauseOverlay = this.q('#hud-pause-overlay');
    this.victoryOverlay = this.q('#hud-victory-overlay');
    this.scoreboardOverlay = this.q('#hud-scoreboard-overlay');

    this.damageVignetteEl = this.q('.hud-damage-vignette');
    this.lowHpPulseEl = this.q('.hud-lowhp-pulse');
    this.damageArcWrapEl = this.q('.hud-damage-arc-wrap');
    this.debrisBannerEl = this.q('.hud-debris-banner');
    this.lockHintEl = this.q('.hud-lock-hint');
    this.respawnBannerEl = this.q('.hud-respawn-banner');
    this.respawnTimerEl = this.q('#hud-respawn-sec');

    this.crosshairEl = this.q('.hud-crosshair');
    this.chTop = this.q('.hud-ch-top');
    this.chBottom = this.q('.hud-ch-bottom');
    this.chLeft = this.q('.hud-ch-left');
    this.chRight = this.q('.hud-ch-right');
    this.grappleDiamondEl = this.q('.hud-grapple-diamond');
    this.grappleDistEl = this.q('.hud-grapple-dist');
    this.hitmarkerEl = this.q('.hud-hitmarker');

    this.minimapCanvas = this.q<HTMLCanvasElement>('.hud-minimap-canvas');
    this.minimapCtx = this.minimapCanvas.getContext('2d');
    this.destructionChipEl = this.q('.hud-destruction-chip');

    this.matchScoreEl = this.q('.hud-score-block');
    this.timerEl = this.q('.hud-timer');
    this.fpsEl = this.q('.hud-fps-pill');
    this.killFeedEl = this.q('.hud-killfeed');

    this.locationBadgeEl = this.q('.hud-loc-badge');
    this.cameraPillEl = this.q('.hud-cam-pill');
    this.hpNumEl = this.q('.hud-hp-num');
    this.hpMaxEl = this.q('.hud-hp-max');
    this.hpDrainEl = this.q('.hud-hp-drain');
    this.hpFillEl = this.q('.hud-hp-fill');

    this.grappleCardEl = this.q('#hud-card-grapple');
    this.grappleStatusEl = this.q('#hud-grapple-status');
    this.grappleBarEl = this.q('#hud-grapple-bar');

    this.bombCardEl = this.q('#hud-card-bomb');
    this.bombChargesEl = this.q('#hud-bomb-charges');
    this.bombStatusEl = this.q('#hud-bomb-status');
    this.bombBarEl = this.q('#hud-bomb-bar');

    this.slotRifleEl = this.q('#hud-slot-rifle');
    this.slotShotgunEl = this.q('#hud-slot-shotgun');
    this.weaponNameEl = this.q('.hud-weapon-name');
    this.ammoCurEl = this.q('.hud-ammo-cur');
    this.ammoResEl = this.q('.hud-ammo-res');
    this.reloadWrapEl = this.q('.hud-reload-wrap');
    this.reloadFillEl = this.q('.hud-reload-fill');

    this.scoreboardBodyEl = this.q('#hud-sb-body');
    this.victoryTitleEl = this.q('#hud-victory-title');
    this.victorySubEl = this.q('#hud-victory-sub');
    this.victoryStatsEl = this.q('#hud-victory-stats');
    this.victoryBodyEl = this.q('#hud-victory-body');

    this.wireMenuInteractions();
    this.wirePauseInteractions();
    this.wireVictoryInteractions();
    this.subscribeOptionalEvents();

    // Tab scoreboard listener
    this.boundKeyDown = (e: KeyboardEvent) => {
      if (e.code === 'Tab' && this.lastPhase === 'playing') {
        e.preventDefault();
        if (!this.tabHeld) {
          this.tabHeld = true;
          this.scoreboardOverlay.classList.remove('hidden');
        }
      }
    };
    this.boundKeyUp = (e: KeyboardEvent) => {
      if (e.code === 'Tab') {
        e.preventDefault();
        this.tabHeld = false;
        this.scoreboardOverlay.classList.add('hidden');
      }
    };
    this.boundBlur = () => {
      this.tabHeld = false;
      this.scoreboardOverlay.classList.add('hidden');
    };

    window.addEventListener('keydown', this.boundKeyDown);
    window.addEventListener('keyup', this.boundKeyUp);
    window.addEventListener('blur', this.boundBlur);
  }

  // ============================================================================
  // PUBLIC API & EVENT TRIGGER HELPERS
  // ============================================================================

  setMinimapLandmarks(landmarks: MinimapLandmark[]): void {
    this.landmarks = landmarks.length > 0 ? [...landmarks] : [...DEFAULT_LANDMARKS];
  }

  triggerDamageIndicator(
    sourcePos: Vec3,
    amount = 20,
    source: DamageSource = 'rifle'
  ): void {
    const now = performance.now();
    this.damageArc = {
      sourcePos: { ...sourcePos },
      createdAt: now,
      duration: 950,
      intensity: Math.min(1, Math.max(0.35, amount / 45)),
    };
    if (source === 'debris') {
      this.triggerDebrisWarning();
    }
  }

  triggerDebrisWarning(): void {
    this.debrisBannerUntil = performance.now() + 2100;
  }

  triggerExplosionPing(position: Vec3, radius = 7.5): void {
    this.radarPings.push({
      x: position.x,
      z: position.z,
      radius: Math.max(4, radius),
      createdAt: performance.now(),
      duration: 2400,
    });
    if (this.radarPings.length > 10) {
      this.radarPings.shift();
    }
  }

  setBombInFlight(active: boolean): void {
    this.bombInFlightUntil = active ? performance.now() + 2200 : 0;
  }

  /**
   * High-frequency HUD update consuming immutable HUDState snapshots.
   * Uses strict dirty-checking so DOM mutations stay minimal at 60+ FPS.
   */
  update(state: HUDState): void {
    const now = performance.now();

    // 1. Phase transitions
    if (state.phase !== this.lastPhase) {
      this.lastPhase = state.phase;
      this.menuOverlay.classList.toggle('hidden', state.phase !== 'menu');
      this.combatLayer.classList.toggle('hidden', state.phase !== 'playing');
      this.pauseOverlay.classList.toggle('hidden', state.phase !== 'paused');
      this.victoryOverlay.classList.toggle('hidden', state.phase !== 'victory');
      if (state.phase !== 'playing') {
        this.tabHeld = false;
        this.scoreboardOverlay.classList.add('hidden');
      }
    }

    if (state.phase === 'victory') {
      this.updateVictoryScreen(state);
      return;
    }

    if (state.phase !== 'playing') {
      return;
    }

    // Track player minimap entity for directional damage arc math
    if (state.minimapEntities) {
      const playerEnt = state.minimapEntities.find((e) => e.isPlayer);
      if (playerEnt) this.lastPlayerEntity = playerEnt;
    }

    // 2. Pointer lock hint & Respawn overlay
    if (state.pointerLocked !== this.prevPointerLocked) {
      this.prevPointerLocked = state.pointerLocked;
      this.lockHintEl.classList.toggle('hidden', state.pointerLocked);
    }

    if (state.alive !== this.prevAlive) {
      this.prevAlive = state.alive;
      this.respawnBannerEl.classList.toggle('hidden', state.alive);
    }
    if (!state.alive) {
      const rTxt = `${Math.max(0, state.respawnTimer).toFixed(1)}s`;
      if (rTxt !== this.prevRespawnText) {
        this.prevRespawnText = rTxt;
        this.respawnTimerEl.textContent = rTxt;
      }
    }

    // 3. Damage vignette, low-HP heartbeat, directional arc & debris warning banner
    const flashOp = Math.max(0, Math.min(0.88, state.damageFlash));
    this.damageVignetteEl.style.opacity = flashOp > 0.01 ? flashOp.toFixed(3) : '0';

    const showLowHp = state.alive && state.hp > 0 && state.hp <= 30;
    this.lowHpPulseEl.classList.toggle('hidden', !showLowHp);

    this.updateDamageArc(now);
    this.debrisBannerEl.classList.toggle('active', now < this.debrisBannerUntil);

    // 4. Dynamic Crosshair + Grapple Lock-On Diamond + Hitmarker
    this.updateCrosshairAndHitmarker(state);

    // 5. Health Bar + USTC Location + Camera Mode
    this.updateVitalityAndLocation(state);

    // 6. Tactical Abilities (Grapple + Bomb)
    this.updateAbilities(state, now);

    // 7. Weapon & Ammo
    this.updateWeapon(state);

    // 8. Top-Right Match Score, Timer, FPS & Kill Feed
    this.updateMatchAndKillFeed(state);

    // 9. Top-Left Circular Minimap Radar (throttled ~30fps) & Destruction Counter
    const destTxt = `🧱 碎块 ${state.activeDebris}  ·  🏗 破坏 ${state.destroyedPieces}`;
    if (destTxt !== this.prevDestructionText) {
      this.prevDestructionText = destTxt;
      this.destructionChipEl.textContent = destTxt;
    }
    if (now - this.lastMinimapDraw >= 32) {
      this.lastMinimapDraw = now;
      this.drawMinimap(state, now);
    }

    // 10. Tab Scoreboard (only re-rendered while Tab is held!)
    if (this.tabHeld) {
      this.updateScoreboardTable(state.scoreboard, this.scoreboardBodyEl, false);
    }
  }

  dispose(): void {
    for (const unsub of this.unsubscribers) {
      unsub();
    }
    this.unsubscribers.length = 0;

    window.removeEventListener('keydown', this.boundKeyDown);
    window.removeEventListener('keyup', this.boundKeyUp);
    window.removeEventListener('blur', this.boundBlur);

    this.container.remove();
    if (this.styleEl && this.styleEl.parentElement) {
      this.styleEl.remove();
      this.styleEl = null;
    }
  }

  // ============================================================================
  // DOM BUILDERS & EVENT WIRING
  // ============================================================================

  private injectStyles(): void {
    const existing = document.getElementById(STYLE_ID) as HTMLStyleElement | null;
    if (existing) {
      this.styleEl = existing;
      return;
    }
    const style = document.createElement('style');
    style.id = STYLE_ID;
    style.textContent = HUD_CSS;
    document.head.appendChild(style);
    this.styleEl = style;
  }

  private q<T extends HTMLElement = HTMLDivElement>(selector: string): T {
    const el = this.container.querySelector(selector);
    if (!el) {
      throw new Error(`USTC HUD missing expected element: ${selector}`);
    }
    return el as T;
  }

  private buildMarkup(): string {
    return /* html */ `
      <!-- Screen-wide Feedback Effects -->
      <div class="hud-damage-vignette"></div>
      <div class="hud-lowhp-pulse hidden"></div>
      <div class="hud-damage-arc-wrap"><div class="hud-damage-arc"></div></div>
      <div class="hud-debris-banner">⚠ 建筑碎块撞击! DEBRIS IMPACT</div>

      <!-- ACTIVE COMBAT HUD -->
      <div class="hud-combat hidden">
        <div class="hud-lock-hint hidden">点击画面锁定鼠标视角 · Click to lock aim (ESC 暂停)</div>

        <div class="hud-respawn-banner hud-glass hidden">
          <div class="hud-respawn-title">阵亡 · RESPAWNING</div>
          <div class="hud-respawn-sub">正在重返中科大东区战境 <span id="hud-respawn-sec">3.0s</span></div>
        </div>

        <!-- Center Crosshair + Grapple Lock Diamond + Hitmarker -->
        <div class="hud-reticle-center">
          <div class="hud-crosshair">
            <div class="hud-ch-dot"></div>
            <div class="hud-ch-tick hud-ch-top"></div>
            <div class="hud-ch-tick hud-ch-bottom"></div>
            <div class="hud-ch-tick hud-ch-left"></div>
            <div class="hud-ch-tick hud-ch-right"></div>
          </div>
          <div class="hud-grapple-diamond"></div>
          <div class="hud-grapple-dist"></div>
          <div class="hud-hitmarker">
            <div class="hud-hm-arm hud-hm-1"></div>
            <div class="hud-hm-arm hud-hm-2"></div>
            <div class="hud-hm-arm hud-hm-3"></div>
            <div class="hud-hm-arm hud-hm-4"></div>
          </div>
        </div>

        <!-- Top-Left Circular Campus Minimap Radar -->
        <div class="hud-top-left">
          <div class="hud-minimap-frame">
            <canvas class="hud-minimap-canvas" width="154" height="154"></canvas>
            <div class="hud-minimap-n">N</div>
          </div>
          <div class="hud-destruction-chip hud-glass">🧱 碎块 0 · 🏗 破坏 0</div>
        </div>

        <!-- Top-Right Match Score, Timer, FPS & Kill Feed -->
        <div class="hud-top-right">
          <div class="hud-match-bar hud-glass">
            <div class="hud-score-block"></div>
            <div class="hud-timer">05:00</div>
            <div class="hud-fps-pill">60 FPS</div>
          </div>
          <div class="hud-killfeed"></div>
        </div>

        <!-- Bottom-Left Health, USTC Location & Camera Mode -->
        <div class="hud-bottom-left">
          <div class="hud-meta-pills">
            <div class="hud-loc-badge hud-glass">📍 郭沫若广场</div>
            <div class="hud-cam-pill hud-glass">第一人称 [V]</div>
          </div>
          <div class="hud-hp-card hud-glass">
            <div class="hud-hp-header">
              <span class="hud-hp-label">生命值 VITALITY</span>
              <div><span class="hud-hp-num">100</span><span class="hud-hp-max">/ 100</span></div>
            </div>
            <div class="hud-hp-track">
              <div class="hud-hp-drain"></div>
              <div class="hud-hp-fill"></div>
            </div>
          </div>
        </div>

        <!-- Bottom-Center Tactical Ability Cards -->
        <div class="hud-bottom-center">
          <div id="hud-card-grapple" class="hud-ability-card hud-glass ready">
            <div class="hud-ab-top">
              <span class="hud-keycap">E</span>
              <span class="hud-ab-title">抓钩 <small style="color:#7dd3fc;font-weight:600;">GRAPPLE</small></span>
            </div>
            <div id="hud-grapple-status" class="hud-ab-status">就绪 READY</div>
            <div class="hud-ab-progress"><div id="hud-grapple-bar" class="hud-ab-progress-fill"></div></div>
          </div>
          <div id="hud-card-bomb" class="hud-ability-card hud-glass ready">
            <div class="hud-ab-top">
              <span class="hud-keycap">Q</span>
              <span class="hud-ab-title">爆破炸弹 <small style="color:#fdba74;font-weight:600;">BOMB</small></span>
              <div id="hud-bomb-charges" class="hud-ab-charges"></div>
            </div>
            <div id="hud-bomb-status" class="hud-ab-status">就绪 READY</div>
            <div class="hud-ab-progress"><div id="hud-bomb-bar" class="hud-ab-progress-fill"></div></div>
          </div>
        </div>

        <!-- Bottom-Right Active Weapon & Ammo -->
        <div class="hud-bottom-right hud-glass">
          <div class="hud-weapon-slots">
            <span id="hud-slot-rifle" class="hud-slot-tag active">[1] 步枪</span>
            <span id="hud-slot-shotgun" class="hud-slot-tag">[2] 霰弹</span>
          </div>
          <div class="hud-weapon-name">QBZ-191 战术步枪</div>
          <div class="hud-ammo-row">
            <span class="hud-ammo-cur">30</span>
            <span class="hud-ammo-sep">/</span>
            <span class="hud-ammo-res">180</span>
          </div>
          <div class="hud-reload-wrap hidden">
            <div class="hud-reload-label">换弹中 RELOADING...</div>
            <div class="hud-reload-track"><div class="hud-reload-fill"></div></div>
          </div>
        </div>
      </div>

      <!-- TAB SCOREBOARD OVERLAY -->
      <div id="hud-scoreboard-overlay" class="hud-scoreboard-overlay hidden">
        <div class="hud-scoreboard-panel hud-glass">
          <div class="hud-sb-title">
            <h3>实时战绩 SCOREBOARD</h3>
            <span style="font-size:12px;color:#94a3b8;">中科大东区 · USTC EAST CAMPUS</span>
          </div>
          <table class="hud-sb-table">
            <thead>
              <tr>
                <th>#</th>
                <th>玩家 PLAYER</th>
                <th>阵营 TEAM</th>
                <th>击杀 KILLS</th>
                <th>碎块砸杀</th>
                <th>阵亡 DEATHS</th>
              </tr>
            </thead>
            <tbody id="hud-sb-body"></tbody>
          </table>
        </div>
      </div>

      <!-- TITLE / MAIN MENU OVERLAY -->
      <div class="hud-menu-overlay">
        <div class="menu-header">
          <div class="menu-eyebrow">USTC EAST CAMPUS · 1:1 STRUCTURAL DESTRUCTION</div>
          <h1 class="menu-title">USTC 校园战境</h1>
          <p class="menu-subtitle">USTC EAST CAMPUS COMBAT — 第一教学楼 · 郭沫若广场 · 物理实验楼</p>
        </div>

        <div class="menu-card hud-glass">
          <div class="menu-field">
            <div class="menu-label"><span>对战模式 MODE</span><span>红专并进 · 理实交融</span></div>
            <div class="menu-pills" data-group="mode">
              <button type="button" class="menu-pill selected" data-value="ffa">单人混战 FFA</button>
              <button type="button" class="menu-pill" data-value="tdm">小队攻防 3v3 TDM</button>
            </div>
          </div>

          <div class="menu-field">
            <div class="menu-label"><span>AI 参战人数 BOT COUNT</span></div>
            <div class="menu-pills" data-group="botCount">
              <button type="button" class="menu-pill" data-value="3">3 Bots</button>
              <button type="button" class="menu-pill" data-value="5">5 Bots</button>
              <button type="button" class="menu-pill selected" data-value="7">7 Bots</button>
            </div>
          </div>

          <div class="menu-field">
            <div class="menu-label"><span>战术难度 DIFFICULTY</span></div>
            <div class="menu-pills" data-group="difficulty">
              <button type="button" class="menu-pill" data-value="normal">普通 Normal</button>
              <button type="button" class="menu-pill selected" data-value="tactical">战术 Tactical</button>
              <button type="button" class="menu-pill" data-value="elite">精英 Elite</button>
            </div>
          </div>

          <div class="menu-field">
            <div class="menu-label"><span>目标击杀 TARGET SCORE</span></div>
            <div class="menu-pills" data-group="scoreLimit">
              <button type="button" class="menu-pill selected" data-value="15">15 击杀</button>
              <button type="button" class="menu-pill" data-value="25">25 击杀</button>
            </div>
          </div>

          <button type="button" class="menu-btn-primary" data-testid="btn-start">开始战斗 DEPLOY</button>
        </div>

        <div class="menu-controls-bar hud-glass">
          <strong>操作指南 CONTROLS:</strong>
          WASD 移动 · Shift 冲刺 · Space 跳跃/抓钩跃顶 · LMB 射击 · RMB 机瞄 · 1/2 切枪 · R 换弹 · E 抓钩飞楼 · Q 爆破炸弹 · V 切换1P/3P视角 · Tab 战绩
        </div>
      </div>

      <!-- PAUSE OVERLAY -->
      <div id="hud-pause-overlay" class="hud-modal-overlay hidden">
        <div class="hud-modal-card hud-glass">
          <div class="modal-title">战术暂停</div>
          <div class="modal-sub">TACTICAL PAUSE · ESC 继续</div>

          <div class="hud-slider-row">
            <div class="hud-slider-head">
              <span>鼠标灵敏度 Sensitivity</span>
              <span id="hud-sens-val">1.00x</span>
            </div>
            <input id="hud-sens-slider" class="hud-slider" type="range" min="0.2" max="2.5" step="0.05" value="1.0" />
          </div>

          <div class="hud-slider-row">
            <div class="hud-slider-head">
              <span>主音量 Master Volume</span>
              <span id="hud-vol-val">80%</span>
            </div>
            <input id="hud-vol-slider" class="hud-slider" type="range" min="0" max="100" step="1" value="80" />
          </div>

          <div class="hud-btn-stack">
            <button type="button" id="hud-btn-resume" class="menu-btn-primary">继续战斗 RESUME</button>
            <button type="button" id="hud-btn-mute" class="hud-btn-secondary">静音切换 MUTE: 关</button>
            <button type="button" id="hud-btn-pause-restart" class="hud-btn-secondary">重新开局 RESTART</button>
            <button type="button" id="hud-btn-pause-menu" class="hud-btn-secondary">返回主菜单 MAIN MENU</button>
          </div>
        </div>
      </div>

      <!-- VICTORY / DEFEAT OVERLAY -->
      <div id="hud-victory-overlay" class="hud-modal-overlay hidden">
        <div class="hud-modal-card hud-victory-card hud-glass">
          <div id="hud-victory-title" class="modal-title">战斗结束</div>
          <div id="hud-victory-sub" class="modal-sub">MATCH SUMMARY · USTC EAST CAMPUS</div>

          <div id="hud-victory-stats" class="victory-stats-grid"></div>

          <table class="hud-sb-table">
            <thead>
              <tr>
                <th>#</th>
                <th>玩家 PLAYER</th>
                <th>阵营 TEAM</th>
                <th>击杀 KILLS</th>
                <th>碎块砸杀</th>
                <th>阵亡 DEATHS</th>
              </tr>
            </thead>
            <tbody id="hud-victory-body"></tbody>
          </table>

          <div class="hud-btn-row">
            <button type="button" id="hud-btn-victory-restart" class="menu-btn-primary" data-testid="btn-restart">再来一局 PLAY AGAIN</button>
            <button type="button" id="hud-btn-victory-menu" class="hud-btn-secondary" data-testid="btn-menu">返回主菜单 MAIN MENU</button>
          </div>
        </div>
      </div>
    `;
  }

  private emitClick(): void {
    this.events?.emit('audio:ui', { kind: 'click' });
  }

  private wireMenuInteractions(): void {
    const groups = this.menuOverlay.querySelectorAll<HTMLElement>('.menu-pills');
    groups.forEach((group) => {
      const key = group.dataset.group;
      const buttons = group.querySelectorAll<HTMLButtonElement>('.menu-pill');
      buttons.forEach((btn) => {
        btn.addEventListener('click', () => {
          this.emitClick();
          buttons.forEach((b) => b.classList.remove('selected'));
          btn.classList.add('selected');
          const val = btn.dataset.value ?? '';

          if (key === 'mode') {
            this.selectedMode = val === 'tdm' ? 'tdm' : 'ffa';
            // Suggest 5 bots (3v3) automatically when switching to 3v3 TDM
            if (this.selectedMode === 'tdm') {
              this.setBotCountSelection(5);
            }
          } else if (key === 'botCount') {
            this.selectedBotCount = Math.max(1, parseInt(val, 10) || 5);
          } else if (key === 'difficulty') {
            const diff: BotDifficulty =
              val === 'normal' || val === 'elite' ? val : 'tactical';
            this.selectedDifficulty = diff;
            this.callbacks.onDifficultyChange?.(diff);
          } else if (key === 'scoreLimit') {
            this.selectedScoreLimit = Math.max(5, parseInt(val, 10) || 15);
          }
        });
      });
    });

    const startBtn = this.q<HTMLButtonElement>('[data-testid="btn-start"]');
    startBtn.addEventListener('click', () => {
      this.emitClick();
      const config: HUDStartOptions = {
        mode: this.selectedMode,
        botCount: this.selectedBotCount,
        scoreLimit: this.selectedScoreLimit,
        timeLimit: DEFAULT_MATCH_CONFIG.timeLimit,
        playerName: DEFAULT_MATCH_CONFIG.playerName,
        playerTeam: this.selectedMode === 'tdm' ? 'blue' : 'ffa',
        difficulty: this.selectedDifficulty,
      };
      this.callbacks.onStartMatch(config);
    });
  }

  private setBotCountSelection(count: number): void {
    this.selectedBotCount = count;
    const group = this.menuOverlay.querySelector<HTMLElement>('.menu-pills[data-group="botCount"]');
    if (!group) return;
    const buttons = group.querySelectorAll<HTMLButtonElement>('.menu-pill');
    buttons.forEach((b) => {
      b.classList.toggle('selected', Number(b.dataset.value) === count);
    });
  }

  private wirePauseInteractions(): void {
    const sensSlider = this.q<HTMLInputElement>('#hud-sens-slider');
    const sensVal = this.q<HTMLSpanElement>('#hud-sens-val');
    sensSlider.addEventListener('input', () => {
      this.sensitivity = parseFloat(sensSlider.value) || 1.0;
      sensVal.textContent = `${this.sensitivity.toFixed(2)}x`;
      this.callbacks.onSensitivityChange?.(this.sensitivity);
    });

    const volSlider = this.q<HTMLInputElement>('#hud-vol-slider');
    const volVal = this.q<HTMLSpanElement>('#hud-vol-val');
    volSlider.addEventListener('input', () => {
      const pct = Math.max(0, Math.min(100, parseInt(volSlider.value, 10) || 0));
      this.volume = pct / 100;
      volVal.textContent = `${pct}%`;
      this.callbacks.onVolumeChange?.(this.volume);
    });

    const muteBtn = this.q<HTMLButtonElement>('#hud-btn-mute');
    muteBtn.addEventListener('click', () => {
      this.muted = !this.muted;
      muteBtn.textContent = `静音切换 MUTE: ${this.muted ? '开' : '关'}`;
      this.callbacks.onMuteToggle?.(this.muted);
    });

    this.q<HTMLButtonElement>('#hud-btn-resume').addEventListener('click', () => {
      this.emitClick();
      this.callbacks.onResume?.();
    });
    this.q<HTMLButtonElement>('#hud-btn-pause-restart').addEventListener('click', () => {
      this.emitClick();
      this.callbacks.onRestart?.();
    });
    this.q<HTMLButtonElement>('#hud-btn-pause-menu').addEventListener('click', () => {
      this.emitClick();
      this.callbacks.onReturnToMenu?.();
    });
  }

  private wireVictoryInteractions(): void {
    this.q<HTMLButtonElement>('#hud-btn-victory-restart').addEventListener('click', () => {
      this.emitClick();
      this.callbacks.onRestart?.();
    });
    this.q<HTMLButtonElement>('#hud-btn-victory-menu').addEventListener('click', () => {
      this.emitClick();
      this.callbacks.onReturnToMenu?.();
    });
  }

  private subscribeOptionalEvents(): void {
    if (!this.events) return;

    this.unsubscribers.push(
      this.events.on('vfx:damageIndicator', ({ sourcePos, amount, source }) => {
        this.triggerDamageIndicator(sourcePos, amount, source);
      }),
      this.events.on('vfx:explosion', ({ position, radius }) => {
        this.triggerExplosionPing(position, radius);
      }),
      this.events.on('audio:bomb', ({ phase }) => {
        if (phase === 'launch') {
          this.setBombInFlight(true);
        } else if (phase === 'explode') {
          this.setBombInFlight(false);
        }
      }),
      this.events.on('combat:debrisDamage', ({ victimId }) => {
        const playerId = this.lastPlayerEntity?.id ?? 'player';
        if (victimId === playerId || victimId === 'player') {
          this.triggerDebrisWarning();
        }
      })
    );
  }

  // ============================================================================
  // PER-SECTION UPDATE HELPERS
  // ============================================================================

  private updateDamageArc(now: number): void {
    if (!this.damageArc) {
      this.damageArcWrapEl.style.opacity = '0';
      return;
    }
    const elapsed = now - this.damageArc.createdAt;
    if (elapsed >= this.damageArc.duration) {
      this.damageArc = null;
      this.damageArcWrapEl.style.opacity = '0';
      return;
    }

    const fade = (1 - elapsed / this.damageArc.duration) * this.damageArc.intensity;
    this.damageArcWrapEl.style.opacity = fade.toFixed(3);

    // Compute relative bearing from player facing direction to damage source
    let angleDeg = 0;
    if (this.lastPlayerEntity) {
      const dx = this.damageArc.sourcePos.x - this.lastPlayerEntity.x;
      const dz = this.damageArc.sourcePos.z - this.lastPlayerEntity.z;
      const yaw = this.lastPlayerEntity.yaw ?? 0;
      // Forward vector in Three.js standard FPS yaw: (-sin(yaw), -cos(yaw))
      const fwdX = -Math.sin(yaw);
      const fwdZ = -Math.cos(yaw);
      const rightX = Math.cos(yaw);
      const rightZ = -Math.sin(yaw);
      const forwardDot = dx * fwdX + dz * fwdZ;
      const rightDot = dx * rightX + dz * rightZ;
      angleDeg = (Math.atan2(rightDot, forwardDot) * 180) / Math.PI;
    }
    this.damageArcWrapEl.style.transform = `rotate(${angleDeg.toFixed(1)}deg)`;
  }

  private updateCrosshairAndHitmarker(state: HUDState): void {
    const { weapon, grapple, hitMarker } = state;

    // Crosshair dynamic expansion from weapon spread (scaled cleanly in pixels)
    const gap = Math.round(6 + Math.min(34, weapon.spread * 420));
    this.chTop.style.bottom = `${gap}px`;
    this.chBottom.style.top = `${gap}px`;
    this.chLeft.style.right = `${gap}px`;
    this.chRight.style.left = `${gap}px`;
    this.crosshairEl.style.opacity = weapon.isAds ? '0.26' : state.alive ? '0.94' : '0';

    // Grapple Lock-On Diamond
    const isPulling = grapple.state === 'pulling' || grapple.state === 'firing';
    const showLock = state.alive && (grapple.inRange || isPulling);
    this.grappleDiamondEl.classList.toggle('locked', showLock && !isPulling);
    this.grappleDiamondEl.classList.toggle('pulling', isPulling);

    if (isPulling) {
      this.grappleDistEl.textContent = '抓钩牵引 · [SPACE] 跃顶';
      this.grappleDistEl.classList.add('visible');
    } else if (state.alive && grapple.inRange && grapple.targetDistance !== null) {
      const suffix = grapple.state === 'cooldown' ? ` (${grapple.cooldownRemaining.toFixed(1)}s)` : ' [E]';
      this.grappleDistEl.textContent = `${Math.round(grapple.targetDistance)}m${suffix}`;
      this.grappleDistEl.classList.add('visible');
    } else {
      this.grappleDistEl.classList.remove('visible');
    }

    // Hitmarker X
    if (hitMarker.active && hitMarker.alpha > 0.01) {
      this.hitmarkerEl.style.opacity = Math.min(1, hitMarker.alpha).toFixed(3);
      const scale = hitMarker.isKill ? 1.18 : hitMarker.isHeadshot ? 1.08 : 0.96;
      this.hitmarkerEl.style.transform = `scale(${scale})`;
      this.hitmarkerEl.classList.toggle('kill', hitMarker.isKill);
      this.hitmarkerEl.classList.toggle('headshot', !hitMarker.isKill && hitMarker.isHeadshot);
      this.hitmarkerEl.classList.toggle('debris', !hitMarker.isKill && hitMarker.isDebris);
    } else {
      this.hitmarkerEl.style.opacity = '0';
    }
  }

  private updateVitalityAndLocation(state: HUDState): void {
    const hpRounded = Math.max(0, Math.ceil(state.hp));
    const maxHpRounded = Math.max(1, Math.round(state.maxHp));

    if (hpRounded !== this.prevHp || maxHpRounded !== this.prevMaxHp) {
      this.prevHp = hpRounded;
      this.prevMaxHp = maxHpRounded;
      const pct = Math.max(0, Math.min(100, (state.hp / maxHpRounded) * 100));
      this.hpNumEl.textContent = String(hpRounded);
      this.hpMaxEl.textContent = `/ ${maxHpRounded}`;
      this.hpFillEl.style.width = `${pct.toFixed(1)}%`;
      this.hpDrainEl.style.width = `${pct.toFixed(1)}%`;
      this.hpFillEl.classList.toggle('critical', pct <= 30);
      this.hpFillEl.classList.toggle('warn', pct > 30 && pct <= 60);
    }

    const loc = state.locationLabel || '郭沫若广场';
    if (loc !== this.prevLocation) {
      this.prevLocation = loc;
      this.locationBadgeEl.textContent = `📍 ${loc}`;
    }

    if (state.cameraMode !== this.prevCameraMode) {
      this.prevCameraMode = state.cameraMode;
      this.cameraPillEl.textContent =
        state.cameraMode === 'fps' ? '第一人称 [V]' : '第三人称 [V]';
    }
  }

  private updateAbilities(state: HUDState, now: number): void {
    // 1. Grapple Card
    const g = state.grapple;
    const gActive = g.state === 'firing' || g.state === 'pulling';
    const gCool = g.state === 'cooldown' && g.cooldownRemaining > 0.05;
    const gReady = !gActive && !gCool;

    this.grappleCardEl.classList.toggle('ready', gReady);
    this.grappleCardEl.classList.toggle('active', gActive);
    this.grappleCardEl.classList.toggle('cooling', gCool);

    if (gActive) {
      this.grappleStatusEl.textContent = '已锚定 ATTACHED';
      this.grappleBarEl.style.width = '100%';
    } else if (gCool) {
      const pct = g.cooldownTotal > 0 ? Math.max(0, 1 - g.cooldownRemaining / g.cooldownTotal) * 100 : 0;
      this.grappleStatusEl.textContent = `冷却 ${g.cooldownRemaining.toFixed(1)}s`;
      this.grappleBarEl.style.width = `${pct.toFixed(1)}%`;
    } else {
      this.grappleStatusEl.textContent = g.inRange && g.targetDistance !== null
        ? `可锚定 ${Math.round(g.targetDistance)}m`
        : '就绪 READY';
      this.grappleBarEl.style.width = '100%';
    }

    // 2. Demolition Bomb Card
    const b = state.bomb;
    const inFlight = now < this.bombInFlightUntil;
    const bCool = !inFlight && !b.ready && b.cooldownRemaining > 0.05;

    this.bombCardEl.classList.toggle('flight', inFlight);
    this.bombCardEl.classList.toggle('ready', !inFlight && b.ready);
    this.bombCardEl.classList.toggle('cooling', bCool);

    // Charge pips
    const maxPips = Math.max(1, Math.min(4, b.maxCharges));
    if (this.bombChargesEl.childElementCount !== maxPips) {
      this.bombChargesEl.innerHTML = '';
      for (let i = 0; i < maxPips; i++) {
        const pip = document.createElement('span');
        pip.className = 'hud-charge-pip';
        this.bombChargesEl.appendChild(pip);
      }
    }
    for (let i = 0; i < maxPips; i++) {
      const pip = this.bombChargesEl.children[i] as HTMLElement;
      pip.classList.toggle('filled', i < b.charges);
    }

    if (inFlight) {
      this.bombStatusEl.textContent = '飞行中 [Q引爆]';
      this.bombBarEl.style.width = '100%';
    } else if (b.charges > 0 && b.ready) {
      const regenNote =
        b.charges < b.maxCharges && b.cooldownRemaining > 0.1
          ? ` (+1: ${b.cooldownRemaining.toFixed(1)}s)`
          : '';
      this.bombStatusEl.textContent = `就绪 READY${regenNote}`;
      const pct =
        b.charges < b.maxCharges && b.cooldownTotal > 0
          ? Math.max(0, 1 - b.cooldownRemaining / b.cooldownTotal) * 100
          : 100;
      this.bombBarEl.style.width = `${pct.toFixed(1)}%`;
    } else {
      const pct = b.cooldownTotal > 0 ? Math.max(0, 1 - b.cooldownRemaining / b.cooldownTotal) * 100 : 0;
      this.bombStatusEl.textContent = `充能 ${b.cooldownRemaining.toFixed(1)}s`;
      this.bombBarEl.style.width = `${pct.toFixed(1)}%`;
    }
  }

  private updateWeapon(state: HUDState): void {
    const w = state.weapon;
    if (w.id !== this.prevWeaponId) {
      this.prevWeaponId = w.id;
      this.slotRifleEl.classList.toggle('active', w.id === 'rifle');
      this.slotShotgunEl.classList.toggle('active', w.id === 'shotgun');
    }
    if (w.name !== this.prevWeaponName) {
      this.prevWeaponName = w.name;
      this.weaponNameEl.textContent = w.name;
    }
    if (w.ammo !== this.prevAmmo) {
      this.prevAmmo = w.ammo;
      this.ammoCurEl.textContent = String(w.ammo);
      this.ammoCurEl.classList.toggle('low', w.ammo <= Math.max(2, Math.floor(w.magSize * 0.25)));
    }
    if (w.reserve !== this.prevReserve) {
      this.prevReserve = w.reserve;
      this.ammoResEl.textContent = String(w.reserve);
    }
    if (w.reloading !== this.prevReloading) {
      this.prevReloading = w.reloading;
      this.reloadWrapEl.classList.toggle('hidden', !w.reloading);
    }
    if (w.reloading) {
      const pct = Math.max(0, Math.min(100, w.reloadProgress * 100));
      this.reloadFillEl.style.width = `${pct.toFixed(1)}%`;
    }
  }

  private updateMatchAndKillFeed(state: HUDState): void {
    // Score bar
    let scoreHtml: string;
    if (state.mode === 'tdm') {
      scoreHtml =
        `<span style="color:#7dd3fc;">蓝队</span> <span class="hud-score-blue">${state.teamScores.blue}</span>` +
        `<span class="hud-score-sep">VS</span>` +
        `<span class="hud-score-red">${state.teamScores.red}</span> <span style="color:#fca5a5;">红队</span>` +
        `<span class="hud-score-sep">/${state.scoreLimit}</span>`;
    } else {
      const sorted = [...state.scoreboard].sort((a, b) => b.kills - a.kills || a.deaths - b.deaths);
      const rankIdx = sorted.findIndex((r) => r.isPlayer);
      const rankStr = rankIdx >= 0 ? `#${rankIdx + 1}` : '#1';
      scoreHtml =
        `<span style="color:#cbd5e1;">击杀</span> <span class="hud-score-ffa">${state.kills}</span>` +
        `<span class="hud-score-sep">/${state.scoreLimit}</span>` +
        `<span class="hud-score-sep">·</span>` +
        `<span style="color:#7dd3fc;">${rankStr}</span>`;
    }
    if (scoreHtml !== this.prevMatchText) {
      this.prevMatchText = scoreHtml;
      this.matchScoreEl.innerHTML = scoreHtml;
    }

    const timerText = formatTimer(state.timeRemaining);
    if (timerText !== this.prevTimerText) {
      this.prevTimerText = timerText;
      this.timerEl.textContent = timerText;
    }

    const fpsRounded = Math.round(state.fps);
    if (fpsRounded !== this.prevFps) {
      this.prevFps = fpsRounded;
      this.fpsEl.textContent = `${fpsRounded} FPS`;
    }

    // Kill Feed (latest 5 entries)
    const items = state.killFeed.slice(-5);
    const sig = items.map((k) => k.id).join('|');
    if (sig !== this.prevKillFeedSig) {
      this.prevKillFeedSig = sig;
      this.renderKillFeed(items);
    }
  }

  private renderKillFeed(items: KillFeedItem[]): void {
    this.killFeedEl.innerHTML = items
      .map((item) => {
        const extraCls =
          item.source === 'debris'
            ? ' kf-debris-row'
            : item.source === 'bomb'
              ? ' kf-bomb-row'
              : '';
        return (
          `<div class="kf-row${extraCls}">` +
          `<span style="color:${teamColor(item.killerTeam)}">${escapeHtml(item.killerName)}</span>` +
          `${sourceBadgeHtml(item.source, item.isHeadshot)}` +
          `<span style="color:${teamColor(item.victimTeam)}">${escapeHtml(item.victimName)}</span>` +
          `</div>`
        );
      })
      .join('');
  }

  private updateScoreboardTable(
    rows: ScoreRow[],
    tbody: HTMLTableSectionElement,
    showMvp: boolean
  ): void {
    const sorted = [...rows].sort(
      (a, b) => b.kills - a.kills || b.score - a.score || a.deaths - b.deaths
    );
    const sig = sorted
      .map((r) => `${r.id}:${r.kills}:${r.deaths}:${r.debrisKills}:${r.alive ? 1 : 0}`)
      .join('|');
    if (!showMvp && sig === this.prevScoreboardSig) return;
    if (!showMvp) this.prevScoreboardSig = sig;

    tbody.innerHTML = sorted
      .map((row, idx) => {
        const cls = [row.isPlayer ? 'is-player' : '', !row.alive && !showMvp ? 'is-dead' : '']
          .filter(Boolean)
          .join(' ');
        const mvp = showMvp && idx === 0 ? '<span class="mvp-badge">👑 MVP</span>' : '';
        const tCol = teamColor(row.team);
        return (
          `<tr class="${cls}">` +
          `<td>${idx + 1}</td>` +
          `<td>${escapeHtml(row.name)}${row.isPlayer ? ' (你)' : ''}${mvp}</td>` +
          `<td><span class="sb-team-badge" style="background:${tCol}22;color:${tCol};border:1px solid ${tCol}66;">${teamLabel(row.team)}</span></td>` +
          `<td style="font-weight:800;color:#ffffff;">${row.kills}</td>` +
          `<td style="color:#fbbf24;">${row.debrisKills > 0 ? `🧱 ${row.debrisKills}` : '0'}</td>` +
          `<td style="color:#94a3b8;">${row.deaths}</td>` +
          `</tr>`
        );
      })
      .join('');
  }

  private updateVictoryScreen(state: HUDState): void {
    const sig = `${state.winnerLabel ?? ''}|${state.kills}|${state.deaths}|${state.destroyedPieces}|${state.scoreboard.length}`;
    if (sig === this.prevVictorySig) return;
    this.prevVictorySig = sig;

    const sorted = [...state.scoreboard].sort(
      (a, b) => b.kills - a.kills || b.score - a.score || a.deaths - b.deaths
    );
    const playerRow = sorted.find((r) => r.isPlayer);
    const playerWon =
      state.mode === 'tdm'
        ? state.teamScores.blue >= state.teamScores.red
        : sorted[0]?.isPlayer === true;

    this.victoryTitleEl.textContent = playerWon ? '战斗胜利 VICTORY' : '对局结束 MATCH COMPLETE';
    this.victoryTitleEl.style.color = playerWon ? '#38bdf8' : '#fbbf24';
    this.victorySubEl.textContent =
      state.winnerLabel ||
      (state.mode === 'tdm'
        ? `蓝队 ${state.teamScores.blue} : ${state.teamScores.red} 红队`
        : `MVP: ${sorted[0]?.name ?? '未知'}`);

    const kd =
      state.deaths > 0 ? (state.kills / state.deaths).toFixed(2) : `${state.kills}.00`;
    const debrisKills = playerRow?.debrisKills ?? 0;

    this.victoryStatsEl.innerHTML =
      `<div class="victory-stat-box"><div class="victory-stat-val">${state.kills}</div><div class="victory-stat-lbl">击杀 KILLS</div></div>` +
      `<div class="victory-stat-box"><div class="victory-stat-val">${kd}</div><div class="victory-stat-lbl">K/D 战损比</div></div>` +
      `<div class="victory-stat-box"><div class="victory-stat-val" style="color:#fbbf24;">${debrisKills}</div><div class="victory-stat-lbl">🧱 碎块砸杀</div></div>` +
      `<div class="victory-stat-box"><div class="victory-stat-val" style="color:#f87171;">${state.destroyedPieces}</div><div class="victory-stat-lbl">🏗 破坏建筑件</div></div>`;

    this.updateScoreboardTable(state.scoreboard, this.victoryBodyEl, true);
  }

  // ============================================================================
  // CAMPUS TACTICAL RADAR MINIMAP (CANVAS 2D)
  // ============================================================================

  private drawMinimap(state: HUDState, now: number): void {
    const ctx = this.minimapCtx;
    if (!ctx) return;

    const size = this.minimapCanvas.width;
    const half = size * 0.5;
    const radarRange = 64; // World meters covered from center to edge
    const scale = (half - 6) / radarRange;

    const playerEnt = state.minimapEntities?.find((e) => e.isPlayer) ?? this.lastPlayerEntity;
    const centerX = playerEnt ? playerEnt.x * 0.45 : 0;
    const centerZ = playerEnt ? playerEnt.z * 0.45 : 0;

    ctx.clearRect(0, 0, size, size);
    ctx.save();

    // Circular clip
    ctx.beginPath();
    ctx.arc(half, half, half - 1, 0, Math.PI * 2);
    ctx.clip();

    // Dark tactical radar backdrop
    ctx.fillStyle = '#071121';
    ctx.fillRect(0, 0, size, size);

    // Subtle concentric range circles & crosshair grid
    ctx.strokeStyle = 'rgba(56, 189, 248, 0.14)';
    ctx.lineWidth = 1;
    for (const r of [24, 48]) {
      ctx.beginPath();
      ctx.arc(half, half, r * scale, 0, Math.PI * 2);
      ctx.stroke();
    }
    ctx.beginPath();
    ctx.moveTo(half, 0);
    ctx.lineTo(half, size);
    ctx.moveTo(0, half);
    ctx.lineTo(size, half);
    ctx.stroke();

    const toX = (wx: number) => half + (wx - centerX) * scale;
    const toY = (wz: number) => half + (wz - centerZ) * scale;

    // USTC East Campus schematic landmarks
    for (const lm of this.landmarks) {
      const rx = toX(lm.x - lm.w * 0.5);
      const ry = toY(lm.z - lm.d * 0.5);
      const rw = lm.w * scale;
      const rd = lm.d * scale;

      if (lm.kind === 'road') {
        ctx.fillStyle = 'rgba(148, 163, 184, 0.18)';
        ctx.fillRect(rx, ry, rw, rd);
      } else if (lm.kind === 'plaza') {
        ctx.fillStyle = 'rgba(203, 213, 225, 0.1)';
        ctx.strokeStyle = 'rgba(148, 163, 184, 0.28)';
        ctx.lineWidth = 1;
        ctx.fillRect(rx, ry, rw, rd);
        ctx.strokeRect(rx, ry, rw, rd);
      } else {
        ctx.fillStyle = 'rgba(0, 76, 151, 0.38)';
        ctx.strokeStyle = lm.accent ?? 'rgba(56, 189, 248, 0.65)';
        ctx.lineWidth = 1.4;
        ctx.fillRect(rx, ry, rw, rd);
        ctx.strokeRect(rx, ry, rw, rd);
      }

      if (lm.kind === 'building') {
        ctx.fillStyle = 'rgba(224, 242, 254, 0.78)';
        ctx.font = 'bold 9px sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText(lm.label.slice(0, 4), rx + rw * 0.5, ry + rd * 0.5);
      }
    }

    // Active explosion radar rings
    for (let i = this.radarPings.length - 1; i >= 0; i--) {
      const p = this.radarPings[i];
      const elapsed = now - p.createdAt;
      if (elapsed >= p.duration) {
        this.radarPings.splice(i, 1);
        continue;
      }
      const t = elapsed / p.duration;
      const px = toX(p.x);
      const py = toY(p.z);
      const pr = Math.max(4, (p.radius * (0.5 + t * 1.4)) * scale);
      ctx.strokeStyle = `rgba(251, 146, 60, ${(1 - t).toFixed(2)})`;
      ctx.fillStyle = `rgba(239, 68, 68, ${((1 - t) * 0.32).toFixed(2)})`;
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.arc(px, py, pr, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
    }

    // Allies & Enemies
    const playerTeam = playerEnt?.team ?? (state.mode === 'tdm' ? 'blue' : 'ffa');
    if (state.minimapEntities) {
      for (const ent of state.minimapEntities) {
        if (!ent.alive || ent.isPlayer) continue;
        const ex = toX(ent.x);
        const ey = toY(ent.z);
        const isAlly = state.mode === 'tdm' && ent.team === playerTeam;
        ctx.fillStyle = isAlly ? '#38bdf8' : '#ef4444';
        ctx.strokeStyle = '#040914';
        ctx.lineWidth = 1.2;

        // Triangle marker if elevated on upper floor/roof, dot on ground
        const elevDiff = playerEnt ? ent.y - playerEnt.y : 0;
        if (Math.abs(elevDiff) > 2.6) {
          const dir = elevDiff > 0 ? -1 : 1;
          ctx.beginPath();
          ctx.moveTo(ex, ey + dir * 4.5);
          ctx.lineTo(ex - 4, ey - dir * 3.5);
          ctx.lineTo(ex + 4, ey - dir * 3.5);
          ctx.closePath();
          ctx.fill();
          ctx.stroke();
        } else {
          ctx.beginPath();
          ctx.arc(ex, ey, 3.6, 0, Math.PI * 2);
          ctx.fill();
          ctx.stroke();
        }
      }
    }

    // Player directional arrow + vision cone
    if (playerEnt) {
      const px = toX(playerEnt.x);
      const py = toY(playerEnt.z);
      const yaw = playerEnt.yaw ?? 0;
      // Forward vector (-sin(yaw), -cos(yaw)) maps in canvas (+X right, +Y down = +Z south)
      const heading = Math.atan2(-Math.cos(yaw), -Math.sin(yaw));

      ctx.save();
      ctx.translate(px, py);
      ctx.rotate(heading);

      // Soft vision cone
      const cone = ctx.createRadialGradient(0, 0, 2, 0, 0, 28);
      cone.addColorStop(0, 'rgba(56, 189, 248, 0.35)');
      cone.addColorStop(1, 'rgba(56, 189, 248, 0)');
      ctx.fillStyle = cone;
      ctx.beginPath();
      ctx.moveTo(0, 0);
      ctx.arc(0, 0, 28, -0.52, 0.52);
      ctx.closePath();
      ctx.fill();

      // Player arrow pointing along +X in rotated frame
      ctx.fillStyle = '#ffffff';
      ctx.strokeStyle = '#004C97';
      ctx.lineWidth = 1.5;
      ctx.beginPath();
      ctx.moveTo(6.5, 0);
      ctx.lineTo(-4.5, -4.2);
      ctx.lineTo(-2.2, 0);
      ctx.lineTo(-4.5, 4.2);
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
      ctx.restore();
    }

    ctx.restore();
  }
}
