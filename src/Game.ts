import * as THREE from 'three';
import {
  DEFAULT_MATCH_CONFIG,
  FIXED_TIMESTEP,
} from './core/constants';
import { Engine } from './core/Engine';
import { EventBus } from './core/events';
import { PhysicsWorld } from './core/PhysicsWorld';
import { TextureFactory } from './core/TextureFactory';
import type {
  CameraMode,
  DamageableEntity,
  GamePhase,
  HitMarkerState,
  HUDState,
  KillFeedItem,
  MatchConfig,
  MinimapEntity,
  ScoreRow,
  SpawnPoint,
  TeamId,
  Vec3,
  WeaponId,
} from './core/types';
import {
  CampusBuilder,
  DEFAULT_CAMPUS_TREES,
  FIRST_TEACH_BOUNDS,
  PHYSICS_LAB_BOUNDS,
  type ExtendedCampusWorld,
} from './world';
import {
  GrappleSystem,
  PlayerController,
  SkillSystem,
  WeaponSystem,
} from './player';
import { BotManager } from './ai';
import {
  AudioSystem,
  HUD,
  VFXSystem,
  type BotDifficulty,
  type HUDStartOptions,
  type MinimapLandmark,
} from './effects';

export interface GameOptions {
  canvas: HTMLCanvasElement;
  hudRoot: HTMLElement;
  onStatus?: (message: string) => void;
}

const BASE_MOUSE_SENSITIVITY = 0.0022;
const KILLFEED_MAX_ITEMS = 6;
const KILLFEED_LIFETIME_MS = 7000;
const HITMARKER_DURATION = 0.34;

/**
 * Top-level game orchestrator for USTC Campus Combat (中科大东区校园战境).
 * Integrates:
 * - Core Engine, Rapier3D PhysicsWorld, procedural TextureFactory, EventBus
 * - USTC East Campus World (第一教学楼, 物理实验楼, 郭沫若广场, 樱花大道, structural destruction & trees)
 * - Player FPS/TPS Controller, Dual Weapons, Grappling Hook & Demolition Bomb Skills
 * - Multi-Story Tactical AI Bot Squads
 * - Pooled Realistic VFX, Spatial Procedural Web Audio & Tactical HUD
 */
export class Game {
  readonly events: EventBus;
  readonly engine: Engine;
  readonly physics: PhysicsWorld;
  readonly textures: TextureFactory;
  readonly hudRoot: HTMLElement;

  private world!: ExtendedCampusWorld;
  private vfx!: VFXSystem;
  private audio!: AudioSystem;
  private player!: PlayerController;
  private weapon!: WeaponSystem;
  private grapple!: GrappleSystem;
  private skillSystem!: SkillSystem;
  private botManager!: BotManager;
  private hud!: HUD;

  private phase: GamePhase = 'menu';
  private matchConfig: MatchConfig = { ...DEFAULT_MATCH_CONFIG };
  private difficulty: BotDifficulty = 'tactical';
  private hasPlayedMatch = false;

  // Match scoreboard & timer state
  private playerKills = 0;
  private playerDeaths = 0;
  private playerDebrisKills = 0;
  private teamScores = { blue: 0, red: 0 };
  private timeRemaining = DEFAULT_MATCH_CONFIG.timeLimit;
  private winnerLabel: string | undefined = undefined;
  private killFeed: KillFeedItem[] = [];
  private killFeedSeq = 0;

  // Transient hitmarker HUD state
  private readonly hitMarker: HitMarkerState = {
    active: false,
    isKill: false,
    isHeadshot: false,
    isDebris: false,
    alpha: 0,
  };
  private hitMarkerTimer = 0;

  // Menu orbit showcase state (starts on scenic SW plaza overlook facing 第一教学楼 & 樱花大道)
  private orbitAngle = -0.55;
  private wasPointerLocked = false;
  private suppressPointerLockPause = false;

  // Scratch vectors
  private readonly tmpCamForward = new THREE.Vector3();

  // Bound DOM & Event listeners for clean dispose
  private readonly unsubscribers: Array<() => void> = [];
  private readonly boundCanvasClick: () => void;
  private readonly boundKeyDown: (e: KeyboardEvent) => void;
  private readonly boundPointerLockChange: () => void;
  private disposed = false;

  constructor(private readonly options: GameOptions) {
    this.hudRoot = options.hudRoot;
    this.events = new EventBus();
    this.engine = new Engine(options.canvas);
    this.physics = new PhysicsWorld();
    this.textures = new TextureFactory();

    this.boundCanvasClick = this.handleCanvasClick.bind(this);
    this.boundKeyDown = this.handleGlobalKeyDown.bind(this);
    this.boundPointerLockChange = this.handlePointerLockChange.bind(this);
  }

  async init(): Promise<void> {
    this.options.onStatus?.('正在初始化 Rapier3D 物理引擎...');
    await this.physics.init();

    this.options.onStatus?.('正在构建中科大东区：第一教学楼 · 郭沫若广场 · 物理实验楼...');
    const campusBuilder = new CampusBuilder(
      this.physics,
      this.events,
      this.textures,
      (entityId) => this.findEntityById(entityId)
    );
    this.world = campusBuilder.build();
    this.engine.scene.add(this.world.group);

    this.options.onStatus?.('正在初始化特效、空间音效与战术战斗系统...');
    this.vfx = new VFXSystem(this.engine.scene, this.events);
    this.audio = new AudioSystem(this.events);

    const initialSpawn = this.pickPlayerSpawn('ffa');
    this.player = new PlayerController({
      physics: this.physics,
      scene: this.engine.scene,
      camera: this.engine.camera,
      events: this.events,
      domElement: this.options.canvas,
      id: 'player',
      name: this.matchConfig.playerName,
      team: 'ffa',
      initialSpawn,
      getSpawnPoint: () => this.pickPlayerSpawn(this.player.team),
      getEntities: () => this.getAllEntities(),
      mouseSensitivity: BASE_MOUSE_SENSITIVITY,
      initialCameraMode: 'fps',
      autoRespawn: true,
    });

    this.weapon = new WeaponSystem({
      player: this.player,
      physics: this.physics,
      camera: this.engine.camera,
      scene: this.engine.scene,
      events: this.events,
      destructionSystem: this.world.destructionSystem,
      treeSystem: this.world.treeSystem,
      getEntities: () => this.getAllEntities(),
    });

    this.grapple = new GrappleSystem({
      player: this.player,
      physics: this.physics,
      camera: this.engine.camera,
      scene: this.engine.scene,
      events: this.events,
    });

    this.skillSystem = new SkillSystem({
      player: this.player,
      physics: this.physics,
      camera: this.engine.camera,
      scene: this.engine.scene,
      events: this.events,
      destructionSystem: this.world.destructionSystem,
      treeSystem: this.world.treeSystem,
      getEntities: () => this.getAllEntities(),
    });

    this.botManager = new BotManager({
      scene: this.engine.scene,
      physics: this.physics,
      events: this.events,
      navNodes: this.world.navNodes,
      spawnPoints: this.world.spawnPoints,
      destructionSystem: this.world.destructionSystem,
      treeSystem: this.world.treeSystem,
      getEntities: () => this.getAllEntities(),
      launchBomb: (origin, velocity, ownerId, ownerName, team) =>
        this.skillSystem.spawnBomb(origin, velocity, ownerId, ownerName, team),
      difficulty: this.difficulty,
    });

    // Connect entity lookup for kinetic falling-debris / tree crush damage across player & bots
    this.world.setEntityLookup((entityId) => this.findEntityById(entityId));

    // Tactical HUD & Campus Minimap Landmarks
    this.hud = new HUD(
      this.hudRoot,
      {
        onStartMatch: (opts) => this.startMatch(opts),
        onResume: () => this.resumeMatch(),
        onRestart: () => this.restartMatch(),
        onReturnToMenu: () => this.returnToMenu(),
        onSensitivityChange: (mult) => {
          this.player.setMouseSensitivity(BASE_MOUSE_SENSITIVITY * mult);
        },
        onVolumeChange: (vol) => {
          this.audio.setVolume(vol);
        },
        onMuteToggle: (muted) => {
          this.audio.setMuted(muted);
        },
        onDifficultyChange: (diff) => {
          this.difficulty = diff;
          this.botManager.setDifficulty(diff);
        },
      },
      this.events
    );
    this.hud.setMinimapLandmarks(this.buildCampusMinimapLandmarks());

    this.wireEventBusListeners();
    this.wireDomListeners();

    // Start in clean cinematic Title Menu orbit
    this.setSubsystemInputsEnabled(false);
    this.setMenuVisualVisibility(true);
    this.updateMenuOrbitCamera(0);
    this.hud.update(this.buildHUDState());

    // Wire fixed-timestep and frame rendering loops
    this.engine.setFixedUpdateCallback((fixedDt) => this.fixedUpdate(fixedDt));
    this.engine.setFrameUpdateCallback((dt) => this.frameUpdate(dt));

    this.registerDebugHandle();
    this.engine.start();
  }

  // ==========================================================================
  // MINIMAP LANDMARKS & EVENT / DOM WIRING
  // ==========================================================================

  private buildCampusMinimapLandmarks(): MinimapLandmark[] {
    const ftW = FIRST_TEACH_BOUNDS.maxX - FIRST_TEACH_BOUNDS.minX;
    const ftD = FIRST_TEACH_BOUNDS.maxZ - FIRST_TEACH_BOUNDS.minZ;
    const ftX = (FIRST_TEACH_BOUNDS.minX + FIRST_TEACH_BOUNDS.maxX) * 0.5;
    const ftZ = (FIRST_TEACH_BOUNDS.minZ + FIRST_TEACH_BOUNDS.maxZ) * 0.5;

    const plW = PHYSICS_LAB_BOUNDS.maxX - PHYSICS_LAB_BOUNDS.minX;
    const plD = PHYSICS_LAB_BOUNDS.maxZ - PHYSICS_LAB_BOUNDS.minZ;
    const plX = (PHYSICS_LAB_BOUNDS.minX + PHYSICS_LAB_BOUNDS.maxX) * 0.5;
    const plZ = (PHYSICS_LAB_BOUNDS.minZ + PHYSICS_LAB_BOUNDS.maxZ) * 0.5;

    return [
      { label: '樱花大道', x: -27, z: 0, w: 9, d: 88, kind: 'road' },
      { label: '东区大道', x: 32, z: 0, w: 32, d: 8, kind: 'road' },
      { label: '郭沫若广场', x: 0, z: 0, w: 36, d: 29, kind: 'plaza' },
      { label: '第一教学楼', x: ftX, z: ftZ, w: ftW, d: ftD, kind: 'building', accent: '#c96b53' },
      { label: '物理实验楼', x: plX, z: plZ, w: plW, d: plD, kind: 'building', accent: '#38bdf8' },
      { label: '单车棚', x: 31, z: -19, w: 13, d: 10, kind: 'building', accent: '#94a3b8' },
      { label: '东区校门', x: 47, z: 0, w: 4, d: 18, kind: 'building', accent: '#fbbf24' },
    ];
  }

  private wireEventBusListeners(): void {
    this.unsubscribers.push(
      this.events.on('vfx:screenShake', ({ intensity, duration }) => {
        this.engine.addScreenShake(intensity, duration);
      }),
      this.events.on('vfx:hitMarker', ({ isKill, isHeadshot, isDebris }) => {
        this.hitMarker.active = true;
        this.hitMarker.isKill = isKill;
        this.hitMarker.isHeadshot = isHeadshot;
        this.hitMarker.isDebris = Boolean(isDebris);
        this.hitMarker.alpha = 1.0;
        this.hitMarkerTimer = HITMARKER_DURATION;
      }),
      this.events.on('combat:kill', (payload) => {
        if (this.phase !== 'playing') return;

        // Track player K/D/debris kills
        if (payload.victimId === this.player.id) {
          this.playerDeaths++;
        }
        if (payload.attackerId === this.player.id && payload.victimId !== this.player.id) {
          this.playerKills++;
          if (payload.source === 'debris') {
            this.playerDebrisKills++;
          }
          if (payload.source === 'debris') {
            this.events.emit('vfx:hitMarker', {
              isKill: true,
              isHeadshot: false,
              isDebris: true,
            });
            this.events.emit('audio:ui', { kind: 'kill' });
          }
        }

        // Track TDM team scores
        if (
          this.matchConfig.mode === 'tdm' &&
          payload.attackerId &&
          payload.attackerId !== payload.victimId
        ) {
          if (payload.attackerTeam === 'blue') {
            this.teamScores.blue++;
          } else if (payload.attackerTeam === 'red') {
            this.teamScores.red++;
          }
        }

        // Append kill feed entry
        this.killFeed.push({
          id: `kf_${++this.killFeedSeq}`,
          killerName: payload.attackerName || '环境',
          killerTeam: payload.attackerTeam,
          victimName: payload.victimName,
          victimTeam: payload.victimTeam,
          source: payload.source,
          isHeadshot: payload.isHeadshot,
          timestamp: performance.now(),
        });
        while (this.killFeed.length > KILLFEED_MAX_ITEMS) {
          this.killFeed.shift();
        }

        this.checkVictoryCondition();
      })
    );
  }

  private wireDomListeners(): void {
    this.options.canvas.addEventListener('click', this.boundCanvasClick);
    window.addEventListener('keydown', this.boundKeyDown);
    document.addEventListener('pointerlockchange', this.boundPointerLockChange);
  }

  private handleCanvasClick(): void {
    this.audio.unlock();
    if (this.phase === 'playing' && !this.player.isPointerLocked()) {
      this.player.requestPointerLock();
    }
  }

  private handleGlobalKeyDown(e: KeyboardEvent): void {
    if (e.code !== 'Escape' || e.repeat) return;

    if (this.phase === 'playing' && !this.player.isPointerLocked()) {
      this.pauseMatch();
    } else if (this.phase === 'paused') {
      this.resumeMatch();
    }
  }

  private handlePointerLockChange(): void {
    const locked = document.pointerLockElement !== null;
    if (this.wasPointerLocked && !locked && this.phase === 'playing' && !this.suppressPointerLockPause) {
      this.pauseMatch();
    }
    this.wasPointerLocked = locked;
  }

  // ==========================================================================
  // MATCH LIFECYCLE (MENU / START / PAUSE / RESUME / RESTART / VICTORY)
  // ==========================================================================

  startMatch(options?: Partial<HUDStartOptions>): void {
    this.audio.unlock();

    const mode = options?.mode ?? this.matchConfig.mode;
    const botCount = options?.botCount ?? this.matchConfig.botCount;
    const scoreLimit = options?.scoreLimit ?? this.matchConfig.scoreLimit;
    const timeLimit = options?.timeLimit ?? this.matchConfig.timeLimit;
    const playerName = options?.playerName ?? this.matchConfig.playerName;
    const playerTeam: TeamId = mode === 'tdm' ? (options?.playerTeam ?? 'blue') : 'ffa';

    if (options?.difficulty) {
      this.difficulty = options.difficulty;
    }

    this.matchConfig = {
      mode,
      botCount,
      scoreLimit,
      timeLimit,
      playerName,
      playerTeam,
    };

    // Reset scoreboard & match counters
    this.playerKills = 0;
    this.playerDeaths = 0;
    this.playerDebrisKills = 0;
    this.teamScores = { blue: 0, red: 0 };
    this.timeRemaining = this.matchConfig.timeLimit;
    this.winnerLabel = undefined;
    this.killFeed = [];
    this.hitMarker.active = false;
    this.hitMarker.alpha = 0;
    this.hitMarkerTimer = 0;

    // Rebuild campus destructibles & trees when restarting a prior match
    if (this.hasPlayedMatch) {
      this.world.reset();
      this.world.setEntityLookup((entityId) => this.findEntityById(entityId));
    }
    this.hasPlayedMatch = true;

    // Reset VFX, player, weapons, grapple, skills & AI bot squad
    this.vfx.reset();

    const startSpawn = this.pickOpeningPlayerSpawn(playerTeam);
    this.player.reset(startSpawn, playerTeam, this.matchConfig.playerName);
    this.weapon.reset();
    this.grapple.reset();
    this.skillSystem.reset();

    this.botManager.setWorldData(
      this.world.navNodes,
      this.world.spawnPoints,
      this.world.destructionSystem,
      this.world.treeSystem
    );
    this.botManager.reset({
      ...this.matchConfig,
      difficulty: this.difficulty,
    });

    this.events.emit('game:matchConfig', { config: { ...this.matchConfig } });
    this.setMenuVisualVisibility(false);
    this.setPhase('playing');
    this.setSubsystemInputsEnabled(true);

    // Sync initial active camera & viewmodel immediately
    this.player.update(0);
    this.engine.camera.updateMatrixWorld(true);
    this.weapon.update(0);
    this.grapple.update(0);
    this.hud.update(this.buildHUDState());

    this.player.requestPointerLock();
  }

  restartMatch(): void {
    this.startMatch({
      ...this.matchConfig,
      difficulty: this.difficulty,
    });
  }

  pauseMatch(): void {
    if (this.phase !== 'playing') return;
    this.setSubsystemInputsEnabled(false);
    this.setPhase('paused');
    this.suppressPointerLockPause = true;
    this.player.exitPointerLock();
    this.suppressPointerLockPause = false;
    this.hud.update(this.buildHUDState());
  }

  resumeMatch(): void {
    if (this.phase !== 'paused') return;
    this.audio.unlock();
    this.setPhase('playing');
    this.setSubsystemInputsEnabled(true);
    this.player.requestPointerLock();
    this.hud.update(this.buildHUDState());
  }

  returnToMenu(): void {
    this.setSubsystemInputsEnabled(false);
    this.setPhase('menu');
    this.suppressPointerLockPause = true;
    this.player.exitPointerLock();
    this.suppressPointerLockPause = false;
    this.setMenuVisualVisibility(true);
    this.updateMenuOrbitCamera(0);
    this.hud.update(this.buildHUDState());
  }

  private setPhase(next: GamePhase): void {
    if (this.phase === next) return;
    const prev = this.phase;
    this.phase = next;
    if (window.__USTC_GAME__) {
      window.__USTC_GAME__.phase = next;
    }
    this.events.emit('game:phaseChange', { from: prev, to: next });
  }

  private setSubsystemInputsEnabled(enabled: boolean): void {
    this.player.setInputEnabled(enabled);
    this.weapon.setInputEnabled(enabled);
    this.grapple.setInputEnabled(enabled);
    this.skillSystem.setInputEnabled(enabled);
  }

  private setMenuVisualVisibility(inMenu: boolean): void {
    const viewmodel = this.engine.camera.getObjectByName('PlayerViewmodelRoot');
    if (viewmodel) {
      viewmodel.visible = !inMenu && this.player.getCameraMode() === 'fps' && this.player.alive;
    }
    const avatar = this.engine.scene.getObjectByName(`PlayerAvatar_${this.player.id}`);
    if (avatar) {
      avatar.visible = !inMenu && this.player.getCameraMode() === 'tps' && this.player.alive;
    }
  }

  private checkVictoryCondition(): void {
    if (this.phase !== 'playing') return;

    if (this.matchConfig.mode === 'tdm') {
      if (this.teamScores.blue >= this.matchConfig.scoreLimit) {
        this.finishMatch(`蓝队获胜 · ${this.teamScores.blue} : ${this.teamScores.red}`);
      } else if (this.teamScores.red >= this.matchConfig.scoreLimit) {
        this.finishMatch(`红队获胜 · ${this.teamScores.red} : ${this.teamScores.blue}`);
      }
      return;
    }

    const rows = this.buildScoreboardRows();
    const leader = rows[0];
    if (leader && leader.kills >= this.matchConfig.scoreLimit) {
      this.finishMatch(`冠军 MVP: ${leader.name} (${leader.kills} 击杀)`);
    }
  }

  private finishMatch(winnerLabel: string): void {
    this.winnerLabel = winnerLabel;
    this.setSubsystemInputsEnabled(false);
    this.setPhase('victory');
    this.suppressPointerLockPause = true;
    this.player.exitPointerLock();
    this.suppressPointerLockPause = false;
    this.hud.update(this.buildHUDState());
  }

  // ==========================================================================
  // ENTITY LOOKUP & SAFE SPAWN SELECTION
  // ==========================================================================

  private getAllEntities(): DamageableEntity[] {
    return [this.player, ...this.botManager.getAllBots()];
  }

  private findEntityById(entityId: string): DamageableEntity | undefined {
    if (entityId === this.player.id) return this.player;
    return this.botManager.getBotById(entityId);
  }

  private pickOpeningPlayerSpawn(team: TeamId): SpawnPoint {
    // Give the player an iconic opening vista on Guo Moruo Plaza facing 第一教学楼 & 樱花大道
    if (team === 'blue') {
      const preferred = this.world.spawnPoints.find(
        (s) => s.team === 'blue' && Math.abs(s.pos.x) < 2 && s.pos.z < -8
      );
      if (preferred) return preferred;
    } else if (team === 'red') {
      const preferred = this.world.spawnPoints.find(
        (s) => s.team === 'red' && Math.abs(s.pos.x) < 2 && s.pos.z > 8
      );
      if (preferred) return preferred;
    } else {
      // FFA: South-west plaza facing North-East across the monument straight toward 第一教学楼
      const scenic = this.world.spawnPoints.find(
        (s) => s.team === 'ffa' && s.pos.x < -10 && s.pos.z > 8
      );
      if (scenic) return scenic;
    }
    return this.pickPlayerSpawn(team);
  }

  private pickPlayerSpawn(team: TeamId): SpawnPoint {
    const all = this.world.spawnPoints;
    const teamCandidates =
      team === 'blue' || team === 'red'
        ? all.filter((s) => s.team === team)
        : all.filter((s) => s.team === 'ffa');
    const pool = teamCandidates.length > 0 ? teamCandidates : all;

    if (pool.length === 0) {
      return { pos: { x: 0, y: 0.1, z: 12.5 }, yaw: 0 };
    }

    const enemies = this.botManager
      ? this.botManager
          .getAllBots()
          .filter((b) => b.alive && (team === 'ffa' || b.team !== team))
      : [];

    if (enemies.length === 0) {
      return pool[Math.floor(Math.random() * pool.length)];
    }

    // Choose spawn with largest minimum distance from any living enemy
    let best = pool[0];
    let bestMinDist = -1;
    for (const sp of pool) {
      let minDist = Infinity;
      for (const e of enemies) {
        const ep = e.getPosition();
        const d = Math.hypot(sp.pos.x - ep.x, sp.pos.y - ep.y, sp.pos.z - ep.z);
        if (d < minDist) minDist = d;
      }
      if (minDist > bestMinDist) {
        bestMinDist = minDist;
        best = sp;
      }
    }
    return best;
  }

  // ==========================================================================
  // SIMULATION & RENDER LOOPS
  // ==========================================================================

  private fixedUpdate(fixedDt: number): void {
    if (this.phase !== 'playing') return;

    // 1. Grapple MUST step before PlayerController so grapple velocity feeds character motion
    this.grapple.fixedUpdate(fixedDt);
    this.player.fixedUpdate(fixedDt);

    // 2. Step Rapier3D physics & kinetic debris crush collision events
    this.physics.step(fixedDt);

    // 3. Step destructibles, falling debris, trees, bombs & tactical AI bots
    this.world.update(fixedDt);
    this.skillSystem.update(fixedDt);
    this.botManager.update(fixedDt, this.engine.camera.position);

    // 4. Match timer countdown
    this.timeRemaining = Math.max(0, this.timeRemaining - fixedDt);
    if (this.timeRemaining <= 0) {
      if (this.matchConfig.mode === 'tdm') {
        const label =
          this.teamScores.blue > this.teamScores.red
            ? `时间结束 · 蓝队胜 (${this.teamScores.blue}:${this.teamScores.red})`
            : this.teamScores.red > this.teamScores.blue
              ? `时间结束 · 红队胜 (${this.teamScores.red}:${this.teamScores.blue})`
              : `时间结束 · 平局 (${this.teamScores.blue}:${this.teamScores.red})`;
        this.finishMatch(label);
      } else {
        const leader = this.buildScoreboardRows()[0];
        this.finishMatch(
          leader ? `时间结束 · MVP ${leader.name} (${leader.kills} 击杀)` : '时间结束'
        );
      }
    }
  }

  private frameUpdate(dt: number): void {
    // Decay hitmarker alpha
    if (this.hitMarkerTimer > 0) {
      this.hitMarkerTimer = Math.max(0, this.hitMarkerTimer - dt);
      this.hitMarker.alpha = this.hitMarkerTimer / HITMARKER_DURATION;
      if (this.hitMarkerTimer <= 0) {
        this.hitMarker.active = false;
        this.hitMarker.alpha = 0;
      }
    }

    // Prune expired kill feed rows (> 7s)
    if (this.killFeed.length > 0) {
      const cutoff = performance.now() - KILLFEED_LIFETIME_MS;
      while (this.killFeed.length > 0 && this.killFeed[0].timestamp < cutoff) {
        this.killFeed.shift();
      }
    }

    if (this.phase === 'menu') {
      this.setMenuVisualVisibility(true);
      this.updateMenuOrbitCamera(dt);
      this.vfx.update(dt);
      this.hud.update(this.buildHUDState());
      return;
    }

    if (this.phase === 'playing') {
      this.player.update(dt);
      this.weapon.update(dt);
      this.grapple.update(dt);
      this.vfx.update(dt);

      // Update spatial audio listener to follow active camera
      this.engine.camera.getWorldDirection(this.tmpCamForward);
      this.audio.setListenerPosition(
        {
          x: this.engine.camera.position.x,
          y: this.engine.camera.position.y,
          z: this.engine.camera.position.z,
        },
        {
          x: this.tmpCamForward.x,
          y: this.tmpCamForward.y,
          z: this.tmpCamForward.z,
        }
      );

      this.hud.setBombInFlight(this.skillSystem.hasActivePlayerBomb());
      this.hud.update(this.buildHUDState());
      return;
    }

    // Paused or Victory: keep HUD responsive & particle tails settling gently
    this.hud.update(this.buildHUDState());
  }

  private updateMenuOrbitCamera(dt: number): void {
    this.orbitAngle += dt * 0.11;
    // Elevated panoramic orbit clear of 第一教学楼 (roof 12.5m) and 物理实验楼 (roof 8.7m)
    const radius = 31;
    const cx = Math.sin(this.orbitAngle) * radius;
    const cz = -2 + Math.cos(this.orbitAngle) * radius;
    const cy = 15.2 + Math.sin(this.orbitAngle * 1.4) * 1.6;
    this.engine.camera.position.set(cx, cy, cz);
    this.engine.camera.lookAt(0, 4.4, -7.5);
  }

  // ==========================================================================
  // HUD SNAPSHOT BUILDER
  // ==========================================================================

  private buildScoreboardRows(): ScoreRow[] {
    const playerRow: ScoreRow = {
      id: this.player.id,
      name: this.player.name,
      team: this.player.team,
      isPlayer: true,
      kills: this.playerKills,
      deaths: this.playerDeaths,
      debrisKills: this.playerDebrisKills,
      score: this.playerKills,
      alive: this.player.alive,
    };
    const rows = [playerRow, ...this.botManager.getScoreRows()];
    rows.sort((a, b) => b.kills - a.kills || b.score - a.score || a.deaths - b.deaths);
    return rows;
  }

  private buildMinimapEntities(): MinimapEntity[] {
    const pPos = this.player.getPosition();
    const playerEnt: MinimapEntity = {
      id: this.player.id,
      x: pPos.x,
      y: pPos.y,
      z: pPos.z,
      yaw: this.player.getYaw(),
      team: this.player.team,
      isPlayer: true,
      alive: this.player.alive,
    };
    return [playerEnt, ...this.botManager.getMinimapEntities()];
  }

  private buildHUDState(): HUDState {
    const playerPos = this.player.getPosition();
    return {
      phase: this.phase,
      mode: this.matchConfig.mode,
      cameraMode: this.player.getCameraMode(),
      hp: this.player.hp,
      maxHp: this.player.maxHp,
      alive: this.player.alive,
      respawnTimer: this.player.getRespawnTimer(),
      kills: this.playerKills,
      deaths: this.playerDeaths,
      score: this.playerKills,
      teamScores: { ...this.teamScores },
      scoreLimit: this.matchConfig.scoreLimit,
      timeRemaining: this.timeRemaining,
      weapon: this.weapon.getHUDState(),
      grapple: this.grapple.getHUDState(),
      bomb: this.skillSystem.getHUDState(),
      killFeed: this.killFeed,
      scoreboard: this.buildScoreboardRows(),
      hitMarker: { ...this.hitMarker },
      damageFlash: this.player.getDamageFlash(),
      pointerLocked: this.player.isPointerLocked(),
      fps: this.engine.getFps(),
      activeDebris: this.world.destructionSystem.getActiveDebrisCount(),
      destroyedPieces: this.world.destructionSystem.getDestroyedPieceCount?.() ?? 0,
      locationLabel: this.world.getLocationName(playerPos),
      minimapEntities: this.buildMinimapEntities(),
      winnerLabel: this.winnerLabel,
    };
  }

  // ==========================================================================
  // DEBUG & AUTOMATED VERIFICATION HANDLE (window.__USTC_GAME__)
  // ==========================================================================

  private registerDebugHandle(): void {
    this.engine.registerDebugHandle({
      ready: true,
      phase: this.phase,
      getState: () => ({
        phase: this.phase,
        mode: this.matchConfig.mode,
        difficulty: this.difficulty,
        fps: this.engine.getFps(),
        physicsInitialized: this.physics.isInitialized,
        player: {
          pos: this.player.getPosition(),
          eyePos: this.player.getEyePosition(),
          vel: this.player.getVelocity(),
          hp: this.player.hp,
          maxHp: this.player.maxHp,
          alive: this.player.alive,
          yaw: this.player.getYaw(),
          pitch: this.player.getPitch(),
          cameraMode: this.player.getCameraMode(),
          grounded: this.player.isGrounded(),
          crouching: this.player.isCrouching(),
          sprinting: this.player.isSprinting(),
          grapple: this.grapple.getHUDState(),
          weapon: this.weapon.getHUDState(),
          bomb: this.skillSystem.getHUDState(),
        },
        locationName: this.world.getLocationName(this.player.getPosition()),
        activeDebrisCount: this.world.destructionSystem.getActiveDebrisCount(),
        destroyedCount: this.world.destructionSystem.getDestroyedPieceCount?.() ?? 0,
        totalDestructibles: this.world.destructionSystem.getTotalPieceCount?.() ?? 0,
        treeCount: this.world.treeSystem.getTreeCount(),
        fallenTreeCount: this.world.treeSystem.getFallenTreeCount(),
        aliveBots: this.botManager.getAllBots().filter((b) => b.alive).length,
        totalBots: this.botManager.getAllBots().length,
        botPositions: this.botManager.getAllBots().map((b) => ({
          id: b.id,
          name: b.name,
          team: b.team,
          alive: b.alive,
          hp: b.hp,
          pos: b.getPosition(),
        })),
        scores: {
          playerKills: this.playerKills,
          playerDeaths: this.playerDeaths,
          playerDebrisKills: this.playerDebrisKills,
          teamScores: { ...this.teamScores },
          scoreLimit: this.matchConfig.scoreLimit,
          timeRemaining: this.timeRemaining,
        },
      }),
      startMatch: (opts) => this.startMatch(opts),
      resetMatch: () => this.restartMatch(),
      pauseMatch: () => this.pauseMatch(),
      resumeMatch: () => this.resumeMatch(),
      returnToMenu: () => this.returnToMenu(),
      setPhase: (next: GamePhase) => {
        if (next === 'menu') this.returnToMenu();
        else if (next === 'paused') this.pauseMatch();
        else if (next === 'playing') {
          if (this.phase === 'paused') this.resumeMatch();
          else if (this.phase !== 'playing') this.startMatch();
        } else {
          this.finishMatch('调试结束');
        }
      },
      toggleCameraMode: () => {
        this.player.toggleCameraMode();
        this.player.update(0);
        this.weapon.update(0);
        this.hud.update(this.buildHUDState());
        this.engine.renderOnce();
      },
      setCameraMode: (mode: CameraMode) => {
        this.player.setCameraMode(mode);
        this.player.update(0);
        this.weapon.update(0);
        this.hud.update(this.buildHUDState());
        this.engine.renderOnce();
      },
      teleportPlayer: (pos: Vec3, yaw?: number, pitch?: number) => {
        this.player.teleport(pos, yaw);
        if (pitch !== undefined || yaw !== undefined) {
          this.player.setLookAngles(yaw ?? this.player.getYaw(), pitch ?? this.player.getPitch());
        }
        this.player.setVelocity({ x: 0, y: 0, z: 0 });
        this.player.update(0);
        this.engine.camera.updateMatrixWorld(true);
        this.grapple.update(0.016);
        this.weapon.update(0);
        this.hud.update(this.buildHUDState());
        this.engine.renderOnce();
      },
      selectWeapon: (id: WeaponId) => {
        this.weapon.selectWeapon(id);
        // Step transition so subsequent immediate shots/screenshots show the selected weapon cleanly
        for (let i = 0; i < 30; i++) {
          this.weapon.update(FIXED_TIMESTEP);
        }
        this.hud.update(this.buildHUDState());
        this.engine.renderOnce();
      },
      fireWeapon: (shots = 1): number => {
        let fired = 0;
        const count = Math.max(1, Math.min(30, Math.floor(shots)));
        for (let i = 0; i < count; i++) {
          if (i > 0) {
            // Advance cooldown slightly between scripted burst shots
            for (let s = 0; s < 10; s++) {
              this.weapon.update(FIXED_TIMESTEP);
            }
          }
          if (this.weapon.fireOnce()) {
            fired++;
          }
        }
        this.hud.update(this.buildHUDState());
        this.engine.renderOnce();
        return fired;
      },
      triggerGrapple: (): boolean => {
        this.grapple.update(FIXED_TIMESTEP);
        const ok = this.grapple.activate();
        if (ok) {
          this.grapple.update(FIXED_TIMESTEP);
          this.hud.update(this.buildHUDState());
          this.engine.renderOnce();
        }
        return ok;
      },
      launchBomb: (): boolean => {
        const ok = this.skillSystem.activateSkill('bomb');
        if (ok) {
          this.hud.setBombInFlight(this.skillSystem.hasActivePlayerBomb());
          this.hud.update(this.buildHUDState());
          this.engine.renderOnce();
        }
        return ok;
      },
      damageBuildingAt: (pos: Vec3, radius: number, damage: number): number => {
        const count = this.world.destructionSystem.damageInRadius(
          pos,
          radius,
          damage,
          this.player.id,
          this.player.name,
          560
        );
        this.world.treeSystem.damageInRadius(pos, radius, damage, this.player.id, this.player.name);
        this.physics.applyRadialExplosionImpulse(pos, radius, 660);
        this.events.emit('vfx:explosion', { position: pos, radius, intensity: 1.0 });
        this.events.emit('audio:bomb', { phase: 'explode', position: pos, radius });
        return count;
      },
      fellNearestTree: (): boolean => {
        const p = this.player.getPosition();
        const sorted = [...DEFAULT_CAMPUS_TREES].sort((a, b) => {
          const da = Math.hypot(a.x - p.x, a.z - p.z);
          const db = Math.hypot(b.x - p.x, b.z - p.z);
          return da - db;
        });
        for (const tree of sorted) {
          const dx = tree.x - p.x;
          const dz = tree.z - p.z;
          const len = Math.hypot(dx, dz) || 1;
          const fell = this.world.treeSystem.damageTree(
            tree.id,
            9999,
            { x: tree.x, y: 1.2, z: tree.z },
            this.player.id,
            this.player.name,
            { x: dx / len, y: 0.15, z: dz / len }
          );
          if (fell) return true;
        }
        return false;
      },
      stepSimulation: (frames = 1): void => {
        const steps = Math.max(1, Math.min(300, Math.floor(frames)));
        for (let i = 0; i < steps; i++) {
          this.fixedUpdate(FIXED_TIMESTEP);
          this.frameUpdate(FIXED_TIMESTEP);
        }
        this.engine.renderOnce();
      },
      setInputOverride: (override) => {
        this.player.setInputOverride(override);
      },
    });
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    this.options.canvas.removeEventListener('click', this.boundCanvasClick);
    window.removeEventListener('keydown', this.boundKeyDown);
    document.removeEventListener('pointerlockchange', this.boundPointerLockChange);

    for (const unsub of this.unsubscribers) {
      unsub();
    }
    this.unsubscribers.length = 0;

    this.hud?.dispose();
    this.botManager?.dispose();
    this.skillSystem?.dispose();
    this.grapple?.dispose();
    this.weapon?.dispose();
    this.player?.dispose();
    this.audio?.dispose();
    this.vfx?.dispose();
    this.world?.dispose?.();
    this.engine.dispose();
    this.physics.dispose();
    this.textures.dispose();
    this.events.clear();
  }
}
