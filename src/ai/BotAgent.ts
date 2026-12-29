import type RAPIER from '@dimforge/rapier3d-compat';
import {
  BOMB_CONFIG,
  BOT_MAX_HP,
  CAMPUS_BOUNDS,
  COLLISION_GROUP,
  COLLISION_PRESETS,
  FALL_DAMAGE_MIN_SPEED,
  FALL_DAMAGE_SCALE,
  PLAYER_EYE_HEIGHT,
  PLAYER_GRAVITY,
  PLAYER_RADIUS,
  WEAPONS,
  makeCollisionGroups,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type {
  DamageInfo,
  DamageableEntity,
  IDestructionSystem,
  ITreeSystem,
  MaterialType,
  NavNode,
  SpawnPoint,
  TeamId,
  Vec3,
} from '../core/types';
import { BotMesh } from './BotMesh';
import type { BotNav } from './BotNav';

export type BotDifficulty = 'normal' | 'tactical' | 'elite';

export type BotState =
  | 'patrol'
  | 'engage'
  | 'advance'
  | 'climb_high_ground'
  | 'grapple_roof'
  | 'retreat';

export type LaunchBombFn = (
  origin: Vec3,
  velocity: Vec3,
  ownerId: string,
  ownerName: string,
  team: TeamId
) => void;

export interface BotAgentOptions {
  id: string;
  name: string;
  team: TeamId;
  difficulty: BotDifficulty;
  spawnPoint: SpawnPoint;
  physics: PhysicsWorld;
  events: EventBus;
  nav: BotNav;
  destructionSystem: IDestructionSystem;
  treeSystem?: ITreeSystem;
  getEntities: () => DamageableEntity[];
  getSpawnPoint: (team: TeamId, avoidPositions: Vec3[]) => SpawnPoint;
  launchBomb: LaunchBombFn;
}

interface DifficultyProfile {
  reactionTime: number;
  aimSpread: number;
  fireRate: number;
  damagePerShot: number;
  burstSizeMin: number;
  burstSizeMax: number;
  burstPauseMin: number;
  burstPauseMax: number;
  bombCooldownMin: number;
  bombCooldownMax: number;
  grappleCooldownMin: number;
  grappleCooldownMax: number;
  moveSpeed: number;
  strafeSpeed: number;
  visionRange: number;
  grappleChance: number;
}

const DIFFICULTY_PROFILES: Record<BotDifficulty, DifficultyProfile> = {
  normal: {
    reactionTime: 0.55,
    aimSpread: 0.068,
    fireRate: 6.8,
    damagePerShot: 11,
    burstSizeMin: 3,
    burstSizeMax: 5,
    burstPauseMin: 0.62,
    burstPauseMax: 1.05,
    bombCooldownMin: 13.5,
    bombCooldownMax: 17.5,
    grappleCooldownMin: 15.0,
    grappleCooldownMax: 22.0,
    moveSpeed: 4.5,
    strafeSpeed: 3.1,
    visionRange: 54,
    grappleChance: 0.32,
  },
  tactical: {
    reactionTime: 0.35,
    aimSpread: 0.044,
    fireRate: 8.2,
    damagePerShot: 14,
    burstSizeMin: 4,
    burstSizeMax: 6,
    burstPauseMin: 0.4,
    burstPauseMax: 0.72,
    bombCooldownMin: 10.5,
    bombCooldownMax: 14.5,
    grappleCooldownMin: 11.5,
    grappleCooldownMax: 17.0,
    moveSpeed: 5.1,
    strafeSpeed: 3.7,
    visionRange: 66,
    grappleChance: 0.48,
  },
  elite: {
    reactionTime: 0.22,
    aimSpread: 0.026,
    fireRate: 9.4,
    damagePerShot: 17,
    burstSizeMin: 5,
    burstSizeMax: 8,
    burstPauseMin: 0.25,
    burstPauseMax: 0.48,
    bombCooldownMin: 9.5,
    bombCooldownMax: 12.5,
    grappleCooldownMin: 9.0,
    grappleCooldownMax: 13.5,
    moveSpeed: 5.65,
    strafeSpeed: 4.2,
    visionRange: 78,
    grappleChance: 0.62,
  },
};

// 1:1 human-scale collider proportions (body feet-to-shoulders + exposed head sphere for clean headshots)
const BOT_BODY_RADIUS = PLAYER_RADIUS; // 0.35m
const BOT_BODY_HALF_HEIGHT = 0.37;     // total body capsule height = 2*0.37 + 2*0.35 = 1.44m
const BOT_BODY_CENTER_OFFSET = 0.72;   // bottom at y=0, top at y=1.44m
const BOT_HEAD_RADIUS = 0.22;          // dedicated headshot & falling debris sphere
const BOT_HEAD_CENTER_OFFSET = 1.56;   // spans y=1.34..1.78m cleanly above torso capsule

const BOT_DEATH_RESPAWN_TIME = 4.5;
const BOT_HEADSHOT_MULT = 1.55;
const BOT_MIN_BOMB_RANGE = 9.0;
const BOT_MAX_BOMB_RANGE = 30.0;
const BOT_MAX_GRAPPLE_RANGE = 36.0;
const BOT_MIN_GRAPPLE_RANGE = 8.5;
const BOT_DEAD_PARK_Y = -60;

// Rapier raycast collision filter groups
const GROUND_RAY_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.BOT,
  COLLISION_GROUP.WORLD | COLLISION_GROUP.PROP
);
const OBSTACLE_RAY_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.BOT,
  COLLISION_GROUP.WORLD | COLLISION_GROUP.PROP | COLLISION_GROUP.TREE
);
const COMBAT_RAY_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.BOT,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.PLAYER |
    COLLISION_GROUP.BOT |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE |
    COLLISION_GROUP.DEBRIS
);
const GRAPPLE_LOS_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.BOT,
  COLLISION_GROUP.WORLD | COLLISION_GROUP.TREE
);

function clamp(v: number, min: number, max: number): number {
  return v < min ? min : v > max ? max : v;
}

function randomRange(min: number, max: number): number {
  return min + Math.random() * (max - min);
}

function dist3D(a: Vec3, b: Vec3): number {
  return Math.hypot(a.x - b.x, a.y - b.y, a.z - b.z);
}

function normalizeAngle(angle: number): number {
  let a = angle;
  while (a > Math.PI) a -= Math.PI * 2;
  while (a < -Math.PI) a += Math.PI * 2;
  return a;
}

function lerpAngle(current: number, target: number, t: number): number {
  const diff = normalizeAngle(target - current);
  return normalizeAngle(current + diff * clamp(t, 0, 1));
}

/**
 * Tactical multi-story AI combatant implementing `DamageableEntity`.
 * Features Rapier3D kinematic body + head hitboxes, A* stair/roof navigation,
 * 6-state tactical FSM, difficulty-scaled burst combat, Demolition Bomb breaching,
 * and rooftop grappling hook traversal.
 */
export class BotAgent implements DamageableEntity {
  readonly id: string;
  readonly name: string;
  readonly team: TeamId;
  readonly isPlayer = false;
  readonly mesh: BotMesh;

  alive = true;
  hp: number = BOT_MAX_HP;
  maxHp: number = BOT_MAX_HP;

  private difficulty: BotDifficulty;
  private profile: DifficultyProfile;

  private readonly physics: PhysicsWorld;
  private readonly events: EventBus;
  private readonly nav: BotNav;
  private readonly destructionSystem: IDestructionSystem;
  private readonly treeSystem?: ITreeSystem;
  private readonly getEntities: () => DamageableEntity[];
  private readonly getSpawnPoint: (team: TeamId, avoidPositions: Vec3[]) => SpawnPoint;
  private readonly launchBomb: LaunchBombFn;

  // Rapier3D kinematic body + head hitbox
  private readonly bodyRigid: RAPIER.RigidBody;
  private readonly bodyCollider: RAPIER.Collider;
  private readonly bodyHandle: number;
  private readonly bodyColliderHandle: number;
  private readonly headRigid: RAPIER.RigidBody;
  private readonly headCollider: RAPIER.Collider;
  private readonly headBodyHandle: number;
  private readonly headColliderHandle: number;
  private readonly selfColliderHandles: Set<number>;

  // Transform & locomotion state
  private pos: Vec3;
  private vel: Vec3 = { x: 0, y: 0, z: 0 };
  private knockbackVel: Vec3 = { x: 0, y: 0, z: 0 };
  private yaw: number;
  private aimPitch = 0;
  private isGrounded = true;
  private lastGroundMaterial: MaterialType = 'concrete';
  private footstepDist = 0;

  // Tactical FSM state
  private state: BotState = 'patrol';
  private stateTimer = 0;
  private holdTimer = 0;

  // Pathfinding state
  private path: NavNode[] = [];
  private pathIndex = 0;
  private lastProgressPos: Vec3;
  private stuckTimer = 0;

  // Combat & perception state
  private currentTarget: DamageableEntity | null = null;
  private lastKnownTargetPos: Vec3 | null = null;
  private spottedCoverPoint: Vec3 | null = null;
  private targetMemoryTimer = 0;
  private scanTimer: number;
  private reactionTimer = 0;
  private hadTargetLastScan = false;
  private lastAttackerId: string | null = null;
  private lastAttackerTimer = 0;

  // Burst firing & strafing
  private burstRemaining = 0;
  private fireCooldown = 0;
  private burstPauseTimer = 0;
  private strafeDir = 1;
  private strafeSwitchTimer = 1.5;

  // Skills (Demolition Bomb + Rooftop Grapple)
  private bombCooldown: number;
  private grappleCooldown: number;
  private grappleCheckTimer: number;
  private grappleStart: Vec3 = { x: 0, y: 0, z: 0 };
  private grappleAnchor: Vec3 = { x: 0, y: 0, z: 0 };
  private grappleTargetNode: NavNode | null = null;
  private grappleElapsed = 0;
  private grappleDuration = 1.2;
  private grappleAttached = false;

  // Vitality & respawn
  private respawnTimer = 0;
  private spawnProtectionTimer = 1.0;
  private timeSinceDamaged = 10;
  private disposed = false;

  constructor(options: BotAgentOptions) {
    this.id = options.id;
    this.name = options.name;
    this.team = options.team;
    this.difficulty = options.difficulty;
    this.profile = DIFFICULTY_PROFILES[options.difficulty];

    this.physics = options.physics;
    this.events = options.events;
    this.nav = options.nav;
    this.destructionSystem = options.destructionSystem;
    this.treeSystem = options.treeSystem;
    this.getEntities = options.getEntities;
    this.getSpawnPoint = options.getSpawnPoint;
    this.launchBomb = options.launchBomb;

    this.pos = {
      x: options.spawnPoint.pos.x,
      y: options.spawnPoint.pos.y,
      z: options.spawnPoint.pos.z,
    };
    this.lastProgressPos = { ...this.pos };
    this.yaw = options.spawnPoint.yaw;

    // Stagger initial timers so bots don't scan, grapple, or bomb in lockstep
    this.scanTimer = randomRange(0.02, 0.14);
    this.bombCooldown = randomRange(5.0, this.profile.bombCooldownMax);
    this.grappleCooldown = randomRange(4.0, this.profile.grappleCooldownMax);
    this.grappleCheckTimer = randomRange(1.5, 4.0);
    this.strafeDir = Math.random() > 0.5 ? 1 : -1;

    // Create 1:1 human-scale procedural tactical mesh
    this.mesh = new BotMesh({
      name: this.name,
      team: this.team,
      maxHp: this.maxHp,
    });
    this.mesh.setTransform(this.pos, this.yaw);

    // Create Rapier3D kinematic body capsule + dedicated head hitbox sphere
    const bodyRes = this.physics.addKinematicCapsule(
      { x: this.pos.x, y: this.pos.y + BOT_BODY_CENTER_OFFSET, z: this.pos.z },
      BOT_BODY_HALF_HEIGHT,
      BOT_BODY_RADIUS,
      {
        kind: 'bot',
        id: `${this.id}_body`,
        material: 'metal',
        entityId: this.id,
      },
      {
        collisionGroups: COLLISION_PRESETS.BOT,
        activeEvents: true,
      }
    );
    this.bodyRigid = bodyRes.body;
    this.bodyCollider = bodyRes.collider;
    this.bodyHandle = bodyRes.bodyHandle;
    this.bodyColliderHandle = bodyRes.colliderHandle;

    const headRes = this.physics.addKinematicSphere(
      { x: this.pos.x, y: this.pos.y + BOT_HEAD_CENTER_OFFSET, z: this.pos.z },
      BOT_HEAD_RADIUS,
      {
        kind: 'bot',
        id: `${this.id}_head`,
        material: 'metal',
        entityId: this.id,
        isHead: true,
      },
      {
        collisionGroups: COLLISION_PRESETS.BOT,
        isSensor: true,
        activeEvents: true,
      }
    );
    this.headRigid = headRes.body;
    this.headCollider = headRes.collider;
    this.headBodyHandle = headRes.bodyHandle;
    this.headColliderHandle = headRes.colliderHandle;

    this.selfColliderHandles = new Set<number>([
      this.bodyColliderHandle,
      this.headColliderHandle,
    ]);

    this.snapToGroundImmediate();
    this.syncPhysicsColliders(true);
    this.pickPatrolDestination();
    if (this.path.length === 0) {
      this.holdTimer = 1.0;
    }
  }

  // ==========================================================================
  // DamageableEntity INTERFACE
  // ==========================================================================

  getPosition(): Vec3 {
    return { x: this.pos.x, y: this.pos.y, z: this.pos.z };
  }

  getEyePosition(): Vec3 {
    return {
      x: this.pos.x,
      y: this.pos.y + PLAYER_EYE_HEIGHT,
      z: this.pos.z,
    };
  }

  getVelocity(): Vec3 {
    return { x: this.vel.x, y: this.vel.y, z: this.vel.z };
  }

  getYaw(): number {
    return this.yaw;
  }

  getState(): BotState {
    return this.state;
  }

  getColliderHandle(): number {
    return this.bodyColliderHandle;
  }

  getHeadColliderHandle(): number | null {
    return this.headColliderHandle;
  }

  setDifficulty(difficulty: BotDifficulty): void {
    this.difficulty = difficulty;
    this.profile = DIFFICULTY_PROFILES[difficulty];
  }

  getDifficulty(): BotDifficulty {
    return this.difficulty;
  }

  applyImpulse(impulse: Vec3): void {
    if (!this.alive || this.disposed) return;

    // Convert impulse to velocity delta (~70kg tactical soldier mass) with safe cap
    const invMass = 1 / 70;
    let dvx = impulse.x * invMass;
    let dvy = impulse.y * invMass;
    let dvz = impulse.z * invMass;

    const mag = Math.hypot(dvx, dvy, dvz);
    const maxKnockback = 13.5;
    if (mag > maxKnockback) {
      const s = maxKnockback / mag;
      dvx *= s;
      dvy *= s;
      dvz *= s;
    }

    this.knockbackVel.x += dvx;
    this.knockbackVel.z += dvz;

    if (dvy > 1.8 && this.state !== 'grapple_roof') {
      this.vel.y = Math.max(this.vel.y, clamp(dvy, 2.0, 9.5));
      this.isGrounded = false;
    }
  }

  applyDamage(info: DamageInfo): void {
    if (!this.alive || this.disposed) return;
    if (this.spawnProtectionTimer > 0 && info.source !== 'fall') return;

    // Prevent friendly fire from teammates in TDM (for bullets/bombs)
    const attacker = info.attackerId ? this.findEntityById(info.attackerId) : undefined;
    if (
      this.team !== 'ffa' &&
      attacker &&
      attacker.id !== this.id &&
      attacker.team === this.team &&
      info.source !== 'fall'
    ) {
      return;
    }

    const applied = Math.max(0, info.amount);
    if (applied <= 0) return;

    this.hp = Math.max(0, this.hp - applied);
    this.timeSinceDamaged = 0;
    this.mesh.triggerHitFlash();

    if (info.impulse) {
      this.applyImpulse(info.impulse);
    }

    // Alert AI immediately to incoming fire direction
    if (attacker && attacker.alive && this.isHostile(attacker)) {
      this.lastAttackerId = attacker.id;
      this.lastAttackerTimer = 5.0;
      this.lastKnownTargetPos = attacker.getPosition();
      this.targetMemoryTimer = 5.0;

      if (!this.currentTarget && this.state !== 'grapple_roof') {
        this.currentTarget = attacker;
        this.reactionTimer = Math.min(this.reactionTimer, this.profile.reactionTime * 0.5);
        this.setState(this.hp <= 30 ? 'retreat' : 'engage');
      }
    }

    this.events.emit('combat:damage', {
      victimId: this.id,
      victimName: this.name,
      victimTeam: this.team,
      info,
      remainingHp: this.hp,
    });

    if (this.hp <= 0) {
      this.die(info, attacker?.team ?? 'ffa');
    } else if (this.hp <= 30 && this.state !== 'retreat' && this.state !== 'grapple_roof') {
      // Tactical retreat to cover when critically injured
      this.enterRetreat(attacker?.getPosition() ?? info.hitPoint);
    }
  }

  // ==========================================================================
  // UPDATE LOOP
  // ==========================================================================

  update(dt: number, cameraPos?: Vec3): void {
    if (this.disposed) return;
    const safeDt = clamp(dt, 0, 0.05);
    if (safeDt <= 0) return;

    if (!this.alive) {
      this.respawnTimer -= safeDt;
      this.mesh.updateAnimation(safeDt, 0, true, false, 0, true, false);
      this.mesh.updateBillboard(cameraPos, 0, this.maxHp, false);
      if (this.respawnTimer <= 0) {
        this.respawn();
      }
      return;
    }

    // Tick cooldowns & passive timers
    this.stateTimer += safeDt;
    this.spawnProtectionTimer = Math.max(0, this.spawnProtectionTimer - safeDt);
    this.timeSinceDamaged += safeDt;
    this.bombCooldown = Math.max(0, this.bombCooldown - safeDt);
    this.grappleCooldown = Math.max(0, this.grappleCooldown - safeDt);
    this.fireCooldown = Math.max(0, this.fireCooldown - safeDt);
    this.burstPauseTimer = Math.max(0, this.burstPauseTimer - safeDt);
    this.lastAttackerTimer = Math.max(0, this.lastAttackerTimer - safeDt);
    if (this.lastAttackerTimer <= 0) {
      this.lastAttackerId = null;
    }

    // Gentle out-of-combat health regen (slower than player)
    if (this.timeSinceDamaged > 7.5 && this.hp < this.maxHp) {
      this.hp = Math.min(this.maxHp, this.hp + 6 * safeDt);
    }

    // Staggered line-of-sight target scanning
    this.scanTimer -= safeDt;
    if (this.scanTimer <= 0) {
      this.scanTimer = randomRange(0.11, 0.16);
      this.scanForTargets();
    }

    if (this.targetMemoryTimer > 0) {
      this.targetMemoryTimer = Math.max(0, this.targetMemoryTimer - safeDt);
      if (this.targetMemoryTimer <= 0) {
        this.lastKnownTargetPos = null;
        this.spottedCoverPoint = null;
      }
    }

    // Execute current tactical FSM state
    const prevX = this.pos.x;
    const prevY = this.pos.y;
    const prevZ = this.pos.z;

    switch (this.state) {
      case 'patrol':
        this.updatePatrol(safeDt);
        break;
      case 'climb_high_ground':
        this.updateClimbHighGround(safeDt);
        break;
      case 'grapple_roof':
        this.updateGrappleRoof(safeDt);
        break;
      case 'engage':
        this.updateEngage(safeDt);
        break;
      case 'advance':
        this.updateAdvance(safeDt);
        break;
      case 'retreat':
        this.updateRetreat(safeDt);
        break;
    }

    // Apply knockback decay & airborne gravity when not zip-grappling
    if (this.state !== 'grapple_roof') {
      this.integrateKnockbackAndGravity(safeDt);
    }

    // Keep within playable USTC East Campus arena bounds
    const margin = 1.5;
    this.pos.x = clamp(this.pos.x, CAMPUS_BOUNDS.minX + margin, CAMPUS_BOUNDS.maxX - margin);
    this.pos.z = clamp(this.pos.z, CAMPUS_BOUNDS.minZ + margin, CAMPUS_BOUNDS.maxZ - margin);

    if (this.pos.y < CAMPUS_BOUNDS.minY) {
      this.applyDamage({
        amount: this.maxHp * 2,
        source: 'fall',
        attackerId: null,
        attackerName: '坠落',
        hitPoint: this.getPosition(),
      });
      return;
    }

    // Derive instantaneous velocity for animation & external lead queries
    const invDt = 1 / safeDt;
    const moveDx = this.pos.x - prevX;
    const moveDz = this.pos.z - prevZ;
    this.vel.x = moveDx * invDt;
    this.vel.z = moveDz * invDt;
    if (this.isGrounded && this.state !== 'grapple_roof') {
      this.vel.y = (this.pos.y - prevY) * invDt;
    }

    const horizSpeed = Math.hypot(this.vel.x, this.vel.z);

    // Emit subtle spatialized footsteps on stride intervals
    if (this.isGrounded && this.state !== 'grapple_roof' && horizSpeed > 0.6) {
      this.footstepDist += Math.hypot(moveDx, moveDz);
      if (this.footstepDist >= 2.15) {
        this.footstepDist = 0;
        this.events.emit('audio:footstep', {
          material: this.lastGroundMaterial,
          position: this.getPosition(),
          isPlayer: false,
        });
      }
    }

    // Sync Rapier kinematic colliders + Three.js mesh + billboard
    this.syncPhysicsColliders(false);
    this.mesh.setTransform(this.pos, this.yaw);

    const isAiming = this.state === 'engage' || (this.currentTarget !== null && this.currentTarget.alive);
    const isGrappling = this.state === 'grapple_roof';
    this.mesh.updateAnimation(
      safeDt,
      horizSpeed,
      this.isGrounded,
      isAiming,
      this.aimPitch,
      false,
      isGrappling
    );

    if (isGrappling) {
      this.mesh.setGrappleLine(this.mesh.getGrappleHandWorldPosition(), this.grappleAnchor);
    }

    this.mesh.updateBillboard(cameraPos, this.hp, this.maxHp, true);
  }

  // ==========================================================================
  // PERCEPTION & TARGET SELECTION
  // ==========================================================================

  private isHostile(entity: DamageableEntity): boolean {
    if (!entity.alive || entity.id === this.id) return false;
    if (this.team === 'ffa') return true;
    return entity.team !== this.team;
  }

  private findEntityById(id: string): DamageableEntity | undefined {
    const entities = this.getEntities();
    for (let i = 0; i < entities.length; i++) {
      if (entities[i].id === id) return entities[i];
    }
    return undefined;
  }

  private scanForTargets(): void {
    const entities = this.getEntities();
    const eye = this.getEyePosition();

    let bestVisible: DamageableEntity | null = null;
    let bestScore = -Infinity;
    let bestCoverTarget: { entity: DamageableEntity; coverPoint: Vec3 } | null = null;
    let bestCoverDist = Infinity;

    for (let i = 0; i < entities.length; i++) {
      const candidate = entities[i];
      if (!this.isHostile(candidate)) continue;

      const targetEye = candidate.getEyePosition();
      const targetPos = candidate.getPosition();
      const targetChest: Vec3 = {
        x: targetPos.x,
        y: targetPos.y + 1.12,
        z: targetPos.z,
      };

      const d = dist3D(eye, targetChest);
      if (d > this.profile.visionRange) continue;

      // Cast LOS ray to chest first, then eye if chest is obscured by parapet/window sill
      const chestLos = this.checkLineOfSight(eye, targetChest, candidate.id, d + 0.6);
      const eyeLos = chestLos.visible
        ? chestLos
        : this.checkLineOfSight(eye, targetEye, candidate.id, d + 0.6);

      if (eyeLos.visible) {
        let score = 100 - d;
        if (candidate.id === this.lastAttackerId) score += 35;
        if (candidate.id === this.currentTarget?.id) score += 15;
        // Slight preference for enemies at similar or exposed elevation
        if (targetPos.y > this.pos.y + 2.5) score += 6;

        if (score > bestScore) {
          bestScore = score;
          bestVisible = candidate;
        }
      } else if (
        eyeLos.destructibleCoverPoint &&
        d >= BOT_MIN_BOMB_RANGE &&
        d <= BOT_MAX_BOMB_RANGE &&
        d < bestCoverDist
      ) {
        bestCoverDist = d;
        bestCoverTarget = {
          entity: candidate,
          coverPoint: eyeLos.destructibleCoverPoint,
        };
      }
    }

    if (bestVisible) {
      if (!this.hadTargetLastScan || this.currentTarget?.id !== bestVisible.id) {
        this.reactionTimer = this.profile.reactionTime * randomRange(0.8, 1.15);
      }
      this.hadTargetLastScan = true;
      this.currentTarget = bestVisible;
      this.lastKnownTargetPos = bestVisible.getPosition();
      this.targetMemoryTimer = 5.5;
      this.spottedCoverPoint = null;

      if (
        this.state !== 'engage' &&
        this.state !== 'retreat' &&
        this.state !== 'grapple_roof'
      ) {
        this.setState('engage');
      }
    } else {
      this.hadTargetLastScan = false;
      this.currentTarget = null;

      if (bestCoverTarget) {
        this.lastKnownTargetPos = bestCoverTarget.entity.getPosition();
        this.spottedCoverPoint = bestCoverTarget.coverPoint;
        this.targetMemoryTimer = 4.5;
      }
    }
  }

  private checkLineOfSight(
    from: Vec3,
    to: Vec3,
    targetId: string,
    maxDist: number
  ): { visible: boolean; destructibleCoverPoint: Vec3 | null } {
    const dir = { x: to.x - from.x, y: to.y - from.y, z: to.z - from.z };
    const hit = this.physics.castRay(
      from,
      dir,
      maxDist,
      this.selfColliderHandles,
      COMBAT_RAY_GROUPS,
      false
    );

    if (!hit) {
      return { visible: false, destructibleCoverPoint: null };
    }

    if (hit.meta.entityId === targetId) {
      return { visible: true, destructibleCoverPoint: null };
    }

    // If blocked by a destructible wall/window close to the target, flag it for breaching!
    if (hit.meta.kind === 'destructible') {
      const distHitToTarget = dist3D(hit.point, to);
      if (distHitToTarget < 6.5) {
        return { visible: false, destructibleCoverPoint: hit.point };
      }
    }

    return { visible: false, destructibleCoverPoint: null };
  }

  // ==========================================================================
  // FSM STATE HANDLERS
  // ==========================================================================

  private setState(next: BotState): void {
    if (this.state === next) return;
    if (this.state === 'grapple_roof') {
      this.mesh.setGrappleLine(this.getPosition(), null);
      this.grappleTargetNode = null;
      this.grappleAttached = false;
    }
    this.state = next;
    this.stateTimer = 0;
  }

  private updatePatrol(dt: number): void {
    this.aimPitch = clamp(this.aimPitch * Math.exp(-6 * dt), -0.5, 0.5);

    // Periodically look for a dramatic rooftop grapple opportunity
    if (this.tryStartRooftopGrapple(dt)) return;

    if (this.holdTimer > 0) {
      this.holdTimer -= dt;
      // Gently scan surroundings while holding a tactical vantage point
      this.yaw = normalizeAngle(this.yaw + Math.sin(this.stateTimer * 1.4) * dt * 0.7);
      if (this.holdTimer <= 0) {
        this.chooseNextNonCombatGoal();
      }
      return;
    }

    const reached = this.followPath(dt, this.profile.moveSpeed);
    if (reached) {
      const nearest = this.nav.findNearestNode(this.pos);
      if (nearest && (nearest.kind === 'roof' || nearest.floor >= 2)) {
        // Hold elevated vantage briefly to watch over the plaza
        this.holdTimer = randomRange(1.8, 3.6);
      } else {
        this.chooseNextNonCombatGoal();
      }
    }
  }

  private updateClimbHighGround(dt: number): void {
    this.aimPitch = clamp(this.aimPitch * Math.exp(-6 * dt), -0.5, 0.5);

    // If a rooftop grapple point opens up with clear LOS, zip straight up!
    if (this.tryStartRooftopGrapple(dt)) return;

    const reached = this.followPath(dt, this.profile.moveSpeed * 1.05);
    if (reached || this.stateTimer > 18) {
      this.holdTimer = randomRange(2.2, 4.2);
      this.setState('patrol');
    }
  }

  private updateEngage(dt: number): void {
    const target = this.currentTarget;
    if (!target || !target.alive) {
      this.currentTarget = null;
      if (this.lastKnownTargetPos && this.targetMemoryTimer > 0.5) {
        // Possibly launch a straight-line demolition bomb at cover before advancing
        if (this.spottedCoverPoint) {
          this.tryThrowDemolitionBomb(this.spottedCoverPoint, true);
        } else {
          this.tryThrowDemolitionBomb(this.lastKnownTargetPos, false);
        }
        this.planPathToPosition(this.lastKnownTargetPos);
        this.setState('advance');
      } else {
        this.chooseNextNonCombatGoal();
        this.setState('patrol');
      }
      return;
    }

    const targetPos = target.getPosition();
    const targetAimPoint: Vec3 = {
      x: targetPos.x,
      y: targetPos.y + 1.28,
      z: targetPos.z,
    };
    const eye = this.getEyePosition();
    const dx = targetAimPoint.x - eye.x;
    const dy = targetAimPoint.y - eye.y;
    const dz = targetAimPoint.z - eye.z;
    const horizDist = Math.hypot(dx, dz) || 0.001;
    const dist = Math.hypot(dx, dy, dz);

    // Smoothly turn torso & aim pitch toward active target
    const desiredYaw = Math.atan2(dx, dz);
    this.yaw = lerpAngle(this.yaw, desiredYaw, dt * 11.5);
    const desiredPitch = clamp(Math.atan2(dy, horizDist), -1.05, 1.05);
    this.aimPitch = this.aimPitch + (desiredPitch - this.aimPitch) * clamp(dt * 12, 0, 1);

    // Tactical combat strafing + distance management (never stand still!)
    this.strafeSwitchTimer -= dt;
    if (this.strafeSwitchTimer <= 0) {
      this.strafeDir = -this.strafeDir;
      this.strafeSwitchTimer = randomRange(1.0, 2.2);
    }

    const fwdX = dx / horizDist;
    const fwdZ = dz / horizDist;
    const rightX = -fwdZ;
    const rightZ = fwdX;

    let moveX = rightX * this.strafeDir;
    let moveZ = rightZ * this.strafeDir;

    // Close in if very far, backpedal slightly if point-blank
    if (dist > 34) {
      moveX += fwdX * 0.65;
      moveZ += fwdZ * 0.65;
    } else if (dist < 7.5) {
      moveX -= fwdX * 0.65;
      moveZ -= fwdZ * 0.65;
    }

    const moveLen = Math.hypot(moveX, moveZ) || 1;
    const moved = this.stepHorizontalWithSafety(
      (moveX / moveLen) * this.profile.strafeSpeed * dt,
      (moveZ / moveLen) * this.profile.strafeSpeed * dt,
      true
    );
    if (!moved) {
      this.strafeDir = -this.strafeDir;
      this.strafeSwitchTimer = randomRange(0.8, 1.6);
    }

    // Check if enemy is high above on a rooftop/upper floor -> grapple up to flank!
    if (targetPos.y > this.pos.y + 3.5 && this.tryStartRooftopGrapple(dt)) {
      return;
    }

    // Check Demolition Bomb opportunity against enemies near/inside buildings or cover
    if (this.bombCooldown <= 0 && dist >= BOT_MIN_BOMB_RANGE && dist <= BOT_MAX_BOMB_RANGE) {
      const targetNode = this.nav.findNearestNode(targetPos);
      const nearStructure =
        targetPos.y > 1.8 ||
        (targetNode !== null &&
          (targetNode.buildingId !== null ||
            targetNode.kind === 'cover' ||
            targetNode.kind === 'roof'));

      if (nearStructure || Math.random() < 0.03) {
        this.tryThrowDemolitionBomb(targetPos);
      }
    }

    // Reaction delay before opening fire on fresh target acquisition
    if (this.reactionTimer > 0) {
      this.reactionTimer -= dt;
      return;
    }

    // Controlled rifle burst fire
    const yawErr = Math.abs(normalizeAngle(desiredYaw - this.yaw));
    if (yawErr < 0.42) {
      this.updateBurstFire(targetAimPoint, dist);
    }
  }

  private updateAdvance(dt: number): void {
    // If enemy is spotted hiding behind destructible cover, fire a straight-line bomb to breach it!
    if (this.spottedCoverPoint && this.bombCooldown <= 0) {
      const dCover = dist3D(this.pos, this.spottedCoverPoint);
      if (dCover >= BOT_MIN_BOMB_RANGE && dCover <= BOT_MAX_BOMB_RANGE) {
        this.tryThrowDemolitionBomb(this.spottedCoverPoint, true);
      }
    }

    // Suppress destructible cover briefly if right in front of last known target
    if (
      this.spottedCoverPoint &&
      this.fireCooldown <= 0 &&
      this.burstPauseTimer <= 0 &&
      dist3D(this.pos, this.spottedCoverPoint) < 26
    ) {
      const eye = this.getEyePosition();
      const dx = this.spottedCoverPoint.x - eye.x;
      const dy = this.spottedCoverPoint.y - eye.y;
      const dz = this.spottedCoverPoint.z - eye.z;
      const hd = Math.hypot(dx, dz) || 1;
      this.yaw = lerpAngle(this.yaw, Math.atan2(dx, dz), dt * 10);
      this.aimPitch = clamp(Math.atan2(dy, hd), -1.0, 1.0);
      this.updateBurstFire(this.spottedCoverPoint, Math.hypot(dx, dy, dz));
    }

    // Opportunistic grapple if last known enemy is on an upper floor / roof
    if (
      this.lastKnownTargetPos &&
      this.lastKnownTargetPos.y > this.pos.y + 3.0 &&
      this.tryStartRooftopGrapple(dt)
    ) {
      return;
    }

    const reached = this.followPath(dt, this.profile.moveSpeed * 1.08);
    if (reached || this.targetMemoryTimer <= 0 || this.stateTimer > 7.5) {
      this.chooseNextNonCombatGoal();
      this.setState('patrol');
    }
  }

  private updateRetreat(dt: number): void {
    const reached = this.followPath(dt, this.profile.moveSpeed * 1.12);

    // Fire defensive suppressing shots if threat is still visible while retreating
    if (this.currentTarget && this.currentTarget.alive) {
      const tPos = this.currentTarget.getPosition();
      const aimTarget = { x: tPos.x, y: tPos.y + 1.25, z: tPos.z };
      const eye = this.getEyePosition();
      const dx = aimTarget.x - eye.x;
      const dy = aimTarget.y - eye.y;
      const dz = aimTarget.z - eye.z;
      const d = Math.hypot(dx, dy, dz);
      this.aimPitch = clamp(Math.atan2(dy, Math.hypot(dx, dz) || 1), -1.0, 1.0);
      if (this.reactionTimer <= 0) {
        this.updateBurstFire(aimTarget, d);
      }
    }

    if (reached || this.stateTimer > 4.2 || this.hp >= 65) {
      if (this.currentTarget && this.currentTarget.alive && this.hp > 35) {
        this.setState('engage');
      } else {
        this.holdTimer = randomRange(1.2, 2.4);
        this.setState('patrol');
      }
    }
  }

  private enterRetreat(threatPos: Vec3): void {
    const retreatNode = this.nav.findRetreatNode(this.pos, threatPos);
    if (retreatNode) {
      this.planPathToNode(retreatNode);
    }
    this.setState('retreat');
  }

  // ==========================================================================
  // ROOFTOP GRAPPLING HOOK
  // ==========================================================================

  private tryStartRooftopGrapple(dt: number): boolean {
    if (!this.isGrounded || this.grappleCooldown > 0) return false;

    this.grappleCheckTimer -= dt;
    if (this.grappleCheckTimer > 0) return false;
    this.grappleCheckTimer = randomRange(1.4, 2.8);

    if (Math.random() > this.profile.grappleChance) return false;

    const grappleNodes = this.nav.getGrappleNodes();
    if (grappleNodes.length === 0) return false;

    const eye = this.getEyePosition();
    const candidates: NavNode[] = [];

    for (let i = 0; i < grappleNodes.length; i++) {
      const node = grappleNodes[i];
      // Must be meaningfully higher than current position and within 36m
      if (node.pos.y < this.pos.y + 2.4) continue;
      const d = dist3D(this.pos, node.pos);
      if (d < BOT_MIN_GRAPPLE_RANGE || d > BOT_MAX_GRAPPLE_RANGE) continue;
      candidates.push(node);
    }

    if (candidates.length === 0) return false;

    // Shuffle a couple of candidates so bots distribute across buildings/rooftops
    const startIdx = Math.floor(Math.random() * candidates.length);
    for (let k = 0; k < Math.min(4, candidates.length); k++) {
      const node = candidates[(startIdx + k) % candidates.length];
      const anchor: Vec3 = {
        x: node.pos.x,
        y: node.pos.y + 0.85,
        z: node.pos.z,
      };
      const dir = {
        x: anchor.x - eye.x,
        y: anchor.y - eye.y,
        z: anchor.z - eye.z,
      };
      const dist = Math.hypot(dir.x, dir.y, dir.z);

      const hit = this.physics.castRay(
        eye,
        dir,
        dist,
        this.selfColliderHandles,
        GRAPPLE_LOS_GROUPS,
        true
      );

      // Clear line of sight if nothing blocks before anchor (or only hits parapet rim near anchor)
      const losClear = !hit || hit.distance >= dist - 2.8;
      if (!losClear) continue;

      this.beginGrapple(node, anchor, dist);
      return true;
    }

    return false;
  }

  private beginGrapple(node: NavNode, anchor: Vec3, dist: number): void {
    this.grappleStart = { ...this.pos };
    this.grappleAnchor = anchor;
    this.grappleTargetNode = node;
    this.grappleElapsed = 0;
    this.grappleDuration = clamp(dist / 20.5, 0.55, 2.15);
    this.grappleAttached = false;
    this.isGrounded = false;
    this.knockbackVel = { x: 0, y: 0, z: 0 };

    this.setState('grapple_roof');

    const eye = this.getEyePosition();
    this.events.emit('audio:grapple', {
      phase: 'fire',
      position: eye,
    });
    this.mesh.setGrappleLine(this.mesh.getGrappleHandWorldPosition(), this.grappleAnchor);
  }

  private updateGrappleRoof(dt: number): void {
    this.grappleElapsed += dt;

    if (!this.grappleAttached && this.grappleElapsed >= 0.1) {
      this.grappleAttached = true;
      this.events.emit('audio:grapple', {
        phase: 'attach',
        position: this.grappleAnchor,
      });
    }

    const t = clamp(this.grappleElapsed / this.grappleDuration, 0, 1);
    // Crisp slingshot ease that climbs smoothly over building parapets
    const horizT = t * t * (3 - 2 * t);
    const vertT = Math.pow(t, 0.78);

    const targetPos = this.grappleTargetNode
      ? this.grappleTargetNode.pos
      : this.grappleAnchor;

    const totalDist = dist3D(this.grappleStart, targetPos);
    const parapetClearanceArc = Math.sin(t * Math.PI) * clamp(totalDist * 0.11, 1.35, 3.0);

    const nextX = this.grappleStart.x + (targetPos.x - this.grappleStart.x) * horizT;
    const nextZ = this.grappleStart.z + (targetPos.z - this.grappleStart.z) * horizT;
    const nextY =
      this.grappleStart.y +
      (targetPos.y - this.grappleStart.y) * vertT +
      parapetClearanceArc;

    // Face grapple anchor & pitch upward dramatically
    const dx = this.grappleAnchor.x - this.pos.x;
    const dy = this.grappleAnchor.y - (this.pos.y + PLAYER_EYE_HEIGHT);
    const dz = this.grappleAnchor.z - this.pos.z;
    const hd = Math.hypot(dx, dz) || 1;
    this.yaw = lerpAngle(this.yaw, Math.atan2(dx, dz), dt * 12);
    this.aimPitch = clamp(Math.atan2(dy, hd), -0.4, 1.05);

    this.pos.x = nextX;
    this.pos.y = nextY;
    this.pos.z = nextZ;

    if (t >= 1) {
      this.finishGrapple();
    }
  }

  private finishGrapple(): void {
    this.mesh.setGrappleLine(this.getPosition(), null);
    this.events.emit('audio:grapple', {
      phase: 'detach',
      position: this.getPosition(),
    });

    // Snap only if roof/floor surface actually exists here (if bombed out, drop naturally!)
    const roofHit = this.physics.castRay(
      { x: this.pos.x, y: this.pos.y + 1.2, z: this.pos.z },
      { x: 0, y: -1, z: 0 },
      2.6,
      this.selfColliderHandles,
      GROUND_RAY_GROUPS,
      true
    );
    if (roofHit) {
      this.pos.y = roofHit.point.y;
      this.lastGroundMaterial = roofHit.meta.material;
      this.isGrounded = true;
      this.vel.y = 0;
    } else {
      this.isGrounded = false;
      this.vel.y = 0;
    }
    this.grappleCooldown = randomRange(
      this.profile.grappleCooldownMin,
      this.profile.grappleCooldownMax
    );
    this.grappleTargetNode = null;
    this.grappleAttached = false;
    this.path = [];
    this.pathIndex = 0;

    if (this.currentTarget && this.currentTarget.alive) {
      this.setState('engage');
    } else {
      this.holdTimer = randomRange(2.0, 4.0);
      this.setState('patrol');
    }
  }

  // ==========================================================================
  // COMBAT: BURST RIFLE FIRE & DEMOLITION BOMB LAUNCH
  // ==========================================================================

  private updateBurstFire(targetPoint: Vec3, targetDist: number): void {
    if (this.burstPauseTimer > 0 || this.fireCooldown > 0) return;

    if (this.burstRemaining <= 0) {
      const minB = this.profile.burstSizeMin;
      const maxB = this.profile.burstSizeMax;
      this.burstRemaining = Math.floor(randomRange(minB, maxB + 0.99));
    }

    this.fireRifleShot(targetPoint, targetDist);
    this.burstRemaining--;
    this.fireCooldown = 1 / this.profile.fireRate;

    if (this.burstRemaining <= 0) {
      this.burstPauseTimer = randomRange(
        this.profile.burstPauseMin,
        this.profile.burstPauseMax
      );
    }
  }

  private fireRifleShot(targetPoint: Vec3, targetDist: number): void {
    this.mesh.setTransform(this.pos, this.yaw);
    const eye = this.getEyePosition();
    const muzzle = this.mesh.getMuzzleWorldPosition();

    // Base direction from eye to target
    const rawDx = targetPoint.x - eye.x;
    const rawDy = targetPoint.y - eye.y;
    const rawDz = targetPoint.z - eye.z;
    const rawLen = Math.hypot(rawDx, rawDy, rawDz) || 1;
    let dx = rawDx / rawLen;
    let dy = rawDy / rawLen;
    let dz = rawDz / rawLen;

    // Difficulty-calibrated angular spread (slightly tighter at close range)
    const distScale = clamp(0.75 + targetDist / 60, 0.75, 1.35);
    const spread = this.profile.aimSpread * distScale;
    dx += (Math.random() - 0.5) * 2 * spread;
    dy += (Math.random() - 0.5) * 2 * spread * 0.85;
    dz += (Math.random() - 0.5) * 2 * spread;

    const norm = Math.hypot(dx, dy, dz) || 1;
    const dir: Vec3 = { x: dx / norm, y: dy / norm, z: dz / norm };

    const maxRange = WEAPONS.rifle.range;
    const hit = this.physics.castRay(
      eye,
      dir,
      maxRange,
      this.selfColliderHandles,
      COMBAT_RAY_GROUPS,
      false
    );

    const endPoint: Vec3 = hit
      ? hit.point
      : {
          x: eye.x + dir.x * maxRange,
          y: eye.y + dir.y * maxRange,
          z: eye.z + dir.z * maxRange,
        };

    // Emit realistic muzzle flash, tracer, gunshot audio, and animate rifle recoil
    this.mesh.triggerFireRecoil();
    this.events.emit('vfx:muzzleFlash', { position: muzzle, direction: dir });
    this.events.emit('vfx:tracer', {
      from: muzzle,
      to: endPoint,
      color: this.team === 'blue' ? 0x7dd3fc : 0xffbe55,
    });
    this.events.emit('audio:gunshot', {
      weapon: 'rifle',
      position: muzzle,
      isPlayer: false,
    });

    if (!hit) return;

    const meta = hit.meta;
    if ((meta.kind === 'player' || meta.kind === 'bot') && meta.entityId) {
      const victim = this.findEntityById(meta.entityId);
      if (victim && victim.alive && this.isHostile(victim)) {
        const isHeadshot = Boolean(meta.isHead);
        const dmg = Math.round(
          this.profile.damagePerShot * (isHeadshot ? BOT_HEADSHOT_MULT : 1.0)
        );
        victim.applyDamage({
          amount: dmg,
          source: 'rifle',
          attackerId: this.id,
          attackerName: this.name,
          hitPoint: hit.point,
          impulse: {
            x: dir.x * 28,
            y: dir.y * 12,
            z: dir.z * 28,
          },
          isHeadshot,
        });
      }

      this.events.emit('vfx:bulletImpact', {
        point: hit.point,
        normal: hit.normal,
        material: meta.material,
        isEntity: true,
      });
      return;
    }

    if (meta.kind === 'destructible' && meta.destructibleId) {
      const structDamage =
        this.profile.damagePerShot * WEAPONS.rifle.structuralDamageMultiplier;
      this.destructionSystem.damagePiece(
        meta.destructibleId,
        structDamage,
        hit.point,
        this.id,
        this.name,
        {
          x: dir.x * WEAPONS.rifle.impulse * 0.6,
          y: dir.y * WEAPONS.rifle.impulse * 0.6,
          z: dir.z * WEAPONS.rifle.impulse * 0.6,
        }
      );
      this.events.emit('vfx:bulletImpact', {
        point: hit.point,
        normal: hit.normal,
        material: meta.material,
        isEntity: false,
      });
      this.events.emit('audio:impact', {
        material: meta.material,
        position: hit.point,
        intensity: 0.45,
      });
      return;
    }

    if (meta.kind === 'tree' && meta.treeId && this.treeSystem) {
      this.treeSystem.damageTree(
        meta.treeId,
        this.profile.damagePerShot * 1.4,
        hit.point,
        this.id,
        this.name,
        dir
      );
    }

    if (meta.kind === 'debris') {
      const col = this.physics.getCollider(hit.colliderHandle);
      const body = col?.parent();
      if (body && body.isValid() && body.isDynamic()) {
        body.wakeUp();
        body.applyImpulse(
          { x: dir.x * 35, y: dir.y * 35 + 8, z: dir.z * 35 },
          true
        );
      }
    }

    this.events.emit('vfx:bulletImpact', {
      point: hit.point,
      normal: hit.normal,
      material: meta.material,
      isEntity: false,
    });
  }

  private tryThrowDemolitionBomb(targetPos: Vec3, isExactAimPoint = false): boolean {
    if (this.bombCooldown > 0) return false;

    const eye = this.getEyePosition();
    const aimPoint: Vec3 = {
      x: targetPos.x,
      y: isExactAimPoint ? targetPos.y : targetPos.y + 0.9,
      z: targetPos.z,
    };

    const rawDx = aimPoint.x - eye.x;
    const rawDy = aimPoint.y - eye.y;
    const rawDz = aimPoint.z - eye.z;
    const rawDist = Math.hypot(rawDx, rawDy, rawDz);
    if (rawDist < BOT_MIN_BOMB_RANGE * 0.85 || rawDist > BOT_MAX_BOMB_RANGE + 4) {
      return false;
    }

    const rawDirX = rawDx / rawDist;
    const rawDirY = rawDy / rawDist;
    const rawDirZ = rawDz / rawDist;

    // Spawn slightly ahead of bot's eye along aim line so it clears own collider cleanly
    const origin: Vec3 = {
      x: eye.x + rawDirX * 0.65,
      y: eye.y + rawDirY * 0.65,
      z: eye.z + rawDirZ * 0.65,
    };

    // Straight-line unit vector directly from launch origin to target/cover point (zero gravity/arc)
    const toX = aimPoint.x - origin.x;
    const toY = aimPoint.y - origin.y;
    const toZ = aimPoint.z - origin.z;
    const toLen = Math.hypot(toX, toY, toZ);
    if (toLen < 1.5) return false;

    const dirX = toX / toLen;
    const dirY = toY / toLen;
    const dirZ = toZ / toLen;

    // Verify immediate 2.2m launch clearance so the bot doesn't bomb its own doorway
    const clearanceHit = this.physics.castRay(
      origin,
      { x: dirX, y: dirY, z: dirZ },
      2.2,
      this.selfColliderHandles,
      OBSTACLE_RAY_GROUPS,
      true
    );
    if (clearanceHit) return false;

    const speed = BOMB_CONFIG.THROW_SPEED;
    this.launchBomb(
      origin,
      { x: dirX * speed, y: dirY * speed, z: dirZ * speed },
      this.id,
      this.name,
      this.team
    );
    this.bombCooldown = randomRange(
      this.profile.bombCooldownMin,
      this.profile.bombCooldownMax
    );
    return true;
  }

  // ==========================================================================
  // NAVIGATION & SMOOTH 3D STAIR / FLOOR LOCOMOTION
  // ==========================================================================

  private chooseNextNonCombatGoal(): void {
    // 35% chance to deliberately take 2F/3F/Rooftop high ground via stairs
    const currentNode = this.nav.findNearestNode(this.pos);
    const highNodes = this.nav.getHighGroundNodes();
    if (
      highNodes.length > 0 &&
      Math.random() < 0.35 &&
      (!currentNode || currentNode.floor < 2)
    ) {
      const target = highNodes[Math.floor(Math.random() * highNodes.length)];
      if (target && this.planPathToNode(target)) {
        this.setState('climb_high_ground');
        return;
      }
    }

    this.pickPatrolDestination();
    if (this.path.length === 0) {
      this.holdTimer = 1.0;
    }
  }

  private pickPatrolDestination(): void {
    const startNode = this.nav.findNearestNode(this.pos);
    if (!startNode) {
      this.path = [];
      this.pathIndex = 0;
      return;
    }

    // Try a few random distant waypoints to keep bots flowing across plaza & buildings
    for (let attempt = 0; attempt < 5; attempt++) {
      const goal = this.nav.getRandomNode(
        (n) => n.id !== startNode.id && dist3D(n.pos, this.pos) > 8
      );
      if (!goal) break;

      const found = this.nav.findPath(startNode.id, goal.id);
      if (found.length > 1) {
        this.path = found;
        this.pathIndex = 1;
        this.stuckTimer = 0;
        this.lastProgressPos = { ...this.pos };
        return;
      }
    }

    const fallback = this.nav.getRandomNode((n) => n.id !== startNode.id);
    if (fallback) {
      const found = this.nav.findPath(startNode.id, fallback.id);
      this.path = found;
      this.pathIndex = found.length > 1 ? 1 : 0;
    }
  }

  private planPathToNode(goalNode: NavNode): boolean {
    const startNode = this.nav.findNearestNode(this.pos);
    if (!startNode) return false;
    const found = this.nav.findPath(startNode.id, goalNode.id);
    if (found.length === 0) return false;

    this.path = found;
    this.pathIndex = found.length > 1 ? 1 : 0;
    this.stuckTimer = 0;
    this.lastProgressPos = { ...this.pos };
    return true;
  }

  private planPathToPosition(targetPos: Vec3): boolean {
    const goal = this.nav.findNearestNode(targetPos);
    if (!goal) return false;
    return this.planPathToNode(goal);
  }

  /**
   * Advances along the active A* path smoothly across 1F, 2F, 3F, stairs, and roofs.
   * Returns `true` when the path destination has been reached.
   */
  private followPath(dt: number, speed: number): boolean {
    if (this.path.length === 0 || this.pathIndex >= this.path.length) {
      return true;
    }

    const wp = this.path[this.pathIndex];
    const prevWp = this.pathIndex > 0 ? this.path[this.pathIndex - 1] : null;
    const dx = wp.pos.x - this.pos.x;
    const dz = wp.pos.z - this.pos.z;
    const dy = wp.pos.y - this.pos.y;
    const horizDist = Math.hypot(dx, dz);

    const isStairLeg =
      wp.kind === 'stair' || (prevWp !== null && prevWp.kind === 'stair');
    const arriveRadius = isStairLeg ? 0.72 : 1.05;

    if (horizDist <= arriveRadius && Math.abs(dy) <= 1.45) {
      this.pathIndex++;
      this.stuckTimer = 0;
      this.lastProgressPos = { ...this.pos };
      return this.pathIndex >= this.path.length;
    }

    // Soft bot-to-bot separation so teammates/enemies never overlap in hallways
    let sepX = 0;
    let sepZ = 0;
    const entities = this.getEntities();
    for (let i = 0; i < entities.length; i++) {
      const other = entities[i];
      if (!other.alive || other.id === this.id) continue;
      const oPos = other.getPosition();
      if (Math.abs(oPos.y - this.pos.y) > 1.5) continue;
      const ox = this.pos.x - oPos.x;
      const oz = this.pos.z - oPos.z;
      const od = Math.hypot(ox, oz);
      if (od > 0.01 && od < 1.35) {
        const push = (1.35 - od) / 1.35;
        sepX += (ox / od) * push * 0.65;
        sepZ += (oz / od) * push * 0.65;
      }
    }

    const dirX = horizDist > 0.001 ? dx / horizDist : 0;
    const dirZ = horizDist > 0.001 ? dz / horizDist : 0;

    let moveX = dirX + sepX;
    let moveZ = dirZ + sepZ;
    const moveNorm = Math.hypot(moveX, moveZ) || 1;
    moveX /= moveNorm;
    moveZ /= moveNorm;

    // Face direction of travel when not actively aiming at a threat
    if (!this.currentTarget) {
      this.yaw = lerpAngle(this.yaw, Math.atan2(dirX, dirZ), dt * 9.5);
    }

    const stepLen = Math.min(speed * dt, Math.max(0.05, horizDist + 0.1));
    this.stepHorizontalWithSafety(moveX * stepLen, moveZ * stepLen, false, isStairLeg ? wp.pos.y : null);

    // Stuck recovery: detect blocked doorways / rubble piles and re-route cleanly
    this.stuckTimer += dt;
    if (this.stuckTimer >= 1.5) {
      const progress = dist3D(this.pos, this.lastProgressPos);
      this.stuckTimer = 0;
      this.lastProgressPos = { ...this.pos };
      if (progress < 0.4) {
        this.pickPatrolDestination();
      }
    }

    return false;
  }

  /**
   * Moves horizontally with wall-sliding, destructible-door breaching, ledge guard
   * (when strafing on high ground), and downward ground raycast height snapping.
   */
  private stepHorizontalWithSafety(
    stepX: number,
    stepZ: number,
    avoidDropoffs: boolean,
    stairTargetY: number | null = null
  ): boolean {
    const stepLen = Math.hypot(stepX, stepZ);
    if (stepLen < 1e-5) {
      this.snapVerticalGround(stairTargetY);
      return true;
    }

    let finalDx = stepX;
    let finalDz = stepZ;

    // Waist-height obstacle probe
    const dirX = stepX / stepLen;
    const dirZ = stepZ / stepLen;
    const probeOrigin: Vec3 = { x: this.pos.x, y: this.pos.y + 0.92, z: this.pos.z };
    const probeHit = this.physics.castRay(
      probeOrigin,
      { x: dirX, y: 0, z: dirZ },
      BOT_BODY_RADIUS + stepLen + 0.25,
      this.selfColliderHandles,
      OBSTACLE_RAY_GROUPS,
      true
    );

    if (probeHit) {
      // If blocked by a destructible door/window/prop, chip it open!
      if (probeHit.meta.kind === 'destructible' && probeHit.meta.destructibleId) {
        if (this.fireCooldown <= 0) {
          this.destructionSystem.damagePiece(
            probeHit.meta.destructibleId,
            32,
            probeHit.point,
            this.id,
            this.name,
            { x: dirX * 90, y: 15, z: dirZ * 90 }
          );
          this.fireCooldown = 0.28;
        }
      }

      // Slide cleanly along obstacle tangent
      const nx = probeHit.normal.x;
      const nz = probeHit.normal.z;
      const dot = finalDx * nx + finalDz * nz;
      if (dot < 0) {
        finalDx -= nx * dot;
        finalDz -= nz * dot;
      }

      // Verify slide direction isn't also blocked
      const slideLen = Math.hypot(finalDx, finalDz);
      if (slideLen < 0.004) {
        this.snapVerticalGround(stairTargetY);
        return false;
      }
      const secondHit = this.physics.castRay(
        probeOrigin,
        { x: finalDx / slideLen, y: 0, z: finalDz / slideLen },
        BOT_BODY_RADIUS + slideLen + 0.12,
        this.selfColliderHandles,
        OBSTACLE_RAY_GROUPS,
        true
      );
      if (secondHit) {
        this.snapVerticalGround(stairTargetY);
        return false;
      }
    }

    const candidateX = this.pos.x + finalDx;
    const candidateZ = this.pos.z + finalDz;

    // When strafing in combat on elevated floors/rooftops, don't blindly sidestep off ledges
    if (avoidDropoffs && this.isGrounded && this.pos.y > 1.5) {
      const ledgeProbe = this.physics.castRay(
        { x: candidateX, y: this.pos.y + 0.8, z: candidateZ },
        { x: 0, y: -1, z: 0 },
        2.3,
        this.selfColliderHandles,
        GROUND_RAY_GROUPS,
        true
      );
      if (!ledgeProbe || this.pos.y - ledgeProbe.point.y > 1.2) {
        return false;
      }
    }

    this.pos.x = candidateX;
    this.pos.z = candidateZ;

    this.snapVerticalGround(stairTargetY);
    return true;
  }

  private snapVerticalGround(stairTargetY: number | null): void {
    if (!this.isGrounded && this.vel.y > 0.25) return;

    const rayOrigin: Vec3 = {
      x: this.pos.x,
      y: this.pos.y + 1.05,
      z: this.pos.z,
    };
    const hit = this.physics.castRay(
      rayOrigin,
      { x: 0, y: -1, z: 0 },
      2.65,
      this.selfColliderHandles,
      GROUND_RAY_GROUPS,
      true
    );

    if (hit) {
      const groundY = hit.point.y;
      const deltaY = groundY - this.pos.y;
      this.lastGroundMaterial = hit.meta.material;

      if (deltaY >= -0.9 && deltaY <= 0.98) {
        // Smooth stair ascent/descent with zero floor clipping
        if (deltaY > 0) {
          this.pos.y = groundY;
        } else {
          this.pos.y = this.pos.y + deltaY * 0.55;
          if (Math.abs(this.pos.y - groundY) < 0.04) {
            this.pos.y = groundY;
          }
        }
        this.isGrounded = true;
        this.vel.y = 0;
        return;
      }
    }

    // Gentle stair seam fallback ONLY while actively traversing a stairwell edge
    if (stairTargetY !== null && Math.abs(stairTargetY - this.pos.y) < 2.2) {
      this.pos.y += clamp(stairTargetY - this.pos.y, -0.25, 0.25);
      this.isGrounded = true;
      this.vel.y = 0;
      return;
    }

    // Otherwise floor disappeared (e.g. bombed-out slab or stepped off ledge) -> fall naturally!
    this.isGrounded = false;
  }

  private snapToGroundImmediate(): void {
    const hit = this.physics.castRay(
      { x: this.pos.x, y: this.pos.y + 1.5, z: this.pos.z },
      { x: 0, y: -1, z: 0 },
      6.0,
      this.selfColliderHandles,
      GROUND_RAY_GROUPS,
      true
    );
    if (hit) {
      this.pos.y = hit.point.y;
      this.lastGroundMaterial = hit.meta.material;
      this.isGrounded = true;
      this.vel.y = 0;
    }
  }

  private integrateKnockbackAndGravity(dt: number): void {
    // Integrate horizontal knockback with damping
    const kbSpeed = Math.hypot(this.knockbackVel.x, this.knockbackVel.z);
    if (kbSpeed > 0.05) {
      this.stepHorizontalWithSafety(
        this.knockbackVel.x * dt,
        this.knockbackVel.z * dt,
        false
      );
      const damp = Math.exp((this.isGrounded ? -6.5 : -1.8) * dt);
      this.knockbackVel.x *= damp;
      this.knockbackVel.z *= damp;
    } else {
      this.knockbackVel.x = 0;
      this.knockbackVel.z = 0;
    }

    // Airborne gravity & landing detection
    if (!this.isGrounded) {
      this.vel.y += PLAYER_GRAVITY * dt;
      const drop = this.vel.y * dt;
      const nextY = this.pos.y + drop;

      if (this.vel.y <= 0) {
        const probeDist = Math.abs(drop) + 0.75;
        const hit = this.physics.castRay(
          { x: this.pos.x, y: this.pos.y + 0.45, z: this.pos.z },
          { x: 0, y: -1, z: 0 },
          probeDist,
          this.selfColliderHandles,
          GROUND_RAY_GROUPS,
          true
        );

        if (hit && nextY <= hit.point.y + 0.04) {
          const impactSpeed = -this.vel.y;
          this.pos.y = hit.point.y;
          this.vel.y = 0;
          this.isGrounded = true;
          this.lastGroundMaterial = hit.meta.material;

          if (impactSpeed > FALL_DAMAGE_MIN_SPEED) {
            const fallDmg = Math.round(
              (impactSpeed - FALL_DAMAGE_MIN_SPEED) * FALL_DAMAGE_SCALE
            );
            if (fallDmg > 0) {
              this.applyDamage({
                amount: fallDmg,
                source: 'fall',
                attackerId: null,
                attackerName: '坠落',
                hitPoint: this.getPosition(),
              });
            }
          }
          return;
        }
      }

      this.pos.y = nextY;
    }
  }

  // ==========================================================================
  // PHYSICS SYNC, DEATH, RESPAWN & DISPOSAL
  // ==========================================================================

  private syncPhysicsColliders(immediateTeleport: boolean): void {
    const bodyPos: Vec3 = this.alive
      ? { x: this.pos.x, y: this.pos.y + BOT_BODY_CENTER_OFFSET, z: this.pos.z }
      : { x: this.pos.x, y: BOT_DEAD_PARK_Y, z: this.pos.z };
    const headPos: Vec3 = this.alive
      ? { x: this.pos.x, y: this.pos.y + BOT_HEAD_CENTER_OFFSET, z: this.pos.z }
      : { x: this.pos.x, y: BOT_DEAD_PARK_Y, z: this.pos.z };

    if (this.bodyRigid.isValid()) {
      if (immediateTeleport) {
        this.bodyRigid.setTranslation(bodyPos, true);
      }
      this.bodyRigid.setNextKinematicTranslation(bodyPos);
    }

    if (this.headRigid.isValid()) {
      if (immediateTeleport) {
        this.headRigid.setTranslation(headPos, true);
      }
      this.headRigid.setNextKinematicTranslation(headPos);
    }
  }

  private die(info: DamageInfo, attackerTeam: TeamId): void {
    this.alive = false;
    this.hp = 0;
    this.respawnTimer = BOT_DEATH_RESPAWN_TIME;
    this.currentTarget = null;
    this.lastKnownTargetPos = null;
    this.spottedCoverPoint = null;
    this.path = [];
    this.pathIndex = 0;
    this.vel = { x: 0, y: 0, z: 0 };
    this.knockbackVel = { x: 0, y: 0, z: 0 };
    this.mesh.setGrappleLine(this.getPosition(), null);

    if (this.bodyCollider.isValid()) this.bodyCollider.setEnabled(false);
    if (this.headCollider.isValid()) this.headCollider.setEnabled(false);
    this.syncPhysicsColliders(true);

    this.events.emit('combat:kill', {
      victimId: this.id,
      victimName: this.name,
      victimTeam: this.team,
      attackerId: info.attackerId,
      attackerName: info.attackerName,
      attackerTeam,
      source: info.source,
      isHeadshot: Boolean(info.isHeadshot),
      position: this.getPosition(),
    });
  }

  private respawn(): void {
    const enemies = this.getEntities()
      .filter((e) => e.alive && e.id !== this.id && this.isHostile(e))
      .map((e) => e.getPosition());

    const spawn = this.getSpawnPoint(this.team, enemies);
    this.pos = { x: spawn.pos.x, y: spawn.pos.y, z: spawn.pos.z };
    this.lastProgressPos = { ...this.pos };
    this.yaw = spawn.yaw;
    this.aimPitch = 0;
    this.vel = { x: 0, y: 0, z: 0 };
    this.knockbackVel = { x: 0, y: 0, z: 0 };
    this.hp = this.maxHp;
    this.alive = true;
    this.isGrounded = true;
    this.spawnProtectionTimer = 1.0;
    this.timeSinceDamaged = 10;
    this.burstRemaining = 0;
    this.fireCooldown = 0.25;
    this.burstPauseTimer = 0;
    this.state = 'patrol';
    this.stateTimer = 0;
    this.holdTimer = 0;

    if (this.bodyCollider.isValid()) this.bodyCollider.setEnabled(true);
    if (this.headCollider.isValid()) this.headCollider.setEnabled(true);

    this.snapToGroundImmediate();
    this.syncPhysicsColliders(true);
    this.mesh.setTransform(this.pos, this.yaw);
    this.pickPatrolDestination();
    if (this.path.length === 0) {
      this.holdTimer = 1.0;
    }
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.alive = false;
    this.mesh.setGrappleLine(this.getPosition(), null);
    this.physics.removeBody(this.bodyHandle);
    this.physics.removeBody(this.headBodyHandle);
    this.mesh.dispose();
  }
}
