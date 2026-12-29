import * as THREE from 'three';
import type RAPIER from '@dimforge/rapier3d-compat';
import {
  CAMPUS_BOUNDS,
  COLLISION_GROUP,
  COLLISION_PRESETS,
  FALL_DAMAGE_MIN_SPEED,
  FALL_DAMAGE_SCALE,
  PLAYER_CROUCH_EYE,
  PLAYER_CROUCH_SPEED,
  PLAYER_EYE_HEIGHT,
  PLAYER_GRAVITY,
  PLAYER_HEAD_RADIUS,
  PLAYER_HEIGHT,
  PLAYER_JUMP_SPEED,
  PLAYER_MAX_HP,
  PLAYER_RADIUS,
  PLAYER_RESPAWN_TIME,
  PLAYER_SPRINT_SPEED,
  PLAYER_WALK_SPEED,
  TPS_CAMERA_OFFSET,
  USTC_COLORS,
  makeCollisionGroups,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type {
  CameraMode,
  DamageInfo,
  DamageableEntity,
  MaterialType,
  SpawnPoint,
  TeamId,
  Vec3,
} from '../core/types';

export interface PlayerInputState {
  forward: number; // -1..1
  right: number; // -1..1
  jump: boolean;
  sprint: boolean;
  crouch: boolean;
}

export interface PlayerControllerOptions {
  physics: PhysicsWorld;
  scene: THREE.Scene;
  camera: THREE.PerspectiveCamera;
  events: EventBus;
  domElement?: HTMLElement;
  id?: string;
  name?: string;
  team?: TeamId;
  initialSpawn?: SpawnPoint;
  getSpawnPoint?: () => SpawnPoint;
  getEntities?: () => DamageableEntity[];
  mouseSensitivity?: number;
  initialCameraMode?: CameraMode;
  autoRespawn?: boolean;
}

const CAPSULE_HALF_HEIGHT = Math.max(0.05, (PLAYER_HEIGHT - PLAYER_RADIUS * 2) * 0.5);
const CAPSULE_CENTER_Y = PLAYER_HEIGHT * 0.5;
const PLAYER_MASS = 75;
const MAX_PITCH = (87 * Math.PI) / 180;
const COYOTE_TIME = 0.12;
const JUMP_BUFFER_TIME = 0.12;
const REGEN_DELAY = 5.5;
const REGEN_RATE = 12.0; // HP/sec
const SPAWN_PROTECTION_DURATION = 1.5;

const MOVEMENT_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.PLAYER,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.BOT |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE |
    COLLISION_GROUP.DEBRIS
);

const CAMERA_OBSTRUCTION_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.ALL,
  COLLISION_GROUP.WORLD | COLLISION_GROUP.PROP | COLLISION_GROUP.TREE
);

const GROUND_CHECK_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.ALL,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE |
    COLLISION_GROUP.DEBRIS
);

interface AvatarRig {
  root: THREE.Group;
  bodyPivot: THREE.Group;
  headGroup: THREE.Group;
  leftLeg: THREE.Group;
  rightLeg: THREE.Group;
  leftArm: THREE.Group;
  rightArm: THREE.Group;
  leftHandAnchor: THREE.Object3D;
  weaponMuzzle: THREE.Object3D;
  vestMaterial: THREE.MeshStandardMaterial;
}

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

/**
 * 1:1 human-scale FPS/TPS player controller backed by Rapier3D KinematicCharacterController.
 * Handles smooth stair/ramp traversal, momentum-preserving air physics for grapple slingshots,
 * crouch/sprint/jump with coyote time & jump buffering, FPS/TPS camera toggle with spring-arm
 * wall collision, procedural 1.75m tactical USTC avatar, passive HP regen, and respawn.
 */
export class PlayerController implements DamageableEntity {
  readonly id: string;
  readonly isPlayer = true;
  name: string;
  team: TeamId;
  alive = true;
  hp = PLAYER_MAX_HP;
  maxHp = PLAYER_MAX_HP;

  private readonly physics: PhysicsWorld;
  private readonly scene: THREE.Scene;
  private readonly camera: THREE.PerspectiveCamera;
  private readonly events: EventBus;
  private readonly domElement: HTMLElement | null;
  private getSpawnPointFn: (() => SpawnPoint) | null;
  private getEntitiesFn: (() => DamageableEntity[]) | null;
  private readonly autoRespawn: boolean;

  // Rapier physics objects
  private body: RAPIER.RigidBody | null = null;
  private collider: RAPIER.Collider | null = null;
  private bodyHandle = -1;
  private colliderHandle = -1;
  private headBody: RAPIER.RigidBody | null = null;
  private headBodyHandle = -1;
  private headColliderHandle = -1;
  private characterController: RAPIER.KinematicCharacterController | null = null;
  private readonly selfColliderHandles = new Set<number>();

  // Spatial kinematics (position = feet world position)
  private readonly position = new THREE.Vector3(0, 0, 12);
  private readonly velocity = new THREE.Vector3();
  private yaw = 0;
  private pitch = 0;
  private cameraRoll = 0;
  private recoilPitchOffset = 0;
  private recoilYawOffset = 0;

  // Grounding, crouch, jump & grapple coordination
  private grounded = false;
  private wasGrounded = false;
  private coyoteTimer = 0;
  private jumpBufferTimer = 0;
  private jumpJustPressed = false;
  private crouching = false;
  private sprinting = false;
  private isAds = false;
  private currentEyeHeight = PLAYER_EYE_HEIGHT;
  private grappleActive = false;
  private grappleTargetWorld: THREE.Vector3 | null = null;
  private fallProtectionTimer = 0;
  private peakFallSpeed = 0;
  private snapEnabled = true;

  // Vitality & combat feedback
  private timeSinceLastDamage = REGEN_DELAY;
  private spawnProtectionTimer = 0;
  private respawnTimer = 0;
  private damageFlash = 0;
  private footstepDistance = 0;

  // Camera mode & spring arm
  private cameraMode: CameraMode;
  private currentTpsDist: number = TPS_CAMERA_OFFSET.z;
  private mouseSensitivity: number;
  private inputEnabled = true;
  private pointerLocked = false;

  // Keyboard & programmatic input overrides
  private readonly keysDown = new Set<string>();
  private inputOverride: Partial<PlayerInputState> | null = null;

  // Third-person avatar mesh & animation
  private readonly avatar: AvatarRig;
  private walkAnimPhase = 0;

  // Scratch vectors to avoid per-frame allocations
  private readonly tmpForward = new THREE.Vector3();
  private readonly tmpRight = new THREE.Vector3();
  private readonly tmpMoveDir = new THREE.Vector3();
  private readonly tmpCamPivot = new THREE.Vector3();
  private readonly tmpCamDesired = new THREE.Vector3();
  private readonly tmpCamEuler = new THREE.Euler(0, 0, 0, 'YXZ');
  private readonly tmpCamQuat = new THREE.Quaternion();
  private readonly tmpOffset = new THREE.Vector3();
  private readonly tmpWorldPos = new THREE.Vector3();

  // Bound DOM listeners
  private readonly onKeyDownBound: (e: KeyboardEvent) => void;
  private readonly onKeyUpBound: (e: KeyboardEvent) => void;
  private readonly onMouseMoveBound: (e: MouseEvent) => void;
  private readonly onPointerLockChangeBound: () => void;
  private readonly onBlurBound: () => void;
  private disposed = false;

  constructor(options: PlayerControllerOptions) {
    this.physics = options.physics;
    this.scene = options.scene;
    this.camera = options.camera;
    this.events = options.events;
    this.domElement =
      options.domElement ?? (typeof document !== 'undefined' ? document.body : null);
    this.id = options.id ?? 'player';
    this.name = options.name ?? '科大战士';
    this.team = options.team ?? 'blue';
    this.getSpawnPointFn = options.getSpawnPoint ?? null;
    this.getEntitiesFn = options.getEntities ?? null;
    this.mouseSensitivity = options.mouseSensitivity ?? 0.0022;
    this.cameraMode = options.initialCameraMode ?? 'fps';
    this.autoRespawn = options.autoRespawn ?? true;

    this.camera.rotation.order = 'YXZ';

    const spawn = options.initialSpawn ?? this.getSpawnPointFn?.() ?? {
      pos: { x: 0, y: 0.1, z: 16 },
      yaw: 0,
    };
    this.position.set(spawn.pos.x, spawn.pos.y, spawn.pos.z);
    this.yaw = spawn.yaw;

    this.avatar = this.buildThirdPersonAvatar();
    this.avatar.root.visible = this.cameraMode === 'tps';
    this.scene.add(this.avatar.root);

    this.createPhysicsBodies();
    this.syncCameraAndAvatar(0);

    this.onKeyDownBound = this.handleKeyDown.bind(this);
    this.onKeyUpBound = this.handleKeyUp.bind(this);
    this.onMouseMoveBound = this.handleMouseMove.bind(this);
    this.onPointerLockChangeBound = this.handlePointerLockChange.bind(this);
    this.onBlurBound = this.handleWindowBlur.bind(this);

    if (typeof window !== 'undefined') {
      window.addEventListener('keydown', this.onKeyDownBound);
      window.addEventListener('keyup', this.onKeyUpBound);
      window.addEventListener('mousemove', this.onMouseMoveBound);
      window.addEventListener('blur', this.onBlurBound);
    }
    if (typeof document !== 'undefined') {
      document.addEventListener('pointerlockchange', this.onPointerLockChangeBound);
    }
  }

  // ==========================================================================
  // PHYSICS CREATION & RESET
  // ==========================================================================

  private createPhysicsBodies(): void {
    this.destroyPhysicsBodies();

    if (!this.physics.isInitialized) return;

    const capsulePos: Vec3 = {
      x: this.position.x,
      y: this.position.y + CAPSULE_CENTER_Y,
      z: this.position.z,
    };

    const cap = this.physics.addKinematicCapsule(
      capsulePos,
      CAPSULE_HALF_HEIGHT,
      PLAYER_RADIUS,
      {
        kind: 'player',
        id: this.id,
        entityId: this.id,
        material: 'concrete',
      },
      {
        collisionGroups: COLLISION_PRESETS.PLAYER,
        activeEvents: true,
      }
    );
    this.body = cap.body;
    this.collider = cap.collider;
    this.bodyHandle = cap.bodyHandle;
    this.colliderHandle = cap.colliderHandle;

    const head = this.physics.addKinematicSphere(
      {
        x: this.position.x,
        y: this.position.y + this.currentEyeHeight,
        z: this.position.z,
      },
      PLAYER_HEAD_RADIUS,
      {
        kind: 'player',
        id: `${this.id}_head`,
        entityId: this.id,
        material: 'concrete',
        isHead: true,
      },
      {
        collisionGroups: COLLISION_PRESETS.PLAYER,
        isSensor: true,
        activeEvents: false,
      }
    );
    this.headBody = head.body;
    this.headBodyHandle = head.bodyHandle;
    this.headColliderHandle = head.colliderHandle;

    this.selfColliderHandles.clear();
    this.selfColliderHandles.add(this.colliderHandle);
    this.selfColliderHandles.add(this.headColliderHandle);

    const ctrl = this.physics.createCharacterController(0.03);
    ctrl.setUp({ x: 0, y: 1, z: 0 });
    ctrl.setSlideEnabled(true);
    ctrl.setMaxSlopeClimbAngle((52 * Math.PI) / 180);
    ctrl.setMinSlopeSlideAngle((58 * Math.PI) / 180);
    ctrl.enableAutostep(0.42, 0.22, true);
    ctrl.enableSnapToGround(0.35);
    ctrl.setApplyImpulsesToDynamicBodies(true);
    ctrl.setCharacterMass(PLAYER_MASS);
    this.characterController = ctrl;
    this.snapEnabled = true;
  }

  private destroyPhysicsBodies(): void {
    if (this.characterController) {
      try {
        this.characterController.free();
      } catch {
        // World may already have been reset
      }
      this.characterController = null;
    }
    if (this.bodyHandle !== -1) {
      this.physics.removeBody(this.bodyHandle);
      this.bodyHandle = -1;
    }
    if (this.headBodyHandle !== -1) {
      this.physics.removeBody(this.headBodyHandle);
      this.headBodyHandle = -1;
    }
    this.body = null;
    this.collider = null;
    this.colliderHandle = -1;
    this.headBody = null;
    this.headColliderHandle = -1;
    this.selfColliderHandles.clear();
  }

  private ensurePhysicsValid(): boolean {
    if (!this.physics.isInitialized) return false;
    const valid =
      this.body !== null &&
      this.collider !== null &&
      this.characterController !== null &&
      this.physics.getRigidBody(this.bodyHandle) !== null;
    if (!valid) {
      this.createPhysicsBodies();
    }
    return this.body !== null && this.collider !== null && this.characterController !== null;
  }

  // ==========================================================================
  // PROCEDURAL 1.75m THIRD-PERSON TACTICAL AVATAR
  // ==========================================================================

  private buildThirdPersonAvatar(): AvatarRig {
    const root = new THREE.Group();
    root.name = `PlayerAvatar_${this.id}`;

    const bodyPivot = new THREE.Group();
    root.add(bodyPivot);

    const vestColor = this.resolveTeamAccentColor();
    const vestMat = new THREE.MeshStandardMaterial({
      color: vestColor,
      roughness: 0.52,
      metalness: 0.22,
    });
    const darkUniformMat = new THREE.MeshStandardMaterial({
      color: 0x262d38,
      roughness: 0.82,
      metalness: 0.08,
    });
    const armorTrimMat = new THREE.MeshStandardMaterial({
      color: 0x1a1f28,
      roughness: 0.55,
      metalness: 0.4,
    });
    const bootMat = new THREE.MeshStandardMaterial({
      color: 0x16181c,
      roughness: 0.88,
      metalness: 0.1,
    });
    const helmetMat = new THREE.MeshStandardMaterial({
      color: 0x1f2b3d,
      roughness: 0.45,
      metalness: 0.35,
    });
    const visorMat = new THREE.MeshStandardMaterial({
      color: 0x38d6ff,
      emissive: 0x0e5d82,
      emissiveIntensity: 0.8,
      roughness: 0.12,
      metalness: 0.85,
    });
    const goldBadgeMat = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.GOLD_ACCENT,
      roughness: 0.3,
      metalness: 0.7,
    });
    const gunMat = new THREE.MeshStandardMaterial({
      color: 0x22262c,
      roughness: 0.42,
      metalness: 0.72,
    });

    const addShadowMesh = (
      geo: THREE.BufferGeometry,
      mat: THREE.Material,
      parent: THREE.Object3D,
      x: number,
      y: number,
      z: number
    ): THREE.Mesh => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.castShadow = true;
      m.receiveShadow = true;
      parent.add(m);
      return m;
    };

    // Legs (hip at y = 0.88m down to boots at y = 0)
    const buildLeg = (side: number): THREE.Group => {
      const legGroup = new THREE.Group();
      legGroup.position.set(side * 0.115, 0.88, 0);
      // Thigh
      addShadowMesh(new THREE.BoxGeometry(0.15, 0.42, 0.16), darkUniformMat, legGroup, 0, -0.21, 0);
      // Knee pad
      addShadowMesh(new THREE.BoxGeometry(0.14, 0.11, 0.06), armorTrimMat, legGroup, 0, -0.43, -0.075);
      // Shin
      addShadowMesh(new THREE.BoxGeometry(0.125, 0.34, 0.135), darkUniformMat, legGroup, 0, -0.60, 0.005);
      // Boot
      addShadowMesh(new THREE.BoxGeometry(0.135, 0.12, 0.23), bootMat, legGroup, 0, -0.82, -0.03);
      return legGroup;
    };

    const leftLeg = buildLeg(-1);
    const rightLeg = buildLeg(1);
    bodyPivot.add(leftLeg, rightLeg);

    // Pelvis & tactical utility belt (y = 0.86 .. 0.99)
    addShadowMesh(new THREE.BoxGeometry(0.36, 0.14, 0.22), darkUniformMat, bodyPivot, 0, 0.92, 0);
    addShadowMesh(new THREE.BoxGeometry(0.38, 0.06, 0.24), armorTrimMat, bodyPivot, 0, 0.98, 0);

    // Torso under-suit (y = 0.98 .. 1.44)
    addShadowMesh(new THREE.BoxGeometry(0.37, 0.44, 0.22), darkUniformMat, bodyPivot, 0, 1.21, 0);

    // USTC Blue Tactical Plate Carrier Vest
    addShadowMesh(new THREE.BoxGeometry(0.41, 0.38, 0.27), vestMat, bodyPivot, 0, 1.22, 0);
    // Chest magazine pouches & gold USTC emblem bar
    addShadowMesh(new THREE.BoxGeometry(0.26, 0.11, 0.05), armorTrimMat, bodyPivot, 0, 1.13, -0.15);
    addShadowMesh(new THREE.BoxGeometry(0.14, 0.045, 0.025), goldBadgeMat, bodyPivot, 0.08, 1.32, -0.145);
    // Rear tactical pack
    addShadowMesh(new THREE.BoxGeometry(0.27, 0.30, 0.11), armorTrimMat, bodyPivot, 0, 1.24, 0.175);
    // Shoulder pauldrons
    addShadowMesh(new THREE.BoxGeometry(0.13, 0.12, 0.21), vestMat, bodyPivot, -0.25, 1.37, 0);
    addShadowMesh(new THREE.BoxGeometry(0.13, 0.12, 0.21), vestMat, bodyPivot, 0.25, 1.37, 0);

    // Neck & Tactical Helmeted Head (top of helmet = 1.75m!)
    addShadowMesh(new THREE.CylinderGeometry(0.06, 0.07, 0.08, 8), darkUniformMat, bodyPivot, 0, 1.46, 0);
    const headGroup = new THREE.Group();
    headGroup.position.set(0, 1.50, 0);
    bodyPivot.add(headGroup);

    // Inner head + helmet dome (height 0.25m -> 1.50 + 0.25 = 1.75m)
    addShadowMesh(new THREE.BoxGeometry(0.19, 0.21, 0.20), darkUniformMat, headGroup, 0, 0.11, 0);
    addShadowMesh(new THREE.BoxGeometry(0.225, 0.13, 0.24), helmetMat, headGroup, 0, 0.175, 0.005);
    // Reflective tactical visor facing -Z
    addShadowMesh(new THREE.BoxGeometry(0.195, 0.075, 0.04), visorMat, headGroup, 0, 0.12, -0.105);
    // Helmet blue crest stripe
    addShadowMesh(new THREE.BoxGeometry(0.05, 0.03, 0.22), vestMat, headGroup, 0, 0.245, 0.01);

    // Arms (shoulder pivot at y = 1.38)
    const leftArm = new THREE.Group();
    leftArm.position.set(-0.26, 1.37, 0);
    addShadowMesh(new THREE.BoxGeometry(0.105, 0.27, 0.11), darkUniformMat, leftArm, 0, -0.13, 0);
    addShadowMesh(new THREE.BoxGeometry(0.095, 0.25, 0.10), armorTrimMat, leftArm, 0, -0.35, -0.04);
    // Grapple gauntlet module on left wrist
    addShadowMesh(new THREE.BoxGeometry(0.115, 0.08, 0.12), vestMat, leftArm, 0, -0.43, -0.06);
    const leftHandAnchor = new THREE.Object3D();
    leftHandAnchor.position.set(0, -0.46, -0.10);
    leftArm.add(leftHandAnchor);
    bodyPivot.add(leftArm);

    const rightArm = new THREE.Group();
    rightArm.position.set(0.26, 1.37, 0);
    addShadowMesh(new THREE.BoxGeometry(0.105, 0.27, 0.11), darkUniformMat, rightArm, 0, -0.13, 0);
    addShadowMesh(new THREE.BoxGeometry(0.095, 0.25, 0.10), armorTrimMat, rightArm, 0, -0.35, -0.04);
    bodyPivot.add(rightArm);

    // Third-person rifle held by right arm (pointing forward along -Z when arm is pitched)
    const rifleGroup = new THREE.Group();
    rifleGroup.position.set(-0.04, -0.42, -0.14);
    rifleGroup.rotation.x = Math.PI * 0.5;
    addShadowMesh(new THREE.BoxGeometry(0.055, 0.09, 0.42), gunMat, rifleGroup, 0, 0, -0.12);
    addShadowMesh(new THREE.CylinderGeometry(0.015, 0.015, 0.32, 6), gunMat, rifleGroup, 0, 0.01, -0.44);
    rifleGroup.children[1].rotation.x = Math.PI * 0.5;
    addShadowMesh(new THREE.BoxGeometry(0.04, 0.12, 0.06), armorTrimMat, rifleGroup, 0, -0.09, -0.14);
    addShadowMesh(new THREE.BoxGeometry(0.04, 0.045, 0.09), vestMat, rifleGroup, 0, 0.065, -0.10);
    const weaponMuzzle = new THREE.Object3D();
    weaponMuzzle.position.set(0, 0.01, -0.62);
    rifleGroup.add(weaponMuzzle);
    rightArm.add(rifleGroup);

    // Default combat stance for arms
    rightArm.rotation.x = 1.25;
    leftArm.rotation.x = 1.15;
    leftArm.rotation.z = 0.22;

    return {
      root,
      bodyPivot,
      headGroup,
      leftLeg,
      rightLeg,
      leftArm,
      rightArm,
      leftHandAnchor,
      weaponMuzzle,
      vestMaterial: vestMat,
    };
  }

  private resolveTeamAccentColor(): number {
    if (this.team === 'red') return USTC_COLORS.TEAM_RED;
    if (this.team === 'ffa') return 0x004c97; // Iconic USTC Blue armor vest
    return 0x004c97;
  }

  // ==========================================================================
  // INPUT HANDLERS
  // ==========================================================================

  private handleKeyDown(e: KeyboardEvent): void {
    if (!this.inputEnabled) return;
    this.keysDown.add(e.code);

    if (e.code === 'Space' && !e.repeat) {
      this.jumpBufferTimer = JUMP_BUFFER_TIME;
      this.jumpJustPressed = true;
    }

    if (e.code === 'KeyV' && !e.repeat) {
      this.toggleCameraMode();
    }
  }

  private handleKeyUp(e: KeyboardEvent): void {
    this.keysDown.delete(e.code);
  }

  private handleMouseMove(e: MouseEvent): void {
    if (!this.inputEnabled || !this.pointerLocked || !this.alive) return;
    const dx = clamp(e.movementX, -180, 180);
    const dy = clamp(e.movementY, -180, 180);
    const adsScale = this.isAds ? 0.62 : 1.0;
    this.yaw -= dx * this.mouseSensitivity * adsScale;
    this.pitch = clamp(this.pitch - dy * this.mouseSensitivity * adsScale, -MAX_PITCH, MAX_PITCH);
  }

  private handlePointerLockChange(): void {
    if (typeof document === 'undefined') return;
    this.pointerLocked = document.pointerLockElement !== null;
    if (!this.pointerLocked) {
      this.keysDown.clear();
    }
  }

  private handleWindowBlur(): void {
    this.keysDown.clear();
  }

  requestPointerLock(): void {
    if (!this.domElement || typeof this.domElement.requestPointerLock !== 'function') return;
    try {
      const result = this.domElement.requestPointerLock() as unknown as Promise<void> | undefined;
      if (result && typeof result.catch === 'function') {
        result.catch(() => {
          // Ignore browser gesture rejections
        });
      }
    } catch {
      // Headless or unsupported pointer lock
    }
  }

  exitPointerLock(): void {
    if (typeof document === 'undefined') return;
    if (document.pointerLockElement && typeof document.exitPointerLock === 'function') {
      try {
        document.exitPointerLock();
      } catch {
        // Ignore
      }
    }
  }

  isPointerLocked(): boolean {
    return this.pointerLocked;
  }

  setInputEnabled(enabled: boolean): void {
    this.inputEnabled = enabled;
    if (!enabled) {
      this.keysDown.clear();
      this.jumpJustPressed = false;
      this.jumpBufferTimer = 0;
    }
  }

  setInputOverride(override: Partial<PlayerInputState> | null): void {
    const prevJump = this.inputOverride?.jump ?? false;
    this.inputOverride = override;
    if (override?.jump && !prevJump) {
      this.jumpBufferTimer = JUMP_BUFFER_TIME;
      this.jumpJustPressed = true;
    }
  }

  getMovementInput(): PlayerInputState {
    if (this.inputOverride) {
      return {
        forward: clamp(this.inputOverride.forward ?? 0, -1, 1),
        right: clamp(this.inputOverride.right ?? 0, -1, 1),
        jump: Boolean(this.inputOverride.jump),
        sprint: Boolean(this.inputOverride.sprint),
        crouch: Boolean(this.inputOverride.crouch),
      };
    }
    if (!this.inputEnabled) {
      return { forward: 0, right: 0, jump: false, sprint: false, crouch: false };
    }
    const forward =
      (this.keysDown.has('KeyW') || this.keysDown.has('ArrowUp') ? 1 : 0) -
      (this.keysDown.has('KeyS') || this.keysDown.has('ArrowDown') ? 1 : 0);
    const right =
      (this.keysDown.has('KeyD') || this.keysDown.has('ArrowRight') ? 1 : 0) -
      (this.keysDown.has('KeyA') || this.keysDown.has('ArrowLeft') ? 1 : 0);
    const jump = this.keysDown.has('Space');
    const sprint = this.keysDown.has('ShiftLeft') || this.keysDown.has('ShiftRight');
    const crouch =
      this.keysDown.has('KeyC') ||
      this.keysDown.has('ControlLeft') ||
      this.keysDown.has('ControlRight');

    return { forward, right, jump, sprint, crouch };
  }

  consumeJumpJustPressed(): boolean {
    const pressed = this.jumpJustPressed;
    this.jumpJustPressed = false;
    return pressed;
  }

  // ==========================================================================
  // SIMULATION & FRAME UPDATES
  // ==========================================================================

  /**
   * Fixed-timestep physics update (call inside Engine fixedUpdateCallback).
   */
  fixedUpdate(dt: number): void {
    if (dt <= 0) return;

    this.damageFlash = Math.max(0, this.damageFlash - dt * 2.2);

    if (!this.alive) {
      this.respawnTimer = Math.max(0, this.respawnTimer - dt);
      if (this.autoRespawn && this.respawnTimer <= 0) {
        this.respawn();
      }
      this.jumpJustPressed = false;
      return;
    }

    if (this.spawnProtectionTimer > 0) {
      this.spawnProtectionTimer = Math.max(0, this.spawnProtectionTimer - dt);
    }
    if (this.fallProtectionTimer > 0) {
      this.fallProtectionTimer = Math.max(0, this.fallProtectionTimer - dt);
    }

    // Out-of-combat passive regeneration (+12 HP/s after 5.5s)
    this.timeSinceLastDamage += dt;
    if (this.hp < this.maxHp && this.timeSinceLastDamage >= REGEN_DELAY) {
      this.hp = Math.min(this.maxHp, this.hp + REGEN_RATE * dt);
    }

    if (!this.ensurePhysicsValid()) {
      this.jumpJustPressed = false;
      return;
    }

    const input = this.getMovementInput();
    this.wasGrounded = this.grounded;

    // Crouch check with headroom clearance when trying to stand back up
    if (input.crouch && !this.grappleActive) {
      this.crouching = true;
    } else if (this.crouching) {
      if (this.hasStandingHeadroom()) {
        this.crouching = false;
      }
    }

    const targetEye = this.crouching ? PLAYER_CROUCH_EYE : PLAYER_EYE_HEIGHT;
    this.currentEyeHeight += (targetEye - this.currentEyeHeight) * Math.min(1, dt * 12);

    // Coyote time & jump buffer timers
    if (this.grounded) {
      this.coyoteTimer = COYOTE_TIME;
    } else {
      this.coyoteTimer = Math.max(0, this.coyoteTimer - dt);
    }
    if (this.jumpBufferTimer > 0) {
      this.jumpBufferTimer = Math.max(0, this.jumpBufferTimer - dt);
    }

    // Compute camera-aligned horizontal basis
    this.tmpForward.set(-Math.sin(this.yaw), 0, -Math.cos(this.yaw));
    this.tmpRight.set(Math.cos(this.yaw), 0, -Math.sin(this.yaw));
    this.tmpMoveDir
      .set(0, 0, 0)
      .addScaledVector(this.tmpForward, input.forward)
      .addScaledVector(this.tmpRight, input.right);
    const moveLen = this.tmpMoveDir.length();
    if (moveLen > 1e-4) {
      this.tmpMoveDir.divideScalar(moveLen);
    }

    const wantsSprint =
      input.sprint && input.forward > 0.25 && !this.crouching && !this.isAds && !this.grappleActive;
    this.sprinting = wantsSprint && moveLen > 0.1;

    let maxGroundSpeed = this.crouching
      ? PLAYER_CROUCH_SPEED
      : this.sprinting
        ? PLAYER_SPRINT_SPEED
        : PLAYER_WALK_SPEED;
    if (this.isAds) {
      maxGroundSpeed *= 0.72;
    }

    // Velocity integration (skipped horizontal/gravity damping when GrappleSystem is actively pulling)
    if (!this.grappleActive) {
      const horizSpeed = Math.hypot(this.velocity.x, this.velocity.z);

      if (this.grounded) {
        if (moveLen > 0.05) {
          const desiredVx = this.tmpMoveDir.x * maxGroundSpeed;
          const desiredVz = this.tmpMoveDir.z * maxGroundSpeed;
          // Preserve high-speed slingshot momentum briefly if moving faster than sprint speed
          if (horizSpeed > maxGroundSpeed + 1.2) {
            const blend = Math.min(1, dt * 5.2);
            this.velocity.x += (desiredVx - this.velocity.x) * blend;
            this.velocity.z += (desiredVz - this.velocity.z) * blend;
          } else {
            const accel = 46 * dt;
            const dvx = desiredVx - this.velocity.x;
            const dvz = desiredVz - this.velocity.z;
            const dvLen = Math.hypot(dvx, dvz);
            if (dvLen <= accel || dvLen < 1e-5) {
              this.velocity.x = desiredVx;
              this.velocity.z = desiredVz;
            } else {
              this.velocity.x += (dvx / dvLen) * accel;
              this.velocity.z += (dvz / dvLen) * accel;
            }
          }
        } else {
          // Ground friction
          const friction = horizSpeed > PLAYER_SPRINT_SPEED ? 16 * dt : 34 * dt;
          if (horizSpeed <= friction) {
            this.velocity.x = 0;
            this.velocity.z = 0;
          } else {
            const scale = (horizSpeed - friction) / horizSpeed;
            this.velocity.x *= scale;
            this.velocity.z *= scale;
          }
        }
      } else {
        // Momentum-preserving air control (Apex / Titanfall style)
        if (moveLen > 0.05) {
          const airAccel = 18.0 * dt;
          const proj =
            this.velocity.x * this.tmpMoveDir.x + this.velocity.z * this.tmpMoveDir.z;
          const addSpeed = Math.max(0, maxGroundSpeed - proj);
          if (addSpeed > 0) {
            const applied = Math.min(airAccel, addSpeed);
            this.velocity.x += this.tmpMoveDir.x * applied;
            this.velocity.z += this.tmpMoveDir.z * applied;
          } else {
            // Allow gentle directional steering even above max ground speed
            const steer = 5.5 * dt;
            this.velocity.x += this.tmpMoveDir.x * steer;
            this.velocity.z += this.tmpMoveDir.z * steer;
            const newSpeed = Math.hypot(this.velocity.x, this.velocity.z);
            if (newSpeed > horizSpeed && horizSpeed > maxGroundSpeed) {
              const clampRatio = horizSpeed / newSpeed;
              this.velocity.x *= clampRatio;
              this.velocity.z *= clampRatio;
            }
          }
        } else {
          // Very low air drag so slingshot arcs soar effortlessly across rooftops
          const airDrag = Math.exp(-0.35 * dt);
          this.velocity.x *= airDrag;
          this.velocity.z *= airDrag;
        }
      }

      // Jump execution (coyote time + jump buffer)
      if (this.jumpBufferTimer > 0 && this.coyoteTimer > 0) {
        this.velocity.y = PLAYER_JUMP_SPEED;
        this.grounded = false;
        this.coyoteTimer = 0;
        this.jumpBufferTimer = 0;
      }

      // Apply FPS gravity
      this.velocity.y += PLAYER_GRAVITY * dt;
      if (this.velocity.y < -42) {
        this.velocity.y = -42;
      }
    }

    // Track peak downward speed for fall damage
    if (!this.grounded && this.velocity.y < 0) {
      this.peakFallSpeed = Math.max(this.peakFallSpeed, -this.velocity.y);
    }

    // Toggle snap-to-ground off while ascending or grappling so jumps/slingshots don't stick
    const ctrl = this.characterController!;
    const shouldSnap = !this.grappleActive && this.velocity.y <= 0.15;
    if (shouldSnap !== this.snapEnabled) {
      if (shouldSnap) {
        ctrl.enableSnapToGround(0.35);
      } else {
        ctrl.disableSnapToGround();
      }
      this.snapEnabled = shouldSnap;
    }

    // Solve movement via Rapier KinematicCharacterController
    const desiredDx = this.velocity.x * dt;
    const desiredDy = this.velocity.y * dt;
    const desiredDz = this.velocity.z * dt;

    ctrl.computeColliderMovement(
      this.collider!,
      { x: desiredDx, y: desiredDy, z: desiredDz },
      this.physics.rapier.QueryFilterFlags.EXCLUDE_SENSORS,
      MOVEMENT_FILTER_GROUPS,
      (col) => !this.selfColliderHandles.has(col.handle)
    );

    const moved = ctrl.computedMovement();
    this.position.x += moved.x;
    this.position.y += moved.y;
    this.position.z += moved.z;

    // Arena boundary containment
    const margin = PLAYER_RADIUS + 0.3;
    if (this.position.x < CAMPUS_BOUNDS.minX + margin) {
      this.position.x = CAMPUS_BOUNDS.minX + margin;
      if (this.velocity.x < 0) this.velocity.x = 0;
    } else if (this.position.x > CAMPUS_BOUNDS.maxX - margin) {
      this.position.x = CAMPUS_BOUNDS.maxX - margin;
      if (this.velocity.x > 0) this.velocity.x = 0;
    }
    if (this.position.z < CAMPUS_BOUNDS.minZ + margin) {
      this.position.z = CAMPUS_BOUNDS.minZ + margin;
      if (this.velocity.z < 0) this.velocity.z = 0;
    } else if (this.position.z > CAMPUS_BOUNDS.maxZ - margin) {
      this.position.z = CAMPUS_BOUNDS.maxZ - margin;
      if (this.velocity.z > 0) this.velocity.z = 0;
    }
    if (this.position.y > CAMPUS_BOUNDS.maxY) {
      this.position.y = CAMPUS_BOUNDS.maxY;
      if (this.velocity.y > 0) this.velocity.y = 0;
    }

    // Sync kinematic body & head hitbox positions
    this.body!.setNextKinematicTranslation({
      x: this.position.x,
      y: this.position.y + CAPSULE_CENTER_Y,
      z: this.position.z,
    });
    this.headBody?.setNextKinematicTranslation({
      x: this.position.x,
      y: this.position.y + this.currentEyeHeight,
      z: this.position.z,
    });

    // Update grounded state & ceiling/wall velocity response
    const controllerGrounded = ctrl.computedGrounded() && this.velocity.y <= 0.35;
    this.grounded = controllerGrounded;

    // Detect ceiling bonk
    if (desiredDy > 0.005 && moved.y < desiredDy * 0.25 && this.velocity.y > 0) {
      this.velocity.y = 0;
    }

    // Detect landing & fall damage
    if (this.grounded) {
      if (!this.wasGrounded) {
        if (this.fallProtectionTimer <= 0 && this.peakFallSpeed > FALL_DAMAGE_MIN_SPEED) {
          const dmg = Math.round(
            (this.peakFallSpeed - FALL_DAMAGE_MIN_SPEED) * FALL_DAMAGE_SCALE
          );
          if (dmg > 0) {
            this.applyDamage({
              amount: dmg,
              source: 'fall',
              attackerId: null,
              attackerName: '坠落',
              hitPoint: this.getPosition(),
            });
          }
        }
        // Subtle landing thump footstep
        if (this.peakFallSpeed > 3.5) {
          this.emitFootstep();
        }
      }
      this.peakFallSpeed = 0;
      if (this.velocity.y < 0) {
        this.velocity.y = -0.8; // Tiny downward bias keeps slope contact rock-steady
      }
    }

    // Footsteps while moving on ground
    if (this.grounded && !this.grappleActive) {
      const horizStep = Math.hypot(moved.x, moved.z);
      if (horizStep > 0.002) {
        this.footstepDistance += horizStep;
        const stride = this.crouching ? 1.55 : this.sprinting ? 2.55 : 2.05;
        if (this.footstepDistance >= stride) {
          this.footstepDistance = 0;
          this.emitFootstep();
        }
      }
    }

    // Safety respawn if player ever falls below campus void
    if (this.position.y < CAMPUS_BOUNDS.minY - 6) {
      this.respawn();
    }

    if (!this.grappleActive) {
      this.jumpJustPressed = false;
    }
  }

  /**
   * Per-frame visual update for camera, spring-arm collision, recoil decay & 3P avatar.
   */
  update(dt: number): void {
    if (dt <= 0) return;

    // Smooth decay of visual recoil offsets
    const recoilDecay = Math.exp(-12 * dt);
    this.recoilPitchOffset *= recoilDecay;
    this.recoilYawOffset *= recoilDecay;

    // Subtle camera strafe/grapple roll
    const input = this.getMovementInput();
    const targetRoll = this.alive
      ? -input.right * (this.grappleActive ? 0.045 : 0.018)
      : 0;
    this.cameraRoll += (targetRoll - this.cameraRoll) * Math.min(1, dt * 10);

    this.syncCameraAndAvatar(dt);
  }

  private syncCameraAndAvatar(dt: number): void {
    const eyeY = this.position.y + this.currentEyeHeight;
    const effectivePitch = clamp(this.pitch + this.recoilPitchOffset, -MAX_PITCH, MAX_PITCH);
    const effectiveYaw = this.yaw + this.recoilYawOffset;

    if (this.cameraMode === 'fps') {
      this.camera.position.set(this.position.x, eyeY, this.position.z);
      this.camera.rotation.set(effectivePitch, effectiveYaw, this.cameraRoll);
      this.avatar.root.visible = false;
    } else {
      // Third-person over-the-shoulder camera with spring-arm collision raycast
      this.tmpCamPivot.set(
        this.position.x,
        eyeY + TPS_CAMERA_OFFSET.y,
        this.position.z
      );
      this.tmpCamEuler.set(effectivePitch, effectiveYaw, 0, 'YXZ');
      this.tmpCamQuat.setFromEuler(this.tmpCamEuler);

      this.tmpOffset.set(TPS_CAMERA_OFFSET.x, 0, TPS_CAMERA_OFFSET.z);
      this.tmpOffset.applyQuaternion(this.tmpCamQuat);

      const maxDist = this.tmpOffset.length();
      const rayDir = this.tmpCamDesired.copy(this.tmpOffset).normalize();

      let targetDist = maxDist;
      const hit = this.physics.castRay(
        { x: this.tmpCamPivot.x, y: this.tmpCamPivot.y, z: this.tmpCamPivot.z },
        { x: rayDir.x, y: rayDir.y, z: rayDir.z },
        maxDist,
        this.selfColliderHandles,
        CAMERA_OBSTRUCTION_FILTER_GROUPS,
        true
      );
      if (hit) {
        targetDist = clamp(hit.distance - 0.22, 0.45, maxDist);
      }

      // Snap inward immediately on wall occlusion; ease outward smoothly when clear
      if (targetDist < this.currentTpsDist || dt <= 0) {
        this.currentTpsDist = targetDist;
      } else {
        this.currentTpsDist += (targetDist - this.currentTpsDist) * Math.min(1, dt * 10);
      }

      this.camera.position
        .copy(this.tmpCamPivot)
        .addScaledVector(rayDir, this.currentTpsDist);
      this.camera.rotation.set(effectivePitch, effectiveYaw, this.cameraRoll * 0.5);

      this.avatar.root.visible = this.alive;
    }

    this.updateAvatarAnimation(dt);
  }

  private updateAvatarAnimation(dt: number): void {
    this.avatar.root.position.copy(this.position);
    this.avatar.root.rotation.y = this.yaw;

    const horizSpeed = Math.hypot(this.velocity.x, this.velocity.z);
    if (this.grounded && horizSpeed > 0.25) {
      this.walkAnimPhase += dt * (horizSpeed * 1.9);
    } else if (dt > 0) {
      this.walkAnimPhase += dt * 1.5;
    }

    const crouchT = clamp(
      (PLAYER_EYE_HEIGHT - this.currentEyeHeight) / (PLAYER_EYE_HEIGHT - PLAYER_CROUCH_EYE),
      0,
      1
    );
    this.avatar.bodyPivot.position.y = -crouchT * 0.34;
    this.avatar.bodyPivot.rotation.x = crouchT * 0.14;

    if (!this.grounded) {
      // Airborne / grapple pose
      this.avatar.leftLeg.rotation.x = 0.38;
      this.avatar.rightLeg.rotation.x = -0.25;
    } else if (horizSpeed > 0.25) {
      const amp = clamp(horizSpeed / PLAYER_SPRINT_SPEED, 0.2, 1.0) * (this.crouching ? 0.45 : 0.72);
      this.avatar.leftLeg.rotation.x = Math.sin(this.walkAnimPhase) * amp;
      this.avatar.rightLeg.rotation.x = -Math.sin(this.walkAnimPhase) * amp;
    } else {
      const relax = Math.min(1, dt * 12);
      this.avatar.leftLeg.rotation.x *= 1 - relax;
      this.avatar.rightLeg.rotation.x *= 1 - relax;
    }

    // Head & rifle arms follow pitch
    this.avatar.headGroup.rotation.x = clamp(this.pitch * 0.75, -0.7, 0.7);
    this.avatar.rightArm.rotation.x = 1.28 + clamp(this.pitch * 0.65, -0.85, 0.85);

    if (this.grappleActive && this.grappleTargetWorld) {
      // Extend left arm forward toward grapple line
      this.avatar.leftArm.rotation.x = 1.6 + clamp(this.pitch * 0.8, -0.9, 0.9);
      this.avatar.leftArm.rotation.z = 0.05;
    } else {
      this.avatar.leftArm.rotation.x = 1.18 + clamp(this.pitch * 0.6, -0.8, 0.8);
      this.avatar.leftArm.rotation.z = 0.24;
    }
  }

  private hasStandingHeadroom(): boolean {
    const origin: Vec3 = {
      x: this.position.x,
      y: this.position.y + PLAYER_CROUCH_EYE,
      z: this.position.z,
    };
    const clearanceNeeded = PLAYER_HEIGHT - PLAYER_CROUCH_EYE + 0.06;
    const hit = this.physics.castRay(
      origin,
      { x: 0, y: 1, z: 0 },
      clearanceNeeded,
      this.selfColliderHandles,
      GROUND_CHECK_FILTER_GROUPS,
      true
    );
    return hit === null;
  }

  private emitFootstep(): void {
    const hit = this.physics.castRay(
      { x: this.position.x, y: this.position.y + 0.2, z: this.position.z },
      { x: 0, y: -1, z: 0 },
      0.65,
      this.selfColliderHandles,
      GROUND_CHECK_FILTER_GROUPS,
      true
    );
    const material: MaterialType = hit?.meta.material ?? 'concrete';
    this.events.emit('audio:footstep', {
      material,
      position: this.getPosition(),
      isPlayer: true,
    });
  }

  // ==========================================================================
  // DAMAGE, IMPULSE, RESPAWN & DamageableEntity IMPLEMENTATION
  // ==========================================================================

  getPosition(): Vec3 {
    return { x: this.position.x, y: this.position.y, z: this.position.z };
  }

  getCenterPosition(): Vec3 {
    return {
      x: this.position.x,
      y: this.position.y + this.currentEyeHeight * 0.56,
      z: this.position.z,
    };
  }

  getEyePosition(): Vec3 {
    return {
      x: this.position.x,
      y: this.position.y + this.currentEyeHeight,
      z: this.position.z,
    };
  }

  getVelocity(): Vec3 {
    return { x: this.velocity.x, y: this.velocity.y, z: this.velocity.z };
  }

  setVelocity(v: Vec3): void {
    this.velocity.set(v.x, v.y, v.z);
  }

  addVelocity(dv: Vec3): void {
    this.velocity.x += dv.x;
    this.velocity.y += dv.y;
    this.velocity.z += dv.z;
    if (dv.y > 1.0) {
      this.grounded = false;
    }
  }

  getHorizontalSpeed(): number {
    return Math.hypot(this.velocity.x, this.velocity.z);
  }

  getColliderHandle(): number {
    return this.colliderHandle;
  }

  getHeadColliderHandle(): number | null {
    return this.headColliderHandle !== -1 ? this.headColliderHandle : null;
  }

  getSelfColliderHandles(): Set<number> {
    return this.selfColliderHandles;
  }

  applyImpulse(impulse: Vec3): void {
    if (!this.alive) return;
    // Convert momentum impulse (kg*m/s) to velocity delta using PLAYER_MASS, capped safely
    let dvx = impulse.x / PLAYER_MASS;
    let dvy = impulse.y / PLAYER_MASS;
    let dvz = impulse.z / PLAYER_MASS;
    const mag = Math.hypot(dvx, dvy, dvz);
    const maxKick = 18.0;
    if (mag > maxKick) {
      const s = maxKick / mag;
      dvx *= s;
      dvy *= s;
      dvz *= s;
    }
    this.velocity.x += dvx;
    this.velocity.y += dvy;
    this.velocity.z += dvz;
    if (dvy > 1.2) {
      this.grounded = false;
    }
  }

  applyDamage(info: DamageInfo): void {
    if (!this.alive || this.spawnProtectionTimer > 0 || info.amount <= 0) return;

    this.hp = Math.max(0, this.hp - info.amount);
    this.timeSinceLastDamage = 0;
    this.damageFlash = clamp(this.damageFlash + 0.35 + info.amount / 110, 0, 1);

    if (info.impulse) {
      this.applyImpulse(info.impulse);
    }

    this.events.emit('vfx:damageIndicator', {
      sourcePos: info.hitPoint,
      amount: info.amount,
      source: info.source,
    });

    const shakeBase =
      info.source === 'bomb'
        ? 0.42
        : info.source === 'debris'
          ? 0.38
          : Math.min(0.24, 0.05 + info.amount * 0.004);
    this.events.emit('vfx:screenShake', {
      intensity: shakeBase,
      duration: info.source === 'bomb' || info.source === 'debris' ? 0.35 : 0.16,
    });

    this.events.emit('combat:damage', {
      victimId: this.id,
      victimName: this.name,
      victimTeam: this.team,
      info,
      remainingHp: this.hp,
    });

    if (this.hp <= 0) {
      this.alive = false;
      this.respawnTimer = PLAYER_RESPAWN_TIME;
      this.grappleActive = false;
      this.grappleTargetWorld = null;
      this.avatar.root.visible = false;
      this.velocity.set(0, 0, 0);

      // Resolve attacker team if entity provider is connected
      let attackerTeam: TeamId = 'ffa';
      if (info.attackerId && this.getEntitiesFn) {
        const attacker = this.getEntitiesFn().find((e) => e.id === info.attackerId);
        if (attacker) {
          attackerTeam = attacker.team;
        }
      }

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
  }

  respawn(spawnOverride?: SpawnPoint): void {
    const spawn = spawnOverride ?? this.getSpawnPointFn?.() ?? {
      pos: { x: 0, y: 0.2, z: 16 },
      yaw: 0,
    };
    this.alive = true;
    this.hp = this.maxHp;
    this.respawnTimer = 0;
    this.spawnProtectionTimer = SPAWN_PROTECTION_DURATION;
    this.timeSinceLastDamage = REGEN_DELAY;
    this.fallProtectionTimer = 1.0;
    this.peakFallSpeed = 0;
    this.damageFlash = 0;
    this.crouching = false;
    this.sprinting = false;
    this.grappleActive = false;
    this.grappleTargetWorld = null;
    this.currentEyeHeight = PLAYER_EYE_HEIGHT;
    this.velocity.set(0, 0, 0);

    this.teleport(spawn.pos, spawn.yaw);
    this.syncCameraAndAvatar(0);
  }

  reset(spawn?: SpawnPoint, team?: TeamId, name?: string): void {
    if (team !== undefined) {
      this.team = team;
      this.avatar.vestMaterial.color.setHex(this.resolveTeamAccentColor());
    }
    if (name !== undefined) {
      this.name = name;
    }
    this.keysDown.clear();
    this.inputOverride = null;
    this.recoilPitchOffset = 0;
    this.recoilYawOffset = 0;
    this.cameraRoll = 0;
    this.pitch = 0;
    this.ensurePhysicsValid();
    this.respawn(spawn);
  }

  teleport(pos: Vec3, yaw?: number): void {
    this.position.set(pos.x, pos.y, pos.z);
    if (yaw !== undefined) {
      this.yaw = yaw;
    }
    if (this.body && this.physics.getRigidBody(this.bodyHandle)) {
      this.body.setTranslation(
        { x: pos.x, y: pos.y + CAPSULE_CENTER_Y, z: pos.z },
        true
      );
      this.body.setNextKinematicTranslation({
        x: pos.x,
        y: pos.y + CAPSULE_CENTER_Y,
        z: pos.z,
      });
    }
    if (this.headBody && this.physics.getRigidBody(this.headBodyHandle)) {
      this.headBody.setTranslation(
        { x: pos.x, y: pos.y + this.currentEyeHeight, z: pos.z },
        true
      );
      this.headBody.setNextKinematicTranslation({
        x: pos.x,
        y: pos.y + this.currentEyeHeight,
        z: pos.z,
      });
    }
  }

  // ==========================================================================
  // GETTERS, SETTERS & CROSS-MODULE COORDINATION
  // ==========================================================================

  setSpawnPointProvider(fn: () => SpawnPoint): void {
    this.getSpawnPointFn = fn;
  }

  setEntitiesProvider(fn: () => DamageableEntity[]): void {
    this.getEntitiesFn = fn;
  }

  isGrounded(): boolean {
    return this.grounded;
  }

  isCrouching(): boolean {
    return this.crouching;
  }

  isSprinting(): boolean {
    return this.sprinting;
  }

  setAds(ads: boolean): void {
    this.isAds = ads;
  }

  isAimingDownSights(): boolean {
    return this.isAds;
  }

  setGrappleActive(active: boolean, targetPoint?: Vec3 | null): void {
    this.grappleActive = active;
    if (active && targetPoint) {
      if (!this.grappleTargetWorld) {
        this.grappleTargetWorld = new THREE.Vector3();
      }
      this.grappleTargetWorld.set(targetPoint.x, targetPoint.y, targetPoint.z);
    } else if (!active) {
      this.grappleTargetWorld = null;
    }
  }

  isGrappleActive(): boolean {
    return this.grappleActive;
  }

  grantFallProtection(seconds: number): void {
    this.fallProtectionTimer = Math.max(this.fallProtectionTimer, seconds);
    this.peakFallSpeed = 0;
  }

  setSpawnProtection(seconds: number): void {
    this.spawnProtectionTimer = Math.max(0, seconds);
  }

  addRecoil(pitchKick: number, yawKick: number): void {
    this.pitch = clamp(this.pitch + pitchKick * 0.55, -MAX_PITCH, MAX_PITCH);
    this.yaw += yawKick * 0.45;
    this.recoilPitchOffset = clamp(this.recoilPitchOffset + pitchKick * 0.45, -0.18, 0.24);
    this.recoilYawOffset = clamp(this.recoilYawOffset + yawKick * 0.55, -0.12, 0.12);
  }

  getYaw(): number {
    return this.yaw;
  }

  getPitch(): number {
    return this.pitch;
  }

  setLookAngles(yaw: number, pitch: number): void {
    this.yaw = yaw;
    this.pitch = clamp(pitch, -MAX_PITCH, MAX_PITCH);
    this.syncCameraAndAvatar(0);
  }

  getForwardDirection(target = new THREE.Vector3()): THREE.Vector3 {
    const cosP = Math.cos(this.pitch);
    target.set(
      -Math.sin(this.yaw) * cosP,
      Math.sin(this.pitch),
      -Math.cos(this.yaw) * cosP
    );
    return target.normalize();
  }

  getCameraMode(): CameraMode {
    return this.cameraMode;
  }

  setCameraMode(mode: CameraMode): void {
    if (this.cameraMode === mode) return;
    this.cameraMode = mode;
    this.avatar.root.visible = mode === 'tps' && this.alive;
    this.syncCameraAndAvatar(0);
  }

  toggleCameraMode(): CameraMode {
    const next: CameraMode = this.cameraMode === 'fps' ? 'tps' : 'fps';
    this.setCameraMode(next);
    return next;
  }

  setMouseSensitivity(sensitivity: number): void {
    this.mouseSensitivity = clamp(sensitivity, 0.0004, 0.012);
  }

  getMouseSensitivity(): number {
    return this.mouseSensitivity;
  }

  getRespawnTimer(): number {
    return this.respawnTimer;
  }

  getDamageFlash(): number {
    return this.damageFlash;
  }

  getLeftHandWorldPosition(out = new THREE.Vector3()): THREE.Vector3 {
    if (this.cameraMode === 'tps' && this.avatar.root.visible) {
      this.avatar.root.updateMatrixWorld(true);
      this.avatar.leftHandAnchor.getWorldPosition(out);
      return out;
    }
    // In FPS mode, anchor cleanly at the lower-left gauntlet wrist just outside the near-left edge
    // so the grapple cable enters seamlessly without exposing a floating cylinder end-cap
    this.camera.updateMatrixWorld(true);
    this.tmpWorldPos.set(-0.25, -0.21, -0.22);
    out.copy(this.tmpWorldPos).applyMatrix4(this.camera.matrixWorld);
    return out;
  }

  getThirdPersonMuzzleWorldPosition(out = new THREE.Vector3()): THREE.Vector3 {
    this.avatar.root.updateMatrixWorld(true);
    this.avatar.weaponMuzzle.getWorldPosition(out);
    return out;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    if (typeof window !== 'undefined') {
      window.removeEventListener('keydown', this.onKeyDownBound);
      window.removeEventListener('keyup', this.onKeyUpBound);
      window.removeEventListener('mousemove', this.onMouseMoveBound);
      window.removeEventListener('blur', this.onBlurBound);
    }
    if (typeof document !== 'undefined') {
      document.removeEventListener('pointerlockchange', this.onPointerLockChangeBound);
    }

    this.destroyPhysicsBodies();

    const disposedGeos = new Set<THREE.BufferGeometry>();
    const disposedMats = new Set<THREE.Material>();
    this.avatar.root.traverse((obj) => {
      if (obj instanceof THREE.Mesh) {
        if (!disposedGeos.has(obj.geometry)) {
          obj.geometry.dispose();
          disposedGeos.add(obj.geometry);
        }
        const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
        for (const m of mats) {
          if (!disposedMats.has(m)) {
            m.dispose();
            disposedMats.add(m);
          }
        }
      }
    });
    this.scene.remove(this.avatar.root);
  }
}
