import type * as THREE from 'three';
import type RAPIER from '@dimforge/rapier3d-compat';

// ============================================================================
// PRIMITIVE GEOMETRY & MATERIAL TYPES
// ============================================================================

export interface Vec3 {
  x: number;
  y: number;
  z: number;
}

export interface Quat {
  x: number;
  y: number;
  z: number;
  w: number;
}

export interface AABB {
  min: Vec3;
  max: Vec3;
}

export interface WorldBounds {
  minX: number;
  maxX: number;
  minY: number;
  maxY: number;
  minZ: number;
  maxZ: number;
}

export type MaterialType =
  | 'concrete'
  | 'brick'
  | 'glass'
  | 'wood'
  | 'foliage'
  | 'metal'
  | 'stone'
  | 'ground';

export interface MaterialConfig {
  density: number;          // kg/m^3
  hpPerSqM: number;         // Base structural HP per m^2 surface area
  friction: number;
  restitution: number;
  color: number;            // 0xRRGGBB fallback tint
  debrisCount: number;      // Default fractured debris chunk count
  destructible: boolean;
  crushesEntities: boolean; // Whether heavy chunks deal kinetic crush damage
  roughness: number;
  metalness: number;
}

// ============================================================================
// GAMEPLAY, TEAMS & COMBAT TYPES
// ============================================================================

export type WeaponId = 'rifle' | 'shotgun';

export interface WeaponConfig {
  id: WeaponId;
  name: string;
  shortName: string;
  damage: number;
  fireRate: number;
  magSize: number;
  reserveAmmo: number;
  reloadTime: number;
  spreadHip: number;
  spreadAds: number;
  range: number;
  pellets: number;
  structuralDamageMultiplier: number;
  impulse: number;
  recoilPitch: number;
  recoilYaw: number;
  automatic: boolean;
}

export type CameraMode = 'fps' | 'tps';
export type TeamId = 'blue' | 'red' | 'ffa';
export type GameMode = 'ffa' | 'tdm';
export type GamePhase = 'menu' | 'playing' | 'paused' | 'victory';
export type DamageSource = 'rifle' | 'shotgun' | 'bomb' | 'debris' | 'fall';

export interface DamageInfo {
  amount: number;
  source: DamageSource;
  attackerId: string | null;
  attackerName: string;
  hitPoint: Vec3;
  impulse?: Vec3;
  isHeadshot?: boolean;
}

export interface DamageableEntity {
  readonly id: string;
  readonly name: string;
  readonly team: TeamId;
  readonly isPlayer: boolean;
  alive: boolean;
  hp: number;
  maxHp: number;
  getPosition(): Vec3;
  getEyePosition(): Vec3;
  getVelocity(): Vec3;
  applyDamage(info: DamageInfo): void;
  applyImpulse(impulse: Vec3): void;
  getColliderHandle(): number;
  getHeadColliderHandle?(): number | null;
}

// ============================================================================
// PHYSICS, COLLIDERS & DESTRUCTION CONTRACTS
// ============================================================================

export type ColliderKind =
  | 'static'
  | 'destructible'
  | 'debris'
  | 'player'
  | 'bot'
  | 'prop'
  | 'tree';

export interface ColliderMeta {
  kind: ColliderKind;
  id: string;
  material: MaterialType;
  entityId?: string;
  isHead?: boolean;
  destructibleId?: string;
  treeId?: string;
  attackerId?: string | null;
  attackerName?: string;
  mass?: number;
}

export interface RaycastHit {
  point: Vec3;
  normal: Vec3;
  distance: number;
  colliderHandle: number;
  meta: ColliderMeta;
}

export interface OverlapHit {
  colliderHandle: number;
  meta: ColliderMeta;
  position: Vec3;
}

export interface DebrisImpactEvent {
  debrisColliderHandle: number;
  debrisMeta: ColliderMeta;
  entityColliderHandle: number;
  entityMeta: ColliderMeta;
  entityId: string;
  impactSpeed: number;
  mass: number;
  damage: number;
  impactPoint: Vec3;
  impulse: Vec3;
}

export type DestructiblePieceKind =
  | 'wall'
  | 'column'
  | 'slab'
  | 'roof'
  | 'window'
  | 'door'
  | 'parapet'
  | 'stair'
  | 'prop';

export interface DestructibleMeta {
  id: string;
  buildingId: string;
  material: MaterialType;
  maxHp: number;
  isLoadBearing: boolean;
  supportIds: string[];
  supportedByIds: string[];
  floor?: number;
  kind?: DestructiblePieceKind;
}

export interface DestructiblePiece {
  id: string;
  buildingId: string;
  material: MaterialType;
  hp: number;
  maxHp: number;
  isLoadBearing: boolean;
  supportIds: string[];
  supportedByIds: string[];
  destroyed: boolean;
  worldCenter: Vec3;
  halfExtents: Vec3;
  mesh: THREE.Mesh;
  colliderHandle: number;
  bodyHandle: number | null;
  floor?: number;
  kind?: DestructiblePieceKind;
  damageStage?: 0 | 1 | 2;
}

export interface DebrisBody {
  id: string;
  mesh: THREE.Mesh;
  body: RAPIER.RigidBody;
  collider: RAPIER.Collider;
  mass: number;
  material: MaterialType;
  createdAt: number;
  attackerId: string | null;
  attackerName: string;
  lastDamageTime: number;
  active: boolean;
}

export interface IDestructionSystem {
  registerPiece(piece: DestructiblePiece): void;
  damagePiece(
    pieceId: string,
    amount: number,
    hitPoint: Vec3,
    attackerId?: string | null,
    attackerName?: string,
    impulse?: Vec3
  ): boolean;
  damageInRadius(
    center: Vec3,
    radius: number,
    maxDamage: number,
    attackerId?: string | null,
    attackerName?: string,
    impulseMagnitude?: number
  ): number;
  getPiece?(pieceId: string): DestructiblePiece | undefined;
  getActiveDebrisCount(): number;
  getDestroyedPieceCount?(): number;
  getTotalPieceCount?(): number;
  spawnDebrisBurst?(
    center: Vec3,
    halfExtents: Vec3,
    material: MaterialType,
    count: number,
    attackerId?: string | null,
    attackerName?: string,
    impulse?: Vec3
  ): void;
  update(dt: number): void;
  reset(): void;
}

export interface ITreeSystem {
  damageTree(
    treeId: string,
    amount: number,
    hitPoint: Vec3,
    attackerId?: string | null,
    attackerName?: string,
    impulseDir?: Vec3
  ): boolean;
  damageInRadius(
    center: Vec3,
    radius: number,
    maxDamage: number,
    attackerId?: string | null,
    attackerName?: string
  ): number;
  getTreeCount(): number;
  getFallenTreeCount(): number;
  update(dt: number): void;
  reset(): void;
}

// ============================================================================
// NAVIGATION, SPAWNS & WORLD INTERFACES
// ============================================================================

export type NavNodeKind =
  | 'plaza'
  | 'door'
  | 'hallway'
  | 'room'
  | 'stair'
  | 'roof'
  | 'cover';

export interface NavNode {
  id: string;
  pos: Vec3;
  floor: number;
  buildingId: string | null;
  kind: NavNodeKind;
  neighbors: string[];
  grapplePoint?: boolean;
  coverNormal?: Vec3;
}

export interface SpawnPoint {
  pos: Vec3;
  yaw: number;
  team?: TeamId;
  label?: string;
}

export interface CampusWorld {
  readonly group: THREE.Group;
  readonly navNodes: NavNode[];
  readonly spawnPoints: SpawnPoint[];
  readonly destructionSystem: IDestructionSystem;
  readonly treeSystem: ITreeSystem;
  readonly bounds: WorldBounds;
  update(dt: number): void;
  reset(): void;
  dispose?(): void;
}

export interface IWorldBuilder {
  build(): CampusWorld;
}

// ============================================================================
// HUD & MATCH SNAPSHOT CONTRACTS (Decoupled UI Layer)
// ============================================================================

export interface WeaponHUDState {
  id: WeaponId;
  name: string;
  shortName: string;
  ammo: number;
  magSize: number;
  reserve: number;
  reloading: boolean;
  reloadProgress: number; // 0..1
  isAds: boolean;
  spread: number;
}

export interface GrappleHUDState {
  state: 'ready' | 'firing' | 'pulling' | 'cooldown';
  cooldownRemaining: number;
  cooldownTotal: number;
  inRange: boolean;
  targetDistance: number | null;
}

export interface SkillHUDState {
  name: string;
  charges: number;
  maxCharges: number;
  cooldownRemaining: number;
  cooldownTotal: number;
  ready: boolean;
}

export interface KillFeedItem {
  id: string;
  killerName: string;
  killerTeam: TeamId;
  victimName: string;
  victimTeam: TeamId;
  source: DamageSource;
  isHeadshot: boolean;
  timestamp: number;
}

export interface ScoreRow {
  id: string;
  name: string;
  team: TeamId;
  isPlayer: boolean;
  kills: number;
  deaths: number;
  debrisKills: number;
  score: number;
  alive: boolean;
}

export interface MatchConfig {
  mode: GameMode;
  botCount: number;
  scoreLimit: number;
  timeLimit: number;
  playerName: string;
  playerTeam: TeamId;
}

export interface MinimapEntity {
  id: string;
  x: number;
  y: number;
  z: number;
  yaw?: number;
  team: TeamId;
  isPlayer: boolean;
  alive: boolean;
}

export interface HitMarkerState {
  active: boolean;
  isKill: boolean;
  isHeadshot: boolean;
  isDebris: boolean;
  alpha: number;
}

export interface HUDState {
  phase: GamePhase;
  mode: GameMode;
  cameraMode: CameraMode;
  hp: number;
  maxHp: number;
  alive: boolean;
  respawnTimer: number;
  kills: number;
  deaths: number;
  score: number;
  teamScores: {
    blue: number;
    red: number;
  };
  scoreLimit: number;
  timeRemaining: number;
  weapon: WeaponHUDState;
  grapple: GrappleHUDState;
  bomb: SkillHUDState;
  killFeed: KillFeedItem[];
  scoreboard: ScoreRow[];
  hitMarker: HitMarkerState;
  damageFlash: number; // 0..1 screen vignette intensity
  pointerLocked: boolean;
  fps: number;
  activeDebris: number;
  destroyedPieces: number;
  locationLabel: string;
  minimapEntities?: MinimapEntity[];
  winnerLabel?: string;
}

// ============================================================================
// DEBUG / AUTOMATION HOOK CONTRACT (window.__USTC_GAME__)
// ============================================================================

export interface USTCGameDebugHandle {
  ready: boolean;
  phase: GamePhase;
  getState(): Record<string, unknown>;
  startMatch?(config?: Partial<MatchConfig & { difficulty?: 'normal' | 'tactical' | 'elite' }>): void;
  resetMatch?(): void;
  pauseMatch?(): void;
  resumeMatch?(): void;
  returnToMenu?(): void;
  toggleCameraMode?(): void;
  setCameraMode?(mode: CameraMode): void;
  setPhase?(phase: GamePhase): void;
  teleportPlayer?(pos: Vec3, yaw?: number, pitch?: number): void;
  selectWeapon?(id: WeaponId): void;
  fireWeapon?(shots?: number): number;
  triggerGrapple?(): boolean;
  launchBomb?(): boolean;
  damageBuildingAt?(pos: Vec3, radius: number, damage: number): number;
  fellNearestTree?(): boolean;
  stepSimulation?(frames?: number): void;
  setInputOverride?(
    override: {
      forward?: number;
      right?: number;
      jump?: boolean;
      sprint?: boolean;
      crouch?: boolean;
    } | null
  ): void;
}
