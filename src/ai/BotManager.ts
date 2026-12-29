import type * as THREE from 'three';
import { DEFAULT_MATCH_CONFIG } from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type {
  DamageableEntity,
  IDestructionSystem,
  ITreeSystem,
  MatchConfig,
  MinimapEntity,
  NavNode,
  ScoreRow,
  SpawnPoint,
  TeamId,
  Vec3,
} from '../core/types';
import {
  BotAgent,
  type BotDifficulty,
  type LaunchBombFn,
} from './BotAgent';
import { BotNav } from './BotNav';

export interface BotMatchConfig extends MatchConfig {
  difficulty?: BotDifficulty;
}

export interface BotManagerOptions {
  scene: THREE.Scene;
  physics: PhysicsWorld;
  events: EventBus;
  navNodes: NavNode[];
  spawnPoints: SpawnPoint[];
  destructionSystem: IDestructionSystem;
  treeSystem?: ITreeSystem;
  getEntities: () => DamageableEntity[];
  launchBomb: LaunchBombFn;
  config?: BotMatchConfig;
  difficulty?: BotDifficulty;
}

interface BotStats {
  kills: number;
  deaths: number;
  debrisKills: number;
  score: number;
}

/** Authentic USTC East Campus tactical callsigns. */
export const USTC_BOT_CALLSIGNS: readonly string[] = [
  '墨子号',
  '量子幽灵',
  '一教守卫',
  '樱花狙手',
  '郭老卫士',
  '东区突击',
  '超导先锋',
  '弦论猎手',
  '科大尖兵',
  '核院猛士',
  '理实先锋',
  '瀚海猎鹰',
];

function dist3D(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

/**
 * Manages the full AI bot roster, FFA/TDM team allocation, safe spawning,
 * kill/death/debris-kill score tracking, minimap snapshots, and lifecycle resets.
 */
export class BotManager {
  private readonly scene: THREE.Scene;
  private readonly physics: PhysicsWorld;
  private readonly events: EventBus;
  private readonly nav: BotNav;
  private readonly getEntities: () => DamageableEntity[];
  private readonly launchBomb: LaunchBombFn;

  private destructionSystem: IDestructionSystem;
  private treeSystem?: ITreeSystem;
  private spawnPoints: SpawnPoint[];
  private currentConfig: BotMatchConfig;
  private difficulty: BotDifficulty;

  private readonly bots: BotAgent[] = [];
  private readonly botMap = new Map<string, BotAgent>();
  private readonly statsMap = new Map<string, BotStats>();
  private readonly unsubKill: () => void;
  private disposed = false;

  constructor(options: BotManagerOptions) {
    this.scene = options.scene;
    this.physics = options.physics;
    this.events = options.events;
    this.nav = new BotNav(options.navNodes);
    this.spawnPoints = options.spawnPoints.slice();
    this.destructionSystem = options.destructionSystem;
    this.treeSystem = options.treeSystem;
    this.getEntities = options.getEntities;
    this.launchBomb = options.launchBomb;

    this.difficulty = options.config?.difficulty ?? options.difficulty ?? 'tactical';
    this.currentConfig = {
      ...DEFAULT_MATCH_CONFIG,
      ...options.config,
      difficulty: this.difficulty,
    };

    this.unsubKill = this.events.on('combat:kill', (payload) => {
      const victimStats = this.statsMap.get(payload.victimId);
      if (victimStats) {
        victimStats.deaths++;
      }

      if (payload.attackerId && payload.attackerId !== payload.victimId) {
        const attackerStats = this.statsMap.get(payload.attackerId);
        if (attackerStats) {
          attackerStats.kills++;
          if (payload.source === 'debris') {
            attackerStats.debrisKills++;
          }
          attackerStats.score = attackerStats.kills;
        }
      }
    });

    if (options.config && this.physics.isInitialized) {
      this.reset(this.currentConfig);
    }
  }

  /**
   * Refreshes navigation nodes, spawn points, and destruction/tree systems
   * (useful when CampusWorld is rebuilt before calling `reset(config)`).
   */
  setWorldData(
    navNodes: NavNode[],
    spawnPoints: SpawnPoint[],
    destructionSystem?: IDestructionSystem,
    treeSystem?: ITreeSystem
  ): void {
    this.nav.setNodes(navNodes);
    this.spawnPoints = spawnPoints.slice();
    if (destructionSystem) this.destructionSystem = destructionSystem;
    if (treeSystem !== undefined) this.treeSystem = treeSystem;
  }

  /** Updates difficulty live across all active bots. */
  setDifficulty(difficulty: BotDifficulty): void {
    this.difficulty = difficulty;
    this.currentConfig = { ...this.currentConfig, difficulty };
    for (let i = 0; i < this.bots.length; i++) {
      this.bots[i].setDifficulty(difficulty);
    }
  }

  getDifficulty(): BotDifficulty {
    return this.difficulty;
  }

  getBotById(id: string): BotAgent | undefined {
    return this.botMap.get(id);
  }

  getAllBots(): DamageableEntity[] {
    return this.bots.slice();
  }

  getBotAgents(): readonly BotAgent[] {
    return this.bots;
  }

  getMinimapEntities(): MinimapEntity[] {
    const result: MinimapEntity[] = new Array(this.bots.length);
    for (let i = 0; i < this.bots.length; i++) {
      const bot = this.bots[i];
      const p = bot.getPosition();
      result[i] = {
        id: bot.id,
        x: p.x,
        y: p.y,
        z: p.z,
        yaw: bot.getYaw(),
        team: bot.team,
        isPlayer: false,
        alive: bot.alive,
      };
    }
    return result;
  }

  getScoreRows(): ScoreRow[] {
    const rows: ScoreRow[] = new Array(this.bots.length);
    for (let i = 0; i < this.bots.length; i++) {
      const bot = this.bots[i];
      const st = this.statsMap.get(bot.id) ?? {
        kills: 0,
        deaths: 0,
        debrisKills: 0,
        score: 0,
      };
      rows[i] = {
        id: bot.id,
        name: bot.name,
        team: bot.team,
        isPlayer: false,
        kills: st.kills,
        deaths: st.deaths,
        debrisKills: st.debrisKills,
        score: st.score,
        alive: bot.alive,
      };
    }
    return rows;
  }

  update(dt: number, cameraPos?: Vec3): void {
    if (this.disposed) return;
    for (let i = 0; i < this.bots.length; i++) {
      this.bots[i].update(dt, cameraPos);
    }
  }

  /**
   * Tears down existing bots and spawns a fresh roster matching `config`:
   * - `'ffa'`: `botCount` hostile bots (`team: 'ffa'`)
   * - `'tdm'`: `Math.floor((botCount - 1) / 2)` Blue allies + `Math.ceil((botCount + 1) / 2)` Red enemies
   */
  reset(config?: BotMatchConfig): void {
    if (this.disposed) return;

    this.clearBots();

    if (config) {
      this.difficulty = config.difficulty ?? this.difficulty;
      this.currentConfig = {
        ...this.currentConfig,
        ...config,
        difficulty: this.difficulty,
      };
    }

    const totalBots = Math.max(0, Math.floor(this.currentConfig.botCount));
    if (totalBots === 0) return;

    const teams = this.buildTeamAssignments(totalBots);
    const usedPositions: Vec3[] = [];

    // Include existing live entities (such as the player) when picking initial spawns
    for (const entity of this.getEntities()) {
      if (entity.alive) {
        usedPositions.push(entity.getPosition());
      }
    }

    for (let i = 0; i < totalBots; i++) {
      const team = teams[i];
      const baseName = USTC_BOT_CALLSIGNS[i % USTC_BOT_CALLSIGNS.length];
      const name =
        i < USTC_BOT_CALLSIGNS.length
          ? baseName
          : `${baseName}-${Math.floor(i / USTC_BOT_CALLSIGNS.length) + 1}`;
      const id = `bot_${i + 1}`;

      const spawnPoint = this.pickSafeSpawnPoint(team, usedPositions);
      usedPositions.push(spawnPoint.pos);

      const bot = new BotAgent({
        id,
        name,
        team,
        difficulty: this.difficulty,
        spawnPoint,
        physics: this.physics,
        events: this.events,
        nav: this.nav,
        destructionSystem: this.destructionSystem,
        treeSystem: this.treeSystem,
        getEntities: this.getEntities,
        getSpawnPoint: (t, avoid) => this.pickSafeSpawnPoint(t, avoid),
        launchBomb: this.launchBomb,
      });

      this.bots.push(bot);
      this.botMap.set(id, bot);
      this.statsMap.set(id, { kills: 0, deaths: 0, debrisKills: 0, score: 0 });
      this.scene.add(bot.mesh.root);
    }
  }

  private buildTeamAssignments(botCount: number): TeamId[] {
    if (this.currentConfig.mode === 'ffa') {
      return Array.from({ length: botCount }, () => 'ffa');
    }

    const allyTeam: TeamId =
      this.currentConfig.playerTeam === 'red' ? 'red' : 'blue';
    const enemyTeam: TeamId = allyTeam === 'blue' ? 'red' : 'blue';

    const allyCount = Math.max(0, Math.floor((botCount - 1) / 2));
    const enemyCount = Math.max(0, Math.ceil((botCount + 1) / 2));

    const assignments: TeamId[] = [];
    for (let i = 0; i < allyCount; i++) assignments.push(allyTeam);
    for (let i = 0; i < enemyCount; i++) assignments.push(enemyTeam);
    return assignments.slice(0, botCount);
  }

  private pickSafeSpawnPoint(team: TeamId, avoidPositions: Vec3[]): SpawnPoint {
    // Filter team-appropriate spawn points in TDM, falling back gracefully to all spawns
    let candidates: SpawnPoint[] = this.spawnPoints;
    if (team !== 'ffa' && this.spawnPoints.length > 0) {
      const teamMatched = this.spawnPoints.filter(
        (sp) => sp.team === team || sp.team === undefined
      );
      if (teamMatched.length > 0) {
        candidates = teamMatched;
      }
    }

    if (candidates.length === 0) {
      const fallbackNode = this.nav.getRandomNode((n) => n.kind === 'plaza') ?? this.nav.getRandomNode();
      if (fallbackNode) {
        return {
          pos: { x: fallbackNode.pos.x, y: fallbackNode.pos.y + 0.1, z: fallbackNode.pos.z },
          yaw: Math.random() * Math.PI * 2,
          team,
        };
      }
      return { pos: { x: 0, y: 0.15, z: 0 }, yaw: 0, team };
    }

    if (avoidPositions.length === 0) {
      const pick = candidates[Math.floor(Math.random() * candidates.length)];
      return { pos: { ...pick.pos }, yaw: pick.yaw, team: pick.team, label: pick.label };
    }

    // Pick spawn maximizing clearance from threats/occupied spots (with slight randomization among top candidates)
    let bestSpawn = candidates[0];
    let bestScore = -Infinity;

    for (let i = 0; i < candidates.length; i++) {
      const sp = candidates[i];
      let minDist = Infinity;
      for (let j = 0; j < avoidPositions.length; j++) {
        const d = dist3D(sp.pos, avoidPositions[j]);
        if (d < minDist) minDist = d;
      }
      const score = minDist + Math.random() * 4.5;
      if (score > bestScore) {
        bestScore = score;
        bestSpawn = sp;
      }
    }

    return {
      pos: { ...bestSpawn.pos },
      yaw: bestSpawn.yaw,
      team: bestSpawn.team,
      label: bestSpawn.label,
    };
  }

  private clearBots(): void {
    for (let i = 0; i < this.bots.length; i++) {
      const bot = this.bots[i];
      this.scene.remove(bot.mesh.root);
      bot.dispose();
    }
    this.bots.length = 0;
    this.botMap.clear();
    this.statsMap.clear();
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.unsubKill();
    this.clearBots();
  }
}
