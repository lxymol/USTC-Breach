import * as THREE from 'three';
import {
  BOMB_CONFIG,
  CAMPUS_BOUNDS,
  COLLISION_GROUP,
  makeCollisionGroups,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type {
  DamageableEntity,
  IDestructionSystem,
  ITreeSystem,
  SkillHUDState,
  TeamId,
  Vec3,
} from '../core/types';
import type { PlayerController } from './PlayerController';

/**
 * Extensible tactical skill contract. Future skills (EMP, Flashbang, Barrier, Drone)
 * implement ISkill and register cleanly on SkillSystem.
 */
export interface ISkill {
  readonly id: string;
  readonly name: string;
  readonly cooldown: number;
  readonly maxCharges: number;
  charges: number;
  remainingCooldown: number;
  canActivate(): boolean;
  activate(): boolean;
  update(dt: number): void;
  getHUDState(): SkillHUDState;
  reset(): void;
}

export interface SkillSystemOptions {
  player: PlayerController;
  physics: PhysicsWorld;
  camera: THREE.PerspectiveCamera;
  scene: THREE.Scene;
  events: EventBus;
  destructionSystem: IDestructionSystem;
  treeSystem?: ITreeSystem;
  getEntities: () => DamageableEntity[];
}

interface ActiveBombProjectile {
  id: string;
  ownerId: string;
  ownerName: string;
  team: TeamId;
  pos: THREE.Vector3;
  prevPos: THREE.Vector3;
  vel: THREE.Vector3;
  age: number;
  trailTimer: number;
  excludeHandles: Set<number>;
  mesh: THREE.Group;
  ledMat: THREE.MeshBasicMaterial;
  light: THREE.PointLight;
}

const BOMB_SWEPT_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.PROJECTILE,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.PLAYER |
    COLLISION_GROUP.BOT |
    COLLISION_GROUP.DEBRIS |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE
);

const SELF_DAMAGE_FACTOR = 0.55;
const AIRBURST_MIN_AGE = 0.14;

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

/**
 * Multi-charge Demolition Bomb skill (`Q` / `G`):
 * Launches a high-explosive structural breaching bomb, or remotely air-bursts an
 * in-flight player bomb when pressed a second time!
 */
export class DemolitionBombSkill implements ISkill {
  readonly id = 'bomb';
  readonly name = BOMB_CONFIG.NAME;
  readonly cooldown = BOMB_CONFIG.COOLDOWN;
  readonly maxCharges = BOMB_CONFIG.MAX_CHARGES;
  charges: number = BOMB_CONFIG.MAX_CHARGES;
  remainingCooldown = 0;

  private readonly host: SkillSystem;
  private readonly player: PlayerController;

  constructor(host: SkillSystem, player: PlayerController) {
    this.host = host;
    this.player = player;
  }

  canActivate(): boolean {
    if (!this.player.alive) return false;
    return this.charges > 0 || this.host.hasInFlightBombForOwner(this.player.id, AIRBURST_MIN_AGE);
  }

  activate(): boolean {
    if (!this.player.alive) return false;

    // Pressing Q/G again while own bomb is mid-air triggers tactical remote air-burst!
    if (this.host.detonateOwnerInFlightBomb(this.player.id, AIRBURST_MIN_AGE)) {
      return true;
    }

    if (this.charges <= 0) return false;

    const launched = this.host.launchPlayerBomb();
    if (!launched) return false;

    const wasFull = this.charges === this.maxCharges;
    this.charges = Math.max(0, this.charges - 1);
    if (wasFull && this.charges < this.maxCharges) {
      this.remainingCooldown = this.cooldown;
    }
    return true;
  }

  update(dt: number): void {
    if (dt <= 0) return;
    if (this.charges < this.maxCharges) {
      this.remainingCooldown -= dt;
      if (this.remainingCooldown <= 0) {
        this.charges = Math.min(this.maxCharges, this.charges + 1);
        this.remainingCooldown = this.charges < this.maxCharges ? this.cooldown : 0;
      }
    } else {
      this.remainingCooldown = 0;
    }
  }

  getHUDState(): SkillHUDState {
    return {
      name: this.name,
      charges: this.charges,
      maxCharges: this.maxCharges,
      cooldownRemaining: this.charges < this.maxCharges ? Math.max(0, this.remainingCooldown) : 0,
      cooldownTotal: this.cooldown,
      ready: this.charges > 0,
    };
  }

  reset(): void {
    this.charges = this.maxCharges;
    this.remainingCooldown = 0;
  }
}

/**
 * Extensible tactical skill orchestrator and Demolition Bomb projectile physics simulator.
 * Handles swept anti-tunneling bomb collision, structural building demolition, radial debris
 * blast launch, falloff entity damage + knockback, and reusable `spawnBomb(...)` for AI bots.
 */
export class SkillSystem {
  private readonly player: PlayerController;
  private readonly physics: PhysicsWorld;
  private readonly camera: THREE.PerspectiveCamera;
  private readonly scene: THREE.Scene;
  private readonly events: EventBus;
  private destructionSystem: IDestructionSystem;
  private treeSystem: ITreeSystem | null;
  private getEntities: () => DamageableEntity[];

  private readonly skills = new Map<string, ISkill>();
  private readonly primarySkill: DemolitionBombSkill;
  private readonly activeBombs: ActiveBombProjectile[] = [];
  private bombCounter = 0;
  private inputEnabled = true;

  // Shared immutable bomb geometries/materials for lean GPU footprint
  private readonly bodyGeo = new THREE.CylinderGeometry(0.105, 0.115, 0.28, 10);
  private readonly capGeo = new THREE.CylinderGeometry(0.125, 0.125, 0.045, 10);
  private readonly coreRingGeo = new THREE.TorusGeometry(0.118, 0.022, 8, 16);
  private readonly finGeo = new THREE.BoxGeometry(0.02, 0.12, 0.09);
  private readonly steelMat = new THREE.MeshStandardMaterial({
    color: 0x222730,
    roughness: 0.38,
    metalness: 0.82,
  });
  private readonly hazardCapMat = new THREE.MeshStandardMaterial({
    color: 0x8a2c1c,
    roughness: 0.45,
    metalness: 0.4,
  });

  // Scratch vectors
  private readonly tmpCamPos = new THREE.Vector3();
  private readonly tmpCamDir = new THREE.Vector3();
  private readonly tmpHandPos = new THREE.Vector3();
  private readonly tmpNextPos = new THREE.Vector3();
  private readonly tmpStepDir = new THREE.Vector3();

  private readonly onKeyDownBound: (e: KeyboardEvent) => void;
  private disposed = false;

  constructor(options: SkillSystemOptions) {
    this.player = options.player;
    this.physics = options.physics;
    this.camera = options.camera;
    this.scene = options.scene;
    this.events = options.events;
    this.destructionSystem = options.destructionSystem;
    this.treeSystem = options.treeSystem ?? null;
    this.getEntities = options.getEntities;

    this.primarySkill = new DemolitionBombSkill(this, this.player);
    this.registerSkill(this.primarySkill);

    this.onKeyDownBound = this.handleKeyDown.bind(this);
    if (typeof window !== 'undefined') {
      window.addEventListener('keydown', this.onKeyDownBound);
    }
  }

  // ==========================================================================
  // SKILL REGISTRY & INPUT
  // ==========================================================================

  registerSkill(skill: ISkill): void {
    this.skills.set(skill.id, skill);
  }

  getSkill(id: string): ISkill | undefined {
    return this.skills.get(id);
  }

  activateSkill(id = 'bomb'): boolean {
    const skill = this.skills.get(id);
    if (!skill) return false;
    return skill.activate();
  }

  setInputEnabled(enabled: boolean): void {
    this.inputEnabled = enabled;
  }

  private handleKeyDown(e: KeyboardEvent): void {
    if (!this.inputEnabled || !this.player.alive || e.repeat) return;
    if (e.code === 'KeyQ' || e.code === 'KeyG') {
      this.primarySkill.activate();
    }
  }

  // ==========================================================================
  // BOMB SPAWNING (PLAYER & REUSABLE AI BOT API)
  // ==========================================================================

  /**
   * Launches a Demolition Bomb from the player's viewpoint along a crisp parabolic arc.
   */
  launchPlayerBomb(): boolean {
    if (!this.player.alive) return false;

    this.camera.updateMatrixWorld(true);
    this.camera.getWorldPosition(this.tmpCamPos);
    this.camera.getWorldDirection(this.tmpCamDir).normalize();

    const eye = this.player.getEyePosition();
    this.player.getLeftHandWorldPosition(this.tmpHandPos);
    // Start slightly in front of eye/left-hand so it never clips player or nearby wall
    const origin: Vec3 = {
      x: eye.x * 0.65 + this.tmpHandPos.x * 0.35 + this.tmpCamDir.x * 0.55,
      y: eye.y * 0.72 + this.tmpHandPos.y * 0.28 + this.tmpCamDir.y * 0.45,
      z: eye.z * 0.65 + this.tmpHandPos.z * 0.35 + this.tmpCamDir.z * 0.55,
    };

    const pVel = this.player.getVelocity();
    const velocity: Vec3 = {
      x: this.tmpCamDir.x * BOMB_CONFIG.THROW_SPEED + pVel.x * 0.3,
      y: this.tmpCamDir.y * BOMB_CONFIG.THROW_SPEED + BOMB_CONFIG.UPWARD_ARC + pVel.y * 0.2,
      z: this.tmpCamDir.z * BOMB_CONFIG.THROW_SPEED + pVel.z * 0.3,
    };

    this.spawnBomb(
      origin,
      velocity,
      this.player.id,
      this.player.name,
      this.player.team,
      this.player.getSelfColliderHandles()
    );
    return true;
  }

  /**
   * Reusable projectile spawner for both the player and AI bots!
   * Simulates the full 3D stylized Demolition Bomb, swept collision, structural blast,
   * debris radial throw, entity damage + knockback, and VFX/audio events.
   */
  spawnBomb(
    origin: Vec3,
    velocity: Vec3,
    ownerId: string,
    ownerName: string,
    team: TeamId,
    excludeColliderHandles?: Iterable<number>
  ): string {
    const id = `bomb_${++this.bombCounter}`;

    const mesh = new THREE.Group();
    mesh.name = `DemolitionBomb_${id}`;
    mesh.position.set(origin.x, origin.y, origin.z);

    // Stylized tactical demolition canister
    const body = new THREE.Mesh(this.bodyGeo, this.steelMat);
    body.castShadow = true;
    mesh.add(body);

    const topCap = new THREE.Mesh(this.capGeo, this.hazardCapMat);
    topCap.position.y = 0.135;
    mesh.add(topCap);

    const botCap = new THREE.Mesh(this.capGeo, this.hazardCapMat);
    botCap.position.y = -0.135;
    mesh.add(botCap);

    // Glowing crimson/amber pulsing LED core ring
    const ledMat = new THREE.MeshBasicMaterial({ color: 0xff3b1f });
    const coreRing = new THREE.Mesh(this.coreRingGeo, ledMat);
    coreRing.rotation.x = Math.PI * 0.5;
    mesh.add(coreRing);

    // 4 stabilizer fins
    for (let i = 0; i < 4; i++) {
      const fin = new THREE.Mesh(this.finGeo, this.steelMat);
      const a = (i * Math.PI) / 2;
      fin.position.set(Math.cos(a) * 0.11, -0.06, Math.sin(a) * 0.11);
      fin.rotation.y = -a;
      mesh.add(fin);
    }

    const light = new THREE.PointLight(0xff4a1c, 2.2, 7.5, 2);
    mesh.add(light);
    this.scene.add(mesh);

    const excludeSet = new Set<number>();
    if (excludeColliderHandles) {
      for (const h of excludeColliderHandles) {
        excludeSet.add(h);
      }
    } else {
      // Automatically find owner's colliders from entity registry so AI bots never self-clip on launch
      const owner = this.getEntities().find((e) => e.id === ownerId);
      if (owner) {
        const bodyCol = owner.getColliderHandle();
        if (bodyCol >= 0) excludeSet.add(bodyCol);
        const headCol = owner.getHeadColliderHandle?.();
        if (headCol !== null && headCol !== undefined && headCol >= 0) {
          excludeSet.add(headCol);
        }
      }
    }

    this.activeBombs.push({
      id,
      ownerId,
      ownerName,
      team,
      pos: new THREE.Vector3(origin.x, origin.y, origin.z),
      prevPos: new THREE.Vector3(origin.x, origin.y, origin.z),
      vel: new THREE.Vector3(velocity.x, velocity.y, velocity.z),
      age: 0,
      trailTimer: 0,
      excludeHandles: excludeSet,
      mesh,
      ledMat,
      light,
    });

    this.events.emit('audio:bomb', {
      phase: 'launch',
      position: { ...origin },
    });

    return id;
  }

  hasInFlightBombForOwner(ownerId: string, minAge = 0): boolean {
    return this.activeBombs.some((b) => b.ownerId === ownerId && b.age >= minAge);
  }

  detonateOwnerInFlightBomb(ownerId: string, minAge = AIRBURST_MIN_AGE): boolean {
    for (let i = 0; i < this.activeBombs.length; i++) {
      const bomb = this.activeBombs[i];
      if (bomb.ownerId === ownerId && bomb.age >= minAge) {
        this.detonateBombAtIndex(i, { x: bomb.pos.x, y: bomb.pos.y, z: bomb.pos.z });
        return true;
      }
    }
    return false;
  }

  // ==========================================================================
  // SIMULATION & SWEPT COLLISION
  // ==========================================================================

  update(dt: number): void {
    if (dt <= 0) return;

    for (const skill of this.skills.values()) {
      skill.update(dt);
    }

    // Iterate backwards so detonated bombs can be spliced cleanly
    for (let i = this.activeBombs.length - 1; i >= 0; i--) {
      const bomb = this.activeBombs[i];
      bomb.age += dt;
      bomb.trailTimer += dt;
      bomb.prevPos.copy(bomb.pos);

      // Integrate parabolic trajectory
      bomb.vel.y += BOMB_CONFIG.GRAVITY * dt;
      this.tmpNextPos.copy(bomb.pos).addScaledVector(bomb.vel, dt);

      // Swept raycast from prevPos -> nextPos prevents tunneling through thin walls/glass!
      this.tmpStepDir.subVectors(this.tmpNextPos, bomb.prevPos);
      const stepDist = this.tmpStepDir.length();
      let detonated = false;

      if (stepDist > 1e-4 && this.physics.isInitialized) {
        this.tmpStepDir.divideScalar(stepDist);
        const exclude = bomb.age < 0.2 ? bomb.excludeHandles : undefined;
        const hit = this.physics.castRay(
          { x: bomb.prevPos.x, y: bomb.prevPos.y, z: bomb.prevPos.z },
          { x: this.tmpStepDir.x, y: this.tmpStepDir.y, z: this.tmpStepDir.z },
          stepDist + 0.14,
          exclude,
          BOMB_SWEPT_FILTER_GROUPS,
          true
        );

        if (hit && BOMB_CONFIG.DETONATE_ON_IMPACT) {
          const detPos: Vec3 = {
            x: hit.point.x + hit.normal.x * 0.08,
            y: hit.point.y + hit.normal.y * 0.08,
            z: hit.point.z + hit.normal.z * 0.08,
          };
          this.detonateBombAtIndex(i, detPos);
          detonated = true;
        }
      }

      if (detonated) continue;

      bomb.pos.copy(this.tmpNextPos);

      // Check fallback fuse timer or out-of-bounds
      if (bomb.age >= BOMB_CONFIG.FUSE_TIME || bomb.pos.y < CAMPUS_BOUNDS.minY) {
        this.detonateBombAtIndex(i, {
          x: bomb.pos.x,
          y: bomb.pos.y,
          z: bomb.pos.z,
        });
        continue;
      }

      // Visual update: spin, pulsing LED core, glowing spark trail
      bomb.mesh.position.copy(bomb.pos);
      bomb.mesh.rotation.x += dt * 11.5;
      bomb.mesh.rotation.z += dt * 7.2;

      const pulseFreq = 10 + (bomb.age / BOMB_CONFIG.FUSE_TIME) * 26;
      const pulse = 0.5 + 0.5 * Math.sin(bomb.age * pulseFreq);
      bomb.ledMat.color.setHex(pulse > 0.5 ? 0xff3b1f : 0xffaa22);
      bomb.light.intensity = 1.4 + pulse * 2.4;

      if (bomb.trailTimer >= 0.045) {
        bomb.trailTimer = 0;
        this.events.emit('vfx:tracer', {
          from: { x: bomb.prevPos.x, y: bomb.prevPos.y, z: bomb.prevPos.z },
          to: { x: bomb.pos.x, y: bomb.pos.y, z: bomb.pos.z },
          color: 0xff6b2b,
          isBomb: true,
        });
      }
    }
  }

  private detonateBombAtIndex(index: number, pos: Vec3): void {
    const bomb = this.activeBombs[index];
    this.activeBombs.splice(index, 1);
    this.removeBombVisual(bomb);

    const radius = BOMB_CONFIG.BLAST_RADIUS;

    // 1. Structural destruction (walls, glass facades, interior partitions, slabs, trees)
    this.destructionSystem.damageInRadius(
      pos,
      radius,
      BOMB_CONFIG.STRUCTURAL_DAMAGE,
      bomb.ownerId,
      bomb.ownerName,
      BOMB_CONFIG.EXPLOSION_IMPULSE
    );
    this.treeSystem?.damageInRadius(
      pos,
      radius,
      BOMB_CONFIG.STRUCTURAL_DAMAGE,
      bomb.ownerId,
      bomb.ownerName
    );

    // 2. Radial blast impulse flings freshly fractured debris chunks outward dramatically!
    this.physics.applyRadialExplosionImpulse(
      pos,
      radius * 1.6,
      BOMB_CONFIG.EXPLOSION_IMPULSE
    );

    // 3. Entity blast damage with smooth distance falloff + knockback impulse
    const entities = this.getEntities();
    let playerHitEnemy = false;
    let playerKilledEnemy = false;

    for (let i = 0; i < entities.length; i++) {
      const entity = entities[i];
      if (!entity.alive) continue;

      const isSelf = entity.id === bomb.ownerId;
      const isFriendly =
        !isSelf && bomb.team !== 'ffa' && entity.team === bomb.team;
      if (isFriendly) continue;

      const ePos = entity.getPosition();
      const centerY = ePos.y + 0.9;
      const dx = ePos.x - pos.x;
      const dy = centerY - pos.y;
      const dz = ePos.z - pos.z;
      const dist = Math.hypot(dx, dy, dz);
      if (dist > radius) continue;

      const falloff = clamp(Math.pow(Math.max(0, 1 - dist / radius), 0.72), 0.16, 1.0);
      const rawDamage = BOMB_CONFIG.ENTITY_MAX_DAMAGE * falloff * (isSelf ? SELF_DAMAGE_FACTOR : 1.0);
      const damage = Math.max(1, Math.round(rawDamage));

      const invDist = dist > 0.05 ? 1 / dist : 0;
      const dirX = dist > 0.05 ? dx * invDist : 0;
      const dirY = (dist > 0.05 ? dy * invDist : 0.6) + 0.45;
      const dirZ = dist > 0.05 ? dz * invDist : 0;
      const norm = Math.hypot(dirX, dirY, dirZ) || 1;
      const knockStrength = BOMB_CONFIG.EXPLOSION_IMPULSE * falloff * (isSelf ? 0.65 : 0.88);

      const wasAlive = entity.alive;
      entity.applyDamage({
        amount: damage,
        source: 'bomb',
        attackerId: bomb.ownerId,
        attackerName: bomb.ownerName,
        hitPoint: pos,
        impulse: {
          x: (dirX / norm) * knockStrength,
          y: (dirY / norm) * knockStrength,
          z: (dirZ / norm) * knockStrength,
        },
        isHeadshot: false,
      });

      if (bomb.ownerId === this.player.id && !isSelf) {
        playerHitEnemy = true;
        if (wasAlive && !entity.alive) {
          playerKilledEnemy = true;
        }
      }
    }

    if (playerHitEnemy) {
      this.events.emit('vfx:hitMarker', {
        isKill: playerKilledEnemy,
        isHeadshot: false,
      });
      this.events.emit('audio:ui', {
        kind: playerKilledEnemy ? 'kill' : 'hit',
      });
    }

    // 4. Multi-layer explosion VFX, distance-scaled screen shake & roaring blast audio
    this.events.emit('vfx:explosion', {
      position: pos,
      radius,
      intensity: 1.0,
    });
    this.events.emit('audio:bomb', {
      phase: 'explode',
      position: pos,
      radius,
    });

    const pPos = this.player.getPosition();
    const playerDist = Math.hypot(pPos.x - pos.x, pPos.y - pos.y, pPos.z - pos.z);
    if (playerDist < 32) {
      const shakeFactor = clamp(1 - playerDist / 32, 0.08, 1);
      this.events.emit('vfx:screenShake', {
        intensity: 0.44 * shakeFactor,
        duration: 0.22 + 0.24 * shakeFactor,
      });
    }
  }

  private removeBombVisual(bomb: ActiveBombProjectile): void {
    bomb.ledMat.dispose();
    this.scene.remove(bomb.mesh);
  }

  // ==========================================================================
  // PUBLIC QUERIES, DEPENDENCY UPDATES & LIFECYCLE
  // ==========================================================================

  getActiveBombCount(): number {
    return this.activeBombs.length;
  }

  hasActivePlayerBomb(): boolean {
    return this.hasInFlightBombForOwner(this.player.id, 0);
  }

  getHUDState(): SkillHUDState {
    return this.primarySkill.getHUDState();
  }

  setDestructionSystem(system: IDestructionSystem): void {
    this.destructionSystem = system;
  }

  setTreeSystem(system: ITreeSystem | null): void {
    this.treeSystem = system;
  }

  setEntitiesProvider(fn: () => DamageableEntity[]): void {
    this.getEntities = fn;
  }

  reset(): void {
    for (let i = this.activeBombs.length - 1; i >= 0; i--) {
      this.removeBombVisual(this.activeBombs[i]);
    }
    this.activeBombs.length = 0;
    for (const skill of this.skills.values()) {
      skill.reset();
    }
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    if (typeof window !== 'undefined') {
      window.removeEventListener('keydown', this.onKeyDownBound);
    }

    this.reset();
    this.bodyGeo.dispose();
    this.capGeo.dispose();
    this.coreRingGeo.dispose();
    this.finGeo.dispose();
    this.steelMat.dispose();
    this.hazardCapMat.dispose();
  }
}
