import RAPIER from '@dimforge/rapier3d-compat';
import {
  COLLISION_PRESETS,
  DEBRIS_CONFIG,
  MATERIALS,
  PHYSICS_GRAVITY,
} from './constants';
import type {
  ColliderMeta,
  DebrisImpactEvent,
  OverlapHit,
  Quat,
  RaycastHit,
  Vec3,
} from './types';

export interface StaticBoxOptions {
  rotation?: Quat;
  friction?: number;
  restitution?: number;
  collisionGroups?: number;
  isSensor?: boolean;
  activeEvents?: boolean;
}

export interface StaticRampOptions {
  pos?: Vec3;
  rotation?: Quat;
  friction?: number;
  restitution?: number;
  collisionGroups?: number;
}

export interface DynamicBoxOptions {
  rotation?: Quat;
  density?: number;
  mass?: number;
  friction?: number;
  restitution?: number;
  linearDamping?: number;
  angularDamping?: number;
  collisionGroups?: number;
  activeEvents?: boolean;
  ccd?: boolean;
  linvel?: Vec3;
  angvel?: Vec3;
}

export interface KinematicCapsuleOptions {
  collisionGroups?: number;
  activeEvents?: boolean;
  isSensor?: boolean;
}

export interface DynamicCapsuleOptions {
  density?: number;
  mass?: number;
  friction?: number;
  restitution?: number;
  linearDamping?: number;
  lockRotations?: boolean;
  collisionGroups?: number;
  activeEvents?: boolean;
  ccd?: boolean;
}

export interface StaticColliderHandle {
  collider: RAPIER.Collider;
  handle: number;
}

export interface DynamicBodyResult {
  body: RAPIER.RigidBody;
  collider: RAPIER.Collider;
  bodyHandle: number;
  colliderHandle: number;
  mass: number;
}

export interface BodyColliderResult {
  body: RAPIER.RigidBody;
  collider: RAPIER.Collider;
  bodyHandle: number;
  colliderHandle: number;
}

export type DebrisCollisionCallback = (event: DebrisImpactEvent) => void;

const IDENTITY_ROTATION: Quat = { x: 0, y: 0, z: 0, w: 1 };

let rapierInitPromise: Promise<void> | null = null;

function ensureRapierInitialized(): Promise<void> {
  if (!rapierInitPromise) {
    rapierInitPromise = RAPIER.init();
  }
  return rapierInitPromise;
}

/**
 * Production-ready Rapier3D physics wrapper for USTC Campus Combat.
 * Manages world stepping, collider metadata, raycasts, sphere overlaps,
 * radial explosion impulses, and kinetic falling-debris crush detection.
 */
export class PhysicsWorld {
  private _world: RAPIER.World | null = null;
  private _eventQueue: RAPIER.EventQueue | null = null;
  private initialized = false;

  private readonly colliderMeta = new Map<number, ColliderMeta>();
  private readonly bodyColliders = new Map<number, Set<number>>();
  private readonly dynamicDebrisBodies = new Set<number>();
  private readonly preStepDebrisVel = new Map<number, Vec3>();
  private readonly debrisCooldowns = new Map<string, number>();
  private readonly debrisListeners = new Set<DebrisCollisionCallback>();

  private elapsedTime = 0;
  private readonly gravityY: number;

  constructor(gravityY = PHYSICS_GRAVITY) {
    this.gravityY = gravityY;
  }

  get rapier(): typeof RAPIER {
    return RAPIER;
  }

  get world(): RAPIER.World {
    if (!this._world) {
      throw new Error('PhysicsWorld has not been initialized. Call await physics.init() first.');
    }
    return this._world;
  }

  get isInitialized(): boolean {
    return this.initialized;
  }

  async init(): Promise<void> {
    await ensureRapierInitialized();
    if (!this._world) {
      this._world = new RAPIER.World({ x: 0, y: this.gravityY, z: 0 });
      this._eventQueue = new RAPIER.EventQueue(true);
    }
    this.initialized = true;
  }

  /**
   * Registers a callback fired whenever a heavy, fast-moving debris chunk
   * impacts a player or bot collider (speed > 2.8 m/s and mass >= 18 kg).
   */
  onDebrisEntityCollision(cb: DebrisCollisionCallback): () => void {
    this.debrisListeners.add(cb);
    return () => {
      this.debrisListeners.delete(cb);
    };
  }

  /**
   * Advances physics simulation by dt seconds and drains collision events.
   */
  step(dt: number): void {
    if (!this._world || !this._eventQueue) return;

    this.elapsedTime += dt;
    this._world.timestep = dt;

    // Snapshot pre-step velocities of active debris so head-on collisions
    // (whose post-step velocity is damped by the solver) report true impact speed.
    this.preStepDebrisVel.clear();
    for (const bodyHandle of this.dynamicDebrisBodies) {
      const body = this._world.getRigidBody(bodyHandle);
      if (!body || !body.isValid()) {
        this.dynamicDebrisBodies.delete(bodyHandle);
        continue;
      }
      if (!body.isSleeping()) {
        const lv = body.linvel();
        this.preStepDebrisVel.set(bodyHandle, { x: lv.x, y: lv.y, z: lv.z });
      }
    }

    this._world.step(this._eventQueue);

    // Drain collision events and detect debris -> player/bot kinetic impacts.
    if (this.debrisListeners.size > 0) {
      this._eventQueue.drainCollisionEvents((handle1, handle2, started) => {
        if (!started) return;
        this.processCollisionPair(handle1, handle2);
      });
    } else {
      this._eventQueue.clear();
    }
  }

  private processCollisionPair(handle1: number, handle2: number): void {
    const meta1 = this.colliderMeta.get(handle1);
    const meta2 = this.colliderMeta.get(handle2);
    if (!meta1 || !meta2) return;

    let debrisHandle: number;
    let debrisMeta: ColliderMeta;
    let entityHandle: number;
    let entityMeta: ColliderMeta;

    if (meta1.kind === 'debris' && (meta2.kind === 'player' || meta2.kind === 'bot')) {
      debrisHandle = handle1;
      debrisMeta = meta1;
      entityHandle = handle2;
      entityMeta = meta2;
    } else if (meta2.kind === 'debris' && (meta1.kind === 'player' || meta1.kind === 'bot')) {
      debrisHandle = handle2;
      debrisMeta = meta2;
      entityHandle = handle1;
      entityMeta = meta1;
    } else {
      return;
    }

    const materialCfg = MATERIALS[debrisMeta.material];
    if (!materialCfg || !materialCfg.crushesEntities) return;

    const entityId = entityMeta.entityId ?? entityMeta.id;
    const cooldownKey = `${debrisHandle}:${entityId}`;
    const lastHit = this.debrisCooldowns.get(cooldownKey);
    if (lastHit !== undefined && this.elapsedTime - lastHit < DEBRIS_CONFIG.DAMAGE_COOLDOWN) {
      return;
    }

    const world = this.world;
    const debrisCol = world.getCollider(debrisHandle);
    const entityCol = world.getCollider(entityHandle);
    if (!debrisCol || !debrisCol.isValid() || !entityCol || !entityCol.isValid()) return;

    const debrisBody = debrisCol.parent();
    if (!debrisBody || !debrisBody.isValid()) return;

    const mass = debrisBody.mass() > 0 ? debrisBody.mass() : (debrisMeta.mass ?? 0);
    if (mass < DEBRIS_CONFIG.MIN_CRUSH_MASS) return;

    const postVel = debrisBody.linvel();
    const postSpeed = Math.hypot(postVel.x, postVel.y, postVel.z);

    const preVel = this.preStepDebrisVel.get(debrisBody.handle);
    const preSpeed = preVel ? Math.hypot(preVel.x, preVel.y, preVel.z) : 0;

    const usePre = preSpeed >= postSpeed && preVel !== undefined;
    const impactSpeed = usePre ? preSpeed : postSpeed;
    if (impactSpeed <= DEBRIS_CONFIG.MIN_CRUSH_SPEED) return;

    const impactVel = usePre && preVel ? preVel : { x: postVel.x, y: postVel.y, z: postVel.z };

    this.debrisCooldowns.set(cooldownKey, this.elapsedTime);

    const rawDamage = mass * impactSpeed * DEBRIS_CONFIG.DAMAGE_COEFFICIENT;
    const damage = Math.round(
      Math.min(DEBRIS_CONFIG.MAX_HIT_DAMAGE, Math.max(DEBRIS_CONFIG.MIN_HIT_DAMAGE, rawDamage))
    );

    const dPos = debrisCol.translation();
    const ePos = entityCol.translation();
    const impactPoint: Vec3 = {
      x: (dPos.x + ePos.x) * 0.5,
      y: (dPos.y + ePos.y) * 0.5,
      z: (dPos.z + ePos.z) * 0.5,
    };

    const impulseScale = Math.min(mass * 0.15, 25);
    const impulse: Vec3 = {
      x: impactVel.x * impulseScale,
      y: Math.min(impactVel.y * impulseScale, 2),
      z: impactVel.z * impulseScale,
    };

    const event: DebrisImpactEvent = {
      debrisColliderHandle: debrisHandle,
      debrisMeta,
      entityColliderHandle: entityHandle,
      entityMeta,
      entityId,
      impactSpeed,
      mass,
      damage,
      impactPoint,
      impulse,
    };

    for (const cb of this.debrisListeners) {
      cb(event);
    }
  }

  // ==========================================================================
  // COLLIDER & RIGID-BODY CREATION HELPERS
  // ==========================================================================

  getColliderMeta(handle: number): ColliderMeta | undefined {
    return this.colliderMeta.get(handle);
  }

  setColliderMeta(handle: number, meta: ColliderMeta): void {
    this.colliderMeta.set(handle, meta);
  }

  getCollider(handle: number): RAPIER.Collider | null {
    if (!this._world) return null;
    const col = this._world.getCollider(handle);
    return col && col.isValid() ? col : null;
  }

  getRigidBody(handle: number): RAPIER.RigidBody | null {
    if (!this._world) return null;
    const body = this._world.getRigidBody(handle);
    return body && body.isValid() ? body : null;
  }

  createCharacterController(offset = 0.04): RAPIER.KinematicCharacterController {
    return this.world.createCharacterController(offset);
  }

  addStaticBox(
    pos: Vec3,
    halfExtents: Vec3,
    meta: ColliderMeta,
    options: StaticBoxOptions = {}
  ): StaticColliderHandle {
    const matCfg = MATERIALS[meta.material];
    const desc = RAPIER.ColliderDesc.cuboid(
      Math.max(0.01, halfExtents.x),
      Math.max(0.01, halfExtents.y),
      Math.max(0.01, halfExtents.z)
    )
      .setTranslation(pos.x, pos.y, pos.z)
      .setFriction(options.friction ?? matCfg.friction)
      .setRestitution(options.restitution ?? matCfg.restitution)
      .setCollisionGroups(options.collisionGroups ?? COLLISION_PRESETS.STATIC_WORLD);

    if (options.rotation) {
      desc.setRotation(options.rotation);
    }
    if (options.isSensor) {
      desc.setSensor(true);
    }
    if (options.activeEvents) {
      desc.setActiveEvents(RAPIER.ActiveEvents.COLLISION_EVENTS);
    }

    const collider = this.world.createCollider(desc);
    this.colliderMeta.set(collider.handle, meta);
    return { collider, handle: collider.handle };
  }

  addStaticCylinder(
    pos: Vec3,
    halfHeight: number,
    radius: number,
    meta: ColliderMeta,
    options: StaticBoxOptions = {}
  ): StaticColliderHandle {
    const matCfg = MATERIALS[meta.material];
    const desc = RAPIER.ColliderDesc.cylinder(
      Math.max(0.01, halfHeight),
      Math.max(0.01, radius)
    )
      .setTranslation(pos.x, pos.y, pos.z)
      .setFriction(options.friction ?? matCfg.friction)
      .setRestitution(options.restitution ?? matCfg.restitution)
      .setCollisionGroups(options.collisionGroups ?? COLLISION_PRESETS.STATIC_WORLD);

    if (options.rotation) {
      desc.setRotation(options.rotation);
    }
    if (options.isSensor) {
      desc.setSensor(true);
    }
    if (options.activeEvents) {
      desc.setActiveEvents(RAPIER.ActiveEvents.COLLISION_EVENTS);
    }

    const collider = this.world.createCollider(desc);
    this.colliderMeta.set(collider.handle, meta);
    return { collider, handle: collider.handle };
  }

  /**
   * Adds a static ramp / irregular surface via trimesh (when indices are provided)
   * or convexHull (when indices are omitted). Ideal for smooth staircases and sloped roofs.
   */
  addStaticRamp(
    vertices: Float32Array,
    indices: Uint32Array | null | undefined,
    meta: ColliderMeta,
    options: StaticRampOptions = {}
  ): StaticColliderHandle {
    const matCfg = MATERIALS[meta.material];
    let desc: RAPIER.ColliderDesc | null = null;

    if (indices && indices.length >= 3) {
      desc = RAPIER.ColliderDesc.trimesh(vertices, indices);
    } else {
      desc = RAPIER.ColliderDesc.convexHull(vertices);
    }

    if (!desc) {
      // Safe fallback to bounding cuboid if degenerate hull vertices are supplied
      let minX = Infinity, minY = Infinity, minZ = Infinity;
      let maxX = -Infinity, maxY = -Infinity, maxZ = -Infinity;
      for (let i = 0; i < vertices.length; i += 3) {
        minX = Math.min(minX, vertices[i]);
        maxX = Math.max(maxX, vertices[i]);
        minY = Math.min(minY, vertices[i + 1]);
        maxY = Math.max(maxY, vertices[i + 1]);
        minZ = Math.min(minZ, vertices[i + 2]);
        maxZ = Math.max(maxZ, vertices[i + 2]);
      }
      desc = RAPIER.ColliderDesc.cuboid(
        Math.max(0.05, (maxX - minX) * 0.5),
        Math.max(0.05, (maxY - minY) * 0.5),
        Math.max(0.05, (maxZ - minZ) * 0.5)
      ).setTranslation((minX + maxX) * 0.5, (minY + maxY) * 0.5, (minZ + maxZ) * 0.5);
    }

    if (options.pos) {
      desc.setTranslation(options.pos.x, options.pos.y, options.pos.z);
    }
    if (options.rotation) {
      desc.setRotation(options.rotation);
    }

    desc
      .setFriction(options.friction ?? matCfg.friction)
      .setRestitution(options.restitution ?? matCfg.restitution)
      .setCollisionGroups(options.collisionGroups ?? COLLISION_PRESETS.STATIC_WORLD);

    const collider = this.world.createCollider(desc);
    this.colliderMeta.set(collider.handle, meta);
    return { collider, handle: collider.handle };
  }

  /**
   * Convenience builder for a smooth walkable stair ramp connecting bottomCenter to topCenter.
   */
  addStaticStairRamp(
    bottomCenter: Vec3,
    topCenter: Vec3,
    width: number,
    thickness: number,
    meta: ColliderMeta,
    options: Omit<StaticRampOptions, 'pos' | 'rotation'> = {}
  ): StaticColliderHandle {
    const dx = topCenter.x - bottomCenter.x;
    const dz = topCenter.z - bottomCenter.z;
    const horizLen = Math.hypot(dx, dz) || 1;
    // Perpendicular right vector in XZ plane
    const rx = (-dz / horizLen) * (width * 0.5);
    const rz = (dx / horizLen) * (width * 0.5);

    const b0 = { x: bottomCenter.x - rx, y: bottomCenter.y, z: bottomCenter.z - rz };
    const b1 = { x: bottomCenter.x + rx, y: bottomCenter.y, z: bottomCenter.z + rz };
    const t0 = { x: topCenter.x - rx, y: topCenter.y, z: topCenter.z - rz };
    const t1 = { x: topCenter.x + rx, y: topCenter.y, z: topCenter.z + rz };

    const vertices = new Float32Array([
      // Top walkable ramp surface
      b0.x, b0.y, b0.z,
      b1.x, b1.y, b1.z,
      t0.x, t0.y, t0.z,
      t1.x, t1.y, t1.z,
      // Underside shifted down by thickness
      b0.x, b0.y - thickness, b0.z,
      b1.x, b1.y - thickness, b1.z,
      t0.x, t0.y - thickness, t0.z,
      t1.x, t1.y - thickness, t1.z,
    ]);

    return this.addStaticRamp(vertices, null, meta, options);
  }

  addDynamicBox(
    pos: Vec3,
    halfExtents: Vec3,
    meta: ColliderMeta,
    options: DynamicBoxOptions = {}
  ): DynamicBodyResult {
    const matCfg = MATERIALS[meta.material];
    const hx = Math.max(0.02, halfExtents.x);
    const hy = Math.max(0.02, halfExtents.y);
    const hz = Math.max(0.02, halfExtents.z);

    const bodyDesc = RAPIER.RigidBodyDesc.dynamic()
      .setTranslation(pos.x, pos.y, pos.z)
      .setLinearDamping(options.linearDamping ?? 0.12)
      .setAngularDamping(options.angularDamping ?? 0.25);

    if (options.rotation) {
      bodyDesc.setRotation(options.rotation);
    }
    if (options.ccd ?? meta.kind === 'debris') {
      bodyDesc.setCcdEnabled(true);
    }
    if (options.linvel) {
      bodyDesc.setLinvel(options.linvel.x, options.linvel.y, options.linvel.z);
    }
    if (options.angvel) {
      bodyDesc.setAngvel(options.angvel);
    }

    const body = this.world.createRigidBody(bodyDesc);

    const colDesc = RAPIER.ColliderDesc.cuboid(hx, hy, hz)
      .setFriction(options.friction ?? matCfg.friction)
      .setRestitution(options.restitution ?? matCfg.restitution)
      .setCollisionGroups(
        options.collisionGroups ??
          (meta.kind === 'debris' ? COLLISION_PRESETS.DEBRIS : COLLISION_PRESETS.PROP)
      );

    if (options.mass !== undefined) {
      colDesc.setMass(options.mass);
    } else {
      colDesc.setDensity(options.density ?? matCfg.density);
    }

    const enableEvents = options.activeEvents ?? meta.kind === 'debris';
    if (enableEvents) {
      colDesc.setActiveEvents(RAPIER.ActiveEvents.COLLISION_EVENTS);
    }

    const collider = this.world.createCollider(colDesc, body);
    const computedMass = body.mass() > 0 ? body.mass() : hx * 2 * hy * 2 * hz * 2 * matCfg.density;

    const storedMeta: ColliderMeta = {
      ...meta,
      mass: meta.mass ?? computedMass,
    };
    this.colliderMeta.set(collider.handle, storedMeta);
    this.trackBodyCollider(body.handle, collider.handle);

    if (meta.kind === 'debris') {
      this.dynamicDebrisBodies.add(body.handle);
    }

    return {
      body,
      collider,
      bodyHandle: body.handle,
      colliderHandle: collider.handle,
      mass: computedMass,
    };
  }

  addKinematicCapsule(
    pos: Vec3,
    halfHeight: number,
    radius: number,
    meta: ColliderMeta,
    options: KinematicCapsuleOptions = {}
  ): BodyColliderResult {
    const bodyDesc = RAPIER.RigidBodyDesc.kinematicPositionBased().setTranslation(
      pos.x,
      pos.y,
      pos.z
    );
    const body = this.world.createRigidBody(bodyDesc);

    const defaultGroups =
      meta.kind === 'player' ? COLLISION_PRESETS.PLAYER : COLLISION_PRESETS.BOT;

    const colDesc = RAPIER.ColliderDesc.capsule(
      Math.max(0.05, halfHeight),
      Math.max(0.05, radius)
    )
      .setCollisionGroups(options.collisionGroups ?? defaultGroups)
      .setActiveEvents(
        options.activeEvents === false
          ? RAPIER.ActiveEvents.NONE
          : RAPIER.ActiveEvents.COLLISION_EVENTS
      );

    if (options.isSensor) {
      colDesc.setSensor(true);
    }

    const collider = this.world.createCollider(colDesc, body);
    this.colliderMeta.set(collider.handle, meta);
    this.trackBodyCollider(body.handle, collider.handle);

    return {
      body,
      collider,
      bodyHandle: body.handle,
      colliderHandle: collider.handle,
    };
  }

  addDynamicCapsule(
    pos: Vec3,
    halfHeight: number,
    radius: number,
    meta: ColliderMeta,
    options: DynamicCapsuleOptions = {}
  ): BodyColliderResult {
    const bodyDesc = RAPIER.RigidBodyDesc.dynamic()
      .setTranslation(pos.x, pos.y, pos.z)
      .setLinearDamping(options.linearDamping ?? 0.2);

    if (options.lockRotations ?? true) {
      bodyDesc.lockRotations();
    }
    if (options.ccd) {
      bodyDesc.setCcdEnabled(true);
    }

    const body = this.world.createRigidBody(bodyDesc);

    const defaultGroups =
      meta.kind === 'player' ? COLLISION_PRESETS.PLAYER : COLLISION_PRESETS.BOT;

    const colDesc = RAPIER.ColliderDesc.capsule(
      Math.max(0.05, halfHeight),
      Math.max(0.05, radius)
    )
      .setFriction(options.friction ?? 0.5)
      .setRestitution(options.restitution ?? 0.0)
      .setCollisionGroups(options.collisionGroups ?? defaultGroups)
      .setActiveEvents(
        options.activeEvents === false
          ? RAPIER.ActiveEvents.NONE
          : RAPIER.ActiveEvents.COLLISION_EVENTS
      );

    if (options.mass !== undefined) {
      colDesc.setMass(options.mass);
    } else {
      colDesc.setDensity(options.density ?? 75);
    }

    const collider = this.world.createCollider(colDesc, body);
    this.colliderMeta.set(collider.handle, meta);
    this.trackBodyCollider(body.handle, collider.handle);

    return {
      body,
      collider,
      bodyHandle: body.handle,
      colliderHandle: collider.handle,
    };
  }

  /**
   * Creates a kinematic sphere collider (useful for dedicated head-shot hitboxes).
   */
  addKinematicSphere(
    pos: Vec3,
    radius: number,
    meta: ColliderMeta,
    options: KinematicCapsuleOptions = {}
  ): BodyColliderResult {
    const bodyDesc = RAPIER.RigidBodyDesc.kinematicPositionBased().setTranslation(
      pos.x,
      pos.y,
      pos.z
    );
    const body = this.world.createRigidBody(bodyDesc);

    const defaultGroups =
      meta.kind === 'player' ? COLLISION_PRESETS.PLAYER : COLLISION_PRESETS.BOT;

    const colDesc = RAPIER.ColliderDesc.ball(Math.max(0.05, radius))
      .setCollisionGroups(options.collisionGroups ?? defaultGroups)
      .setSensor(options.isSensor ?? true);

    if (options.activeEvents) {
      colDesc.setActiveEvents(RAPIER.ActiveEvents.COLLISION_EVENTS);
    }

    const collider = this.world.createCollider(colDesc, body);
    this.colliderMeta.set(collider.handle, meta);
    this.trackBodyCollider(body.handle, collider.handle);

    return {
      body,
      collider,
      bodyHandle: body.handle,
      colliderHandle: collider.handle,
    };
  }

  private trackBodyCollider(bodyHandle: number, colliderHandle: number): void {
    let set = this.bodyColliders.get(bodyHandle);
    if (!set) {
      set = new Set();
      this.bodyColliders.set(bodyHandle, set);
    }
    set.add(colliderHandle);
  }

  removeCollider(handle: number, wakeUp = true): void {
    this.colliderMeta.delete(handle);
    if (!this._world) return;
    const col = this._world.getCollider(handle);
    if (col && col.isValid()) {
      const parent = col.parent();
      if (parent && parent.isValid()) {
        this.bodyColliders.get(parent.handle)?.delete(handle);
      }
      this._world.removeCollider(col, wakeUp);
    }
  }

  removeBody(handle: number): void {
    this.dynamicDebrisBodies.delete(handle);
    this.preStepDebrisVel.delete(handle);

    const attached = this.bodyColliders.get(handle);
    if (attached) {
      for (const colHandle of attached) {
        this.colliderMeta.delete(colHandle);
      }
      this.bodyColliders.delete(handle);
    }

    if (!this._world) return;
    const body = this._world.getRigidBody(handle);
    if (body && body.isValid()) {
      this._world.removeRigidBody(body);
    }
  }

  // ==========================================================================
  // SCENE QUERIES & EXPLOSION IMPULSES
  // ==========================================================================

  castRay(
    origin: Vec3,
    dir: Vec3,
    maxDist: number,
    excludeColliderHandles?: Set<number>,
    filterGroups?: number,
    excludeSensors = false
  ): RaycastHit | null {
    if (!this._world || maxDist <= 0) return null;

    const len = Math.hypot(dir.x, dir.y, dir.z);
    if (len < 1e-6) return null;

    const ndx = dir.x / len;
    const ndy = dir.y / len;
    const ndz = dir.z / len;

    const ray = new RAPIER.Ray(origin, { x: ndx, y: ndy, z: ndz });

    const filterFlags = excludeSensors ? RAPIER.QueryFilterFlags.EXCLUDE_SENSORS : undefined;
    const predicate = excludeColliderHandles && excludeColliderHandles.size > 0
      ? (col: RAPIER.Collider) => !excludeColliderHandles.has(col.handle)
      : undefined;

    const hit = this._world.castRayAndGetNormal(
      ray,
      maxDist,
      true,
      filterFlags,
      filterGroups,
      undefined,
      undefined,
      predicate
    );

    if (!hit) return null;

    const colliderHandle = hit.collider.handle;
    const meta = this.colliderMeta.get(colliderHandle) ?? {
      kind: 'static',
      id: `collider_${colliderHandle}`,
      material: 'concrete',
    };

    const distance = hit.timeOfImpact;
    return {
      point: {
        x: origin.x + ndx * distance,
        y: origin.y + ndy * distance,
        z: origin.z + ndz * distance,
      },
      normal: {
        x: hit.normal.x,
        y: hit.normal.y,
        z: hit.normal.z,
      },
      distance,
      colliderHandle,
      meta,
    };
  }

  overlapSphere(
    center: Vec3,
    radius: number,
    filterGroups?: number,
    excludeColliderHandles?: Set<number>
  ): OverlapHit[] {
    if (!this._world || radius <= 0) return [];

    const results: OverlapHit[] = [];
    const seen = new Set<number>();
    const shape = new RAPIER.Ball(radius);

    const predicate = excludeColliderHandles && excludeColliderHandles.size > 0
      ? (col: RAPIER.Collider) => !excludeColliderHandles.has(col.handle)
      : undefined;

    this._world.intersectionsWithShape(
      center,
      IDENTITY_ROTATION,
      shape,
      (collider) => {
        const handle = collider.handle;
        if (!seen.has(handle)) {
          seen.add(handle);
          const meta = this.colliderMeta.get(handle);
          if (meta) {
            const t = collider.translation();
            results.push({
              colliderHandle: handle,
              meta,
              position: { x: t.x, y: t.y, z: t.z },
            });
          }
        }
        return true;
      },
      undefined,
      filterGroups,
      undefined,
      undefined,
      predicate
    );

    return results;
  }

  /**
   * Applies radial blast impulse + tumbling torque to dynamic debris & props within radius.
   */
  applyRadialExplosionImpulse(center: Vec3, radius: number, maxImpulse: number): void {
    if (!this._world || radius <= 0 || maxImpulse <= 0) return;

    const rSq = radius * radius;
    this._world.forEachRigidBody((body) => {
      if (!body.isValid() || !body.isDynamic()) return;

      const pos = body.translation();
      const dx = pos.x - center.x;
      const dy = pos.y - center.y;
      const dz = pos.z - center.z;
      const distSq = dx * dx + dy * dy + dz * dz;
      if (distSq > rSq) return;

      const dist = Math.sqrt(distSq);
      const falloff = Math.max(0.12, 1 - dist / radius);

      // Direction with upward blast lift so rubble erupts dramatically
      const invLen = dist > 0.05 ? 1 / dist : 0;
      const dirX = dist > 0.05 ? dx * invLen : (Math.random() - 0.5) * 0.6;
      const dirY = (dist > 0.05 ? dy * invLen : 0.7) + 0.55;
      const dirZ = dist > 0.05 ? dz * invLen : (Math.random() - 0.5) * 0.6;
      const norm = Math.hypot(dirX, dirY, dirZ) || 1;

      // Scale impulse softly with body mass so light bricks fly fast and heavy slabs still heave
      const massFactor = Math.min(2.2, Math.max(0.35, Math.sqrt(body.mass() / 60)));
      const strength = maxImpulse * falloff * massFactor;

      body.wakeUp();
      body.applyImpulse(
        {
          x: (dirX / norm) * strength,
          y: (dirY / norm) * strength,
          z: (dirZ / norm) * strength,
        },
        true
      );

      const torqueStrength = strength * 0.14;
      body.applyTorqueImpulse(
        {
          x: (Math.random() - 0.5) * torqueStrength,
          y: (Math.random() - 0.5) * torqueStrength,
          z: (Math.random() - 0.5) * torqueStrength,
        },
        true
      );
    });
  }

  // ==========================================================================
  // LIFECYCLE MANAGEMENT
  // ==========================================================================

  /**
   * Rebuilds a completely clean Rapier world for match restarts.
   */
  reset(clearListeners = false): void {
    if (this._eventQueue) {
      this._eventQueue.free();
      this._eventQueue = null;
    }
    if (this._world) {
      this._world.free();
      this._world = null;
    }

    this.colliderMeta.clear();
    this.bodyColliders.clear();
    this.dynamicDebrisBodies.clear();
    this.preStepDebrisVel.clear();
    this.debrisCooldowns.clear();
    this.elapsedTime = 0;

    if (clearListeners) {
      this.debrisListeners.clear();
    }

    if (this.initialized) {
      this._world = new RAPIER.World({ x: 0, y: this.gravityY, z: 0 });
      this._eventQueue = new RAPIER.EventQueue(true);
    }
  }

  dispose(): void {
    this.reset(true);
    this.initialized = false;
  }
}
