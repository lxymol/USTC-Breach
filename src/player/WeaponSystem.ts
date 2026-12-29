import * as THREE from 'three';
import {
  CAMERA_ADS_FOV,
  CAMERA_FOV,
  COLLISION_GROUP,
  HEADSHOT_MULTIPLIER,
  PLAYER_HEAD_RADIUS,
  PLAYER_SPRINT_SPEED,
  USTC_COLORS,
  WEAPONS,
  makeCollisionGroups,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type {
  DamageableEntity,
  IDestructionSystem,
  ITreeSystem,
  Vec3,
  WeaponConfig,
  WeaponHUDState,
  WeaponId,
} from '../core/types';
import type { PlayerController } from './PlayerController';

export interface WeaponSystemOptions {
  player: PlayerController;
  physics: PhysicsWorld;
  camera: THREE.PerspectiveCamera;
  scene: THREE.Scene;
  events: EventBus;
  destructionSystem: IDestructionSystem;
  treeSystem?: ITreeSystem;
  getEntities: () => DamageableEntity[];
}

interface WeaponAmmoState {
  ammo: number;
  reserve: number;
}

interface RifleModelRig {
  group: THREE.Group;
  magNode: THREE.Group;
  muzzleNode: THREE.Object3D;
  reticleDot: THREE.Mesh;
}

interface ShotgunModelRig {
  group: THREE.Group;
  pumpNode: THREE.Group;
  muzzleNode: THREE.Object3D;
}

const BALLISTIC_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.ALL,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.BOT |
    COLLISION_GROUP.DEBRIS |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE
);

const TPS_AIM_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.ALL,
  COLLISION_GROUP.WORLD |
    COLLISION_GROUP.BOT |
    COLLISION_GROUP.PROP |
    COLLISION_GROUP.TREE |
    COLLISION_GROUP.DEBRIS
);

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t;
}

/**
 * Dual-weapon FPS/TPS firearm system (QBZ-191 Tactical Rifle & M870 Breacher Shotgun).
 * Renders a detailed procedural 3D first-person viewmodel attached to the camera with
 * glowing holographic ADS optic, walk bob, mouse sway, recoil kick, reload & weapon-swap
 * animations, plus multi-material raycast ballistics, headshots, destruction & debris impulses.
 */
export class WeaponSystem {
  private readonly player: PlayerController;
  private readonly physics: PhysicsWorld;
  private readonly camera: THREE.PerspectiveCamera;
  private readonly scene: THREE.Scene;
  private readonly events: EventBus;
  private destructionSystem: IDestructionSystem;
  private treeSystem: ITreeSystem | null;
  private getEntities: () => DamageableEntity[];

  private activeWeapon: WeaponId = 'rifle';
  private pendingWeapon: WeaponId | null = null;
  private readonly ammoState: Record<WeaponId, WeaponAmmoState> = {
    rifle: { ammo: WEAPONS.rifle.magSize, reserve: WEAPONS.rifle.reserveAmmo },
    shotgun: { ammo: WEAPONS.shotgun.magSize, reserve: WEAPONS.shotgun.reserveAmmo },
  };

  // Firing, reload, switch & ADS timers
  private fireCooldown = 0;
  private reloading = false;
  private reloadElapsed = 0;
  private switchProgress = 1; // 0 = lowered, 1 = raised
  private adsProgress = 0;
  private spreadBloom = 0;
  private pumpAnim = 0;

  // Input flags
  private inputEnabled = true;
  private triggerDown = false;
  private triggerConsumed = false;
  private adsDown = false;

  // Procedural viewmodel motion state
  private readonly viewmodelRoot = new THREE.Group();
  private readonly swayGroup = new THREE.Group();
  private readonly rifleRig: RifleModelRig;
  private readonly shotgunRig: ShotgunModelRig;
  private bobPhase = 0;
  private swayX = 0;
  private swayY = 0;
  private recoilKickZ = 0;
  private recoilKickPitch = 0;
  private recoilKickRoll = 0;
  private lastPlayerYaw = 0;
  private lastPlayerPitch = 0;

  // Reusable scratch math objects
  private readonly tmpOrigin = new THREE.Vector3();
  private readonly tmpDir = new THREE.Vector3();
  private readonly tmpRight = new THREE.Vector3();
  private readonly tmpUp = new THREE.Vector3();
  private readonly tmpPelletDir = new THREE.Vector3();
  private readonly tmpMuzzle = new THREE.Vector3();
  private readonly tmpTarget = new THREE.Vector3();

  // Bound DOM listeners
  private readonly onMouseDownBound: (e: MouseEvent) => void;
  private readonly onMouseUpBound: (e: MouseEvent) => void;
  private readonly onWheelBound: (e: WheelEvent) => void;
  private readonly onKeyDownBound: (e: KeyboardEvent) => void;
  private readonly onContextMenuBound: (e: MouseEvent) => void;
  private readonly onBlurBound: () => void;
  private disposed = false;

  constructor(options: WeaponSystemOptions) {
    this.player = options.player;
    this.physics = options.physics;
    this.camera = options.camera;
    this.scene = options.scene;
    this.events = options.events;
    this.destructionSystem = options.destructionSystem;
    this.treeSystem = options.treeSystem ?? null;
    this.getEntities = options.getEntities;

    // Ensure camera is in the scene graph so camera-attached viewmodels render
    if (!this.camera.parent) {
      this.scene.add(this.camera);
    }

    this.viewmodelRoot.name = 'PlayerViewmodelRoot';
    this.viewmodelRoot.add(this.swayGroup);
    this.camera.add(this.viewmodelRoot);

    this.rifleRig = this.buildRifleViewmodel();
    this.shotgunRig = this.buildShotgunViewmodel();
    this.swayGroup.add(this.rifleRig.group);
    this.swayGroup.add(this.shotgunRig.group);
    this.rifleRig.group.visible = true;
    this.shotgunRig.group.visible = false;

    this.lastPlayerYaw = this.player.getYaw();
    this.lastPlayerPitch = this.player.getPitch();

    this.onMouseDownBound = this.handleMouseDown.bind(this);
    this.onMouseUpBound = this.handleMouseUp.bind(this);
    this.onWheelBound = this.handleWheel.bind(this);
    this.onKeyDownBound = this.handleKeyDown.bind(this);
    this.onContextMenuBound = this.handleContextMenu.bind(this);
    this.onBlurBound = this.handleBlur.bind(this);

    if (typeof window !== 'undefined') {
      window.addEventListener('mousedown', this.onMouseDownBound);
      window.addEventListener('mouseup', this.onMouseUpBound);
      window.addEventListener('wheel', this.onWheelBound, { passive: true });
      window.addEventListener('keydown', this.onKeyDownBound);
      window.addEventListener('contextmenu', this.onContextMenuBound);
      window.addEventListener('blur', this.onBlurBound);
    }
  }

  // ==========================================================================
  // PROCEDURAL 3D FIRST-PERSON VIEWMODELS
  // ==========================================================================

  private buildRifleViewmodel(): RifleModelRig {
    const group = new THREE.Group();
    group.name = 'QBZ191_RifleViewmodel';

    const gunMetal = new THREE.MeshStandardMaterial({
      color: 0x262b33,
      roughness: 0.36,
      metalness: 0.78,
    });
    const polymerDark = new THREE.MeshStandardMaterial({
      color: 0x1a1e24,
      roughness: 0.76,
      metalness: 0.14,
    });
    const steelLight = new THREE.MeshStandardMaterial({
      color: 0x4b5563,
      roughness: 0.32,
      metalness: 0.85,
    });
    const ustcAccent = new THREE.MeshStandardMaterial({
      color: 0x004c97,
      roughness: 0.44,
      metalness: 0.35,
    });
    const gloveMat = new THREE.MeshStandardMaterial({
      color: 0x202630,
      roughness: 0.85,
      metalness: 0.08,
    });
    const opticGlass = new THREE.MeshStandardMaterial({
      color: 0x5de6b8,
      transparent: true,
      opacity: 0.16,
      roughness: 0.05,
      metalness: 0.2,
      side: THREE.DoubleSide,
      depthWrite: false,
    });
    const reticleMat = new THREE.MeshBasicMaterial({
      color: 0x34ff8a,
      depthTest: true,
    });

    const addPart = (
      geo: THREE.BufferGeometry,
      mat: THREE.Material,
      parent: THREE.Object3D,
      x: number,
      y: number,
      z: number,
      rx = 0,
      ry = 0,
      rz = 0
    ): THREE.Mesh => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.rotation.set(rx, ry, rz);
      parent.add(m);
      return m;
    };

    // Upper & lower receiver
    addPart(new THREE.BoxGeometry(0.056, 0.072, 0.32), gunMetal, group, 0, 0, -0.02);
    addPart(new THREE.BoxGeometry(0.052, 0.042, 0.24), polymerDark, group, 0, -0.046, 0.0);
    // USTC Blue tactical side rail accent strips
    addPart(new THREE.BoxGeometry(0.060, 0.012, 0.20), ustcAccent, group, 0, 0.012, -0.04);

    // Top Picatinny rail
    addPart(new THREE.BoxGeometry(0.026, 0.012, 0.36), steelLight, group, 0, 0.042, -0.07);

    // Ventilated free-float handguard
    addPart(new THREE.BoxGeometry(0.050, 0.056, 0.24), polymerDark, group, 0, 0.002, -0.28);
    // Angled tactical foregrip
    addPart(new THREE.BoxGeometry(0.032, 0.062, 0.044), polymerDark, group, 0, -0.052, -0.28, 0.32, 0, 0);

    // Barrel + slotted muzzle brake/suppressor
    addPart(
      new THREE.CylinderGeometry(0.011, 0.012, 0.22, 10),
      steelLight,
      group,
      0,
      0.008,
      -0.46,
      Math.PI * 0.5
    );
    addPart(
      new THREE.CylinderGeometry(0.019, 0.018, 0.09, 10),
      gunMetal,
      group,
      0,
      0.008,
      -0.57,
      Math.PI * 0.5
    );

    // Holographic Reflex Sight (wide open panoramic frame centered on x=0, lens y=0.085 for exact ADS & hipfire centering)
    const opticGroup = new THREE.Group();
    opticGroup.position.set(0, 0.048, -0.02);
    group.add(opticGroup);
    // Low-profile Picatinny riser base
    addPart(new THREE.BoxGeometry(0.054, 0.015, 0.054), gunMetal, opticGroup, 0, 0.0075, 0);
    // Sleek open-frame left, right, and top hood rails (shallow depth prevents hipfire parallax clipping)
    addPart(new THREE.BoxGeometry(0.0048, 0.044, 0.030), gunMetal, opticGroup, -0.0265, 0.036, 0.002);
    addPart(new THREE.BoxGeometry(0.0048, 0.044, 0.030), gunMetal, opticGroup, 0.0265, 0.036, 0.002);
    addPart(new THREE.BoxGeometry(0.0578, 0.0048, 0.030), gunMetal, opticGroup, 0, 0.058, 0.002);
    // Translucent anti-reflective lens glass
    addPart(new THREE.PlaneGeometry(0.048, 0.040), opticGlass, opticGroup, 0, 0.037, 0.006);
    // Glowing holographic green center dot, halo ring & 4 micro-ticks centered cleanly inside window
    const reticleDot = addPart(
      new THREE.CircleGeometry(0.0017, 14),
      reticleMat,
      opticGroup,
      0,
      0.037,
      0.008
    );
    addPart(new THREE.RingGeometry(0.006, 0.0073, 28), reticleMat, opticGroup, 0, 0.037, 0.008);
    addPart(new THREE.PlaneGeometry(0.0032, 0.0011), reticleMat, opticGroup, -0.0088, 0.037, 0.008);
    addPart(new THREE.PlaneGeometry(0.0032, 0.0011), reticleMat, opticGroup, 0.0088, 0.037, 0.008);
    addPart(new THREE.PlaneGeometry(0.0011, 0.0032), reticleMat, opticGroup, 0, 0.0458, 0.008);
    addPart(new THREE.PlaneGeometry(0.0011, 0.0032), reticleMat, opticGroup, 0, 0.0282, 0.008);

    // Rear cheek-rest stock & pistol grip
    addPart(new THREE.BoxGeometry(0.048, 0.078, 0.21), polymerDark, group, 0, -0.012, 0.21);
    addPart(new THREE.BoxGeometry(0.036, 0.11, 0.048), polymerDark, group, 0, -0.105, 0.06, -0.28, 0, 0);

    // Animated curved magazine node
    const magNode = new THREE.Group();
    magNode.position.set(0, -0.065, -0.10);
    addPart(new THREE.BoxGeometry(0.032, 0.135, 0.062), polymerDark, magNode, 0, -0.065, 0, 0.14, 0, 0);
    addPart(new THREE.BoxGeometry(0.035, 0.016, 0.066), ustcAccent, magNode, 0, -0.125, -0.008, 0.14, 0, 0);
    group.add(magNode);

    // Stylized tactical left hand & slim dark sleeve with USTC Blue wrist accent
    const sleeveMat = new THREE.MeshStandardMaterial({
      color: 0x1e2531,
      roughness: 0.78,
      metalness: 0.12,
    });
    addPart(new THREE.BoxGeometry(0.062, 0.056, 0.082), gloveMat, group, -0.018, -0.066, -0.28, 0.18, 0.25, 0.12);
    addPart(new THREE.BoxGeometry(0.064, 0.060, 0.24), sleeveMat, group, -0.092, -0.155, -0.14, 0.44, 0.46, 0.16);
    addPart(new THREE.BoxGeometry(0.067, 0.063, 0.032), ustcAccent, group, -0.055, -0.110, -0.22, 0.44, 0.46, 0.16);

    // World-space muzzle tip marker
    const muzzleNode = new THREE.Object3D();
    muzzleNode.position.set(0, 0.008, -0.63);
    group.add(muzzleNode);

    return { group, magNode, muzzleNode, reticleDot };
  }

  private buildShotgunViewmodel(): ShotgunModelRig {
    const group = new THREE.Group();
    group.name = 'M870_ShotgunViewmodel';

    const steelDark = new THREE.MeshStandardMaterial({
      color: 0x1e2228,
      roughness: 0.38,
      metalness: 0.82,
    });
    const polymer = new THREE.MeshStandardMaterial({
      color: 0x26282b,
      roughness: 0.82,
      metalness: 0.1,
    });
    const shellRed = new THREE.MeshStandardMaterial({
      color: 0xb52424,
      roughness: 0.5,
      metalness: 0.15,
    });
    const brass = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.GOLD_ACCENT,
      roughness: 0.3,
      metalness: 0.85,
    });
    const ustcCuff = new THREE.MeshStandardMaterial({
      color: 0x004c97,
      roughness: 0.48,
      metalness: 0.32,
    });
    const tritiumMat = new THREE.MeshBasicMaterial({ color: 0x55ff88 });

    const addPart = (
      geo: THREE.BufferGeometry,
      mat: THREE.Material,
      parent: THREE.Object3D,
      x: number,
      y: number,
      z: number,
      rx = 0,
      ry = 0,
      rz = 0
    ): THREE.Mesh => {
      const m = new THREE.Mesh(geo, mat);
      m.position.set(x, y, z);
      m.rotation.set(rx, ry, rz);
      parent.add(m);
      return m;
    };

    // Heavy steel receiver
    addPart(new THREE.BoxGeometry(0.058, 0.078, 0.28), steelDark, group, 0, 0, -0.01);
    // Side saddle shell rack (4 red 12-gauge shells on left side)
    for (let i = 0; i < 4; i++) {
      const sz = -0.09 + i * 0.038;
      addPart(new THREE.CylinderGeometry(0.009, 0.009, 0.048, 8), shellRed, group, -0.036, 0.004, sz);
      addPart(new THREE.CylinderGeometry(0.0095, 0.0095, 0.014, 8), brass, group, -0.036, -0.02, sz);
    }

    // Heavy top barrel & under-barrel magazine tube
    addPart(
      new THREE.CylinderGeometry(0.016, 0.017, 0.56, 10),
      steelDark,
      group,
      0,
      0.022,
      -0.41,
      Math.PI * 0.5
    );
    addPart(
      new THREE.CylinderGeometry(0.014, 0.014, 0.48, 10),
      steelDark,
      group,
      0,
      -0.014,
      -0.37,
      Math.PI * 0.5
    );
    // Breacher toothed choke tip
    addPart(
      new THREE.CylinderGeometry(0.021, 0.019, 0.055, 8),
      steelDark,
      group,
      0,
      0.022,
      -0.68,
      Math.PI * 0.5
    );

    // Ghost-ring rear sight + glowing tritium front bead (aligned at y=0.058)
    addPart(new THREE.TorusGeometry(0.013, 0.0028, 8, 18), steelDark, group, 0, 0.054, 0.08);
    addPart(new THREE.BoxGeometry(0.008, 0.022, 0.012), steelDark, group, 0, 0.048, -0.64);
    addPart(new THREE.SphereGeometry(0.0038, 8, 8), tritiumMat, group, 0, 0.058, -0.64);

    // Pump-action sliding forend + bracing left hand
    const pumpNode = new THREE.Group();
    pumpNode.position.set(0, -0.014, -0.34);
    addPart(
      new THREE.CylinderGeometry(0.027, 0.027, 0.19, 10),
      polymer,
      pumpNode,
      0,
      0,
      0,
      Math.PI * 0.5
    );
    addPart(new THREE.BoxGeometry(0.068, 0.062, 0.088), polymer, pumpNode, -0.015, -0.036, 0.01, 0.14, 0.22, 0.1);
    addPart(new THREE.BoxGeometry(0.074, 0.072, 0.25), ustcCuff, pumpNode, -0.095, -0.11, 0.14, 0.36, 0.45, 0.16);
    group.add(pumpNode);

    // Stock & pistol grip
    addPart(new THREE.BoxGeometry(0.048, 0.076, 0.22), polymer, group, 0, -0.018, 0.22);
    addPart(new THREE.BoxGeometry(0.038, 0.115, 0.048), polymer, group, 0, -0.10, 0.08, -0.32, 0, 0);

    const muzzleNode = new THREE.Object3D();
    muzzleNode.position.set(0, 0.022, -0.72);
    group.add(muzzleNode);

    return { group, pumpNode, muzzleNode };
  }

  // ==========================================================================
  // INPUT HANDLING & PUBLIC CONTROLS
  // ==========================================================================

  private handleMouseDown(e: MouseEvent): void {
    if (!this.inputEnabled || !this.player.isPointerLocked() || !this.player.alive) return;
    if (e.button === 0) {
      this.triggerDown = true;
      this.triggerConsumed = false;
    } else if (e.button === 2) {
      this.adsDown = true;
    }
  }

  private handleMouseUp(e: MouseEvent): void {
    if (e.button === 0) {
      this.triggerDown = false;
      this.triggerConsumed = false;
    } else if (e.button === 2) {
      this.adsDown = false;
    }
  }

  private handleWheel(e: WheelEvent): void {
    if (!this.inputEnabled || !this.player.isPointerLocked() || !this.player.alive) return;
    if (Math.abs(e.deltaY) < 4) return;
    const next: WeaponId = this.activeWeapon === 'rifle' ? 'shotgun' : 'rifle';
    this.selectWeapon(next);
  }

  private handleKeyDown(e: KeyboardEvent): void {
    if (!this.inputEnabled || !this.player.alive) return;
    if (e.repeat) return;

    if (e.code === 'Digit1') {
      this.selectWeapon('rifle');
    } else if (e.code === 'Digit2') {
      this.selectWeapon('shotgun');
    } else if (e.code === 'KeyR') {
      this.reload();
    }
  }

  private handleContextMenu(e: MouseEvent): void {
    if (this.inputEnabled && this.player.isPointerLocked()) {
      e.preventDefault();
    }
  }

  private handleBlur(): void {
    this.triggerDown = false;
    this.adsDown = false;
  }

  setInputEnabled(enabled: boolean): void {
    this.inputEnabled = enabled;
    if (!enabled) {
      this.triggerDown = false;
      this.adsDown = false;
      this.player.setAds(false);
    }
  }

  setTriggerDown(down: boolean): void {
    this.triggerDown = down;
    if (!down) this.triggerConsumed = false;
  }

  setAdsDown(down: boolean): void {
    this.adsDown = down;
  }

  selectWeapon(id: WeaponId): void {
    if (id === this.activeWeapon && this.pendingWeapon === null) return;
    if (id === this.pendingWeapon) return;

    this.reloading = false;
    this.reloadElapsed = 0;
    this.pendingWeapon = id;
    this.triggerConsumed = false;
    this.events.emit('audio:ui', { kind: 'click' });
  }

  reload(): boolean {
    if (!this.player.alive || this.reloading || this.pendingWeapon !== null) return false;
    const cfg = WEAPONS[this.activeWeapon];
    const state = this.ammoState[this.activeWeapon];
    if (state.ammo >= cfg.magSize || state.reserve <= 0) return false;

    this.reloading = true;
    this.reloadElapsed = 0;
    this.events.emit('audio:reload', {
      weapon: this.activeWeapon,
      position: this.player.getEyePosition(),
    });
    return true;
  }

  /**
   * Fires a single shot immediately if ready (useful for tests/automation).
   */
  fireOnce(): boolean {
    if (!this.player.alive || this.reloading || this.pendingWeapon !== null) return false;
    if (this.fireCooldown > 0) return false;
    return this.executeShot();
  }

  // ==========================================================================
  // UPDATE LOOP
  // ==========================================================================

  update(dt: number): void {
    if (dt <= 0) return;

    this.fireCooldown = Math.max(0, this.fireCooldown - dt);
    this.spreadBloom = Math.max(0, this.spreadBloom - dt * 0.085);
    this.pumpAnim = Math.max(0, this.pumpAnim - dt * 2.2);

    // Handle weapon swap lower/raise transition
    if (this.pendingWeapon !== null) {
      this.switchProgress -= dt * 5.2;
      if (this.switchProgress <= 0) {
        this.switchProgress = 0;
        this.activeWeapon = this.pendingWeapon;
        this.pendingWeapon = null;
        this.rifleRig.group.visible = this.activeWeapon === 'rifle';
        this.shotgunRig.group.visible = this.activeWeapon === 'shotgun';
      }
    } else if (this.switchProgress < 1) {
      this.switchProgress = Math.min(1, this.switchProgress + dt * 5.2);
    }

    // Handle reload completion
    if (this.reloading) {
      const cfg = WEAPONS[this.activeWeapon];
      this.reloadElapsed += dt;
      if (this.reloadElapsed >= cfg.reloadTime) {
        const state = this.ammoState[this.activeWeapon];
        const needed = cfg.magSize - state.ammo;
        const loaded = Math.min(needed, state.reserve);
        state.ammo += loaded;
        state.reserve -= loaded;
        this.reloading = false;
        this.reloadElapsed = 0;
      }
    }

    // ADS interpolation & camera FOV transition
    const wantsAds =
      this.adsDown &&
      this.player.alive &&
      !this.reloading &&
      this.pendingWeapon === null;
    this.player.setAds(wantsAds);
    const targetAds = wantsAds ? 1 : 0;
    this.adsProgress += (targetAds - this.adsProgress) * Math.min(1, dt * 13);

    const targetFov = lerp(CAMERA_FOV, CAMERA_ADS_FOV, this.adsProgress);
    if (Math.abs(this.camera.fov - targetFov) > 0.02) {
      this.camera.fov = targetFov;
      this.camera.updateProjectionMatrix();
    }

    // Trigger firing
    if (
      this.player.alive &&
      this.triggerDown &&
      this.fireCooldown <= 0 &&
      !this.reloading &&
      this.pendingWeapon === null &&
      this.switchProgress >= 0.85
    ) {
      const cfg = WEAPONS[this.activeWeapon];
      if (cfg.automatic || !this.triggerConsumed) {
        const fired = this.executeShot();
        if (!cfg.automatic) {
          this.triggerConsumed = true;
        }
        if (!fired && this.ammoState[this.activeWeapon].ammo === 0) {
          this.reload();
        }
      }
    }

    this.updateViewmodelPose(dt);
  }

  private updateViewmodelPose(dt: number): void {
    const showFpsModel = this.player.alive && this.player.getCameraMode() === 'fps';
    this.viewmodelRoot.visible = showFpsModel;

    // Decay recoil kickback smoothly
    const kickDecay = Math.exp(-15 * dt);
    this.recoilKickZ *= kickDecay;
    this.recoilKickPitch *= kickDecay;
    this.recoilKickRoll *= kickDecay;

    // Mouse look inertia sway
    const yawNow = this.player.getYaw();
    const pitchNow = this.player.getPitch();
    const dYaw = clamp(yawNow - this.lastPlayerYaw, -0.25, 0.25);
    const dPitch = clamp(pitchNow - this.lastPlayerPitch, -0.25, 0.25);
    this.lastPlayerYaw = yawNow;
    this.lastPlayerPitch = pitchNow;

    const swayScale = lerp(1.0, 0.22, this.adsProgress);
    this.swayX = lerp(this.swayX, clamp(dYaw * 0.14 * swayScale, -0.028, 0.028), Math.min(1, dt * 14));
    this.swayY = lerp(this.swayY, clamp(-dPitch * 0.11 * swayScale, -0.022, 0.022), Math.min(1, dt * 14));

    if (!showFpsModel) return;

    // Walk / sprint figure-8 bob
    const speed = this.player.getHorizontalSpeed();
    const grounded = this.player.isGrounded();
    const bobAmp = grounded
      ? clamp(speed / PLAYER_SPRINT_SPEED, 0, 1) * lerp(0.012, 0.0022, this.adsProgress)
      : 0.0015;
    if (grounded && speed > 0.3) {
      this.bobPhase += dt * (4.8 + speed * 0.9);
    } else {
      this.bobPhase += dt * 1.4;
    }
    const bobX = Math.cos(this.bobPhase) * bobAmp;
    const bobY = Math.abs(Math.sin(this.bobPhase)) * -bobAmp * 1.25;

    // Hip vs ADS anchor (ADS aligns optic center exactly with camera center ray!)
    const isRifle = this.activeWeapon === 'rifle';
    const hipX = isRifle ? 0.21 : 0.23;
    const hipY = isRifle ? -0.19 : -0.205;
    const hipZ = isRifle ? -0.37 : -0.38;

    const adsX = 0.0;
    const adsY = isRifle ? -0.085 : -0.058;
    const adsZ = isRifle ? -0.23 : -0.27;

    let posX = lerp(hipX, adsX, this.adsProgress) + bobX + this.swayX;
    let posY = lerp(hipY, adsY, this.adsProgress) + bobY + this.swayY;
    let posZ = lerp(hipZ, adsZ, this.adsProgress) + this.recoilKickZ;

    let rotX = this.recoilKickPitch;
    let rotY = -this.swayX * 0.85;
    let rotZ = this.recoilKickRoll;

    // Sprint slight cant
    if (this.player.isSprinting() && this.adsProgress < 0.2 && !this.reloading) {
      rotY += 0.22;
      rotX -= 0.08;
      posY -= 0.025;
    }

    // Weapon switch lower/raise arc
    const switchDrop = (1 - this.switchProgress) * (1 - this.switchProgress);
    posY -= switchDrop * 0.32;
    rotX -= switchDrop * 0.55;

    // Reload tilt + magazine drop/reinsert (rifle) or shell-load tilt (shotgun)
    if (this.reloading) {
      const cfg = WEAPONS[this.activeWeapon];
      const p = clamp(this.reloadElapsed / cfg.reloadTime, 0, 1);
      const envelope = Math.sin(p * Math.PI);
      rotZ += envelope * 0.48;
      rotX += envelope * 0.22;
      posY -= envelope * 0.05;

      if (isRifle) {
        const magDrop = p < 0.2 ? p / 0.2 : p < 0.72 ? 1.0 : (1 - p) / 0.28;
        this.rifleRig.magNode.position.y = -0.065 - magDrop * 0.22;
        this.rifleRig.magNode.position.x = -magDrop * 0.04;
      } else {
        const pumpRack = p > 0.75 ? Math.sin(((p - 0.75) / 0.25) * Math.PI) : 0;
        this.shotgunRig.pumpNode.position.z = -0.34 + pumpRack * 0.095;
      }
    } else {
      this.rifleRig.magNode.position.set(0, -0.065, -0.10);
      const pumpCycle = this.pumpAnim > 0 ? Math.sin(this.pumpAnim * Math.PI) : 0;
      this.shotgunRig.pumpNode.position.z = -0.34 + pumpCycle * 0.09;
    }

    this.swayGroup.position.set(posX, posY, posZ);
    this.swayGroup.rotation.set(rotX, rotY, rotZ);
  }

  // ==========================================================================
  // BALLISTICS & DAMAGE RESOLUTION
  // ==========================================================================

  private executeShot(): boolean {
    const cfg = WEAPONS[this.activeWeapon];
    const state = this.ammoState[this.activeWeapon];

    if (state.ammo <= 0) {
      return false;
    }

    state.ammo -= 1;
    this.fireCooldown = 1 / cfg.fireRate;
    if (this.activeWeapon === 'shotgun') {
      this.pumpAnim = 1.0;
    }

    // Apply recoil to viewmodel & camera
    const adsRecoilScale = lerp(1.0, 0.58, this.adsProgress);
    const pitchKick = cfg.recoilPitch * adsRecoilScale;
    const yawKick = (Math.random() - 0.5) * 2 * cfg.recoilYaw * adsRecoilScale;
    this.player.addRecoil(pitchKick, yawKick);

    this.recoilKickZ = Math.min(0.09, this.recoilKickZ + (this.activeWeapon === 'shotgun' ? 0.068 : 0.028));
    this.recoilKickPitch = Math.min(0.24, this.recoilKickPitch + (this.activeWeapon === 'shotgun' ? 0.16 : 0.048));
    this.recoilKickRoll = (Math.random() - 0.5) * (this.activeWeapon === 'shotgun' ? 0.1 : 0.04);

    // Compute camera center aim ray & converge properly in TPS mode
    this.camera.updateMatrixWorld(true);
    this.camera.getWorldPosition(this.tmpOrigin);
    this.camera.getWorldDirection(this.tmpDir).normalize();

    let rayOriginVec: Vec3 = {
      x: this.tmpOrigin.x,
      y: this.tmpOrigin.y,
      z: this.tmpOrigin.z,
    };

    const exclude = this.player.getSelfColliderHandles();
    if (this.player.getCameraMode() === 'tps') {
      const aimHit = this.physics.castRay(
        rayOriginVec,
        { x: this.tmpDir.x, y: this.tmpDir.y, z: this.tmpDir.z },
        cfg.range,
        exclude,
        TPS_AIM_FILTER_GROUPS,
        false
      );
      if (aimHit) {
        this.tmpTarget.set(aimHit.point.x, aimHit.point.y, aimHit.point.z);
      } else {
        this.tmpTarget.copy(this.tmpOrigin).addScaledVector(this.tmpDir, cfg.range);
      }
      const eye = this.player.getEyePosition();
      rayOriginVec = eye;
      this.tmpDir.set(
        this.tmpTarget.x - eye.x,
        this.tmpTarget.y - eye.y,
        this.tmpTarget.z - eye.z
      ).normalize();
    }

    // Construct perpendicular basis for cone spread
    const worldUp = Math.abs(this.tmpDir.y) > 0.96
      ? new THREE.Vector3(1, 0, 0)
      : new THREE.Vector3(0, 1, 0);
    this.tmpRight.crossVectors(this.tmpDir, worldUp).normalize();
    this.tmpUp.crossVectors(this.tmpRight, this.tmpDir).normalize();

    const spreadAngle = this.computeCurrentSpread(cfg);
    this.spreadBloom = Math.min(0.055, this.spreadBloom + (this.activeWeapon === 'shotgun' ? 0.028 : 0.009));

    const muzzlePos = this.getMuzzleWorldPosition();
    this.events.emit('vfx:muzzleFlash', {
      position: muzzlePos,
      direction: { x: this.tmpDir.x, y: this.tmpDir.y, z: this.tmpDir.z },
    });
    this.events.emit('audio:gunshot', {
      weapon: this.activeWeapon,
      position: muzzlePos,
      isPlayer: true,
    });
    this.events.emit('vfx:screenShake', {
      intensity: this.activeWeapon === 'shotgun' ? 0.095 : 0.022,
      duration: this.activeWeapon === 'shotgun' ? 0.14 : 0.06,
    });

    const entities = this.getEntities();
    let anyEntityHit = false;
    let anyHeadshot = false;
    let anyKill = false;
    let impactSoundEmitted = false;

    for (let i = 0; i < cfg.pellets; i++) {
      // Polar disk sampling for natural circular pellet pattern
      const radius = spreadAngle * Math.sqrt(Math.random());
      const theta = Math.random() * Math.PI * 2;
      this.tmpPelletDir
        .copy(this.tmpDir)
        .addScaledVector(this.tmpRight, Math.cos(theta) * radius)
        .addScaledVector(this.tmpUp, Math.sin(theta) * radius)
        .normalize();

      const pDir: Vec3 = {
        x: this.tmpPelletDir.x,
        y: this.tmpPelletDir.y,
        z: this.tmpPelletDir.z,
      };

      const hit = this.physics.castRay(
        rayOriginVec,
        pDir,
        cfg.range,
        exclude,
        BALLISTIC_FILTER_GROUPS,
        false
      );

      let endPoint: Vec3;
      if (hit) {
        endPoint = hit.point;
        const outcome = this.resolvePelletHit(
          hit,
          rayOriginVec,
          pDir,
          cfg,
          entities,
          !impactSoundEmitted
        );
        if (outcome.hitEntity) anyEntityHit = true;
        if (outcome.headshot) anyHeadshot = true;
        if (outcome.kill) anyKill = true;
        if (outcome.playedImpactAudio) impactSoundEmitted = true;
      } else {
        endPoint = {
          x: rayOriginVec.x + pDir.x * cfg.range,
          y: rayOriginVec.y + pDir.y * cfg.range,
          z: rayOriginVec.z + pDir.z * cfg.range,
        };
      }

      // Emit luminous tracers (every rifle round, half of shotgun pellets for crisp visuals)
      if (cfg.pellets === 1 || i % 2 === 0) {
        this.events.emit('vfx:tracer', {
          from: muzzlePos,
          to: endPoint,
          color: this.activeWeapon === 'shotgun' ? 0xffbb55 : 0xffe48a,
        });
      }
    }

    if (anyEntityHit) {
      this.events.emit('vfx:hitMarker', {
        isKill: anyKill,
        isHeadshot: anyHeadshot,
      });
      this.events.emit('audio:ui', {
        kind: anyKill ? 'kill' : anyHeadshot ? 'headshot' : 'hit',
      });
    }

    // Auto-reload if magazine hits zero and reserve remains
    if (state.ammo === 0 && state.reserve > 0) {
      this.reload();
    }

    return true;
  }

  private resolvePelletHit(
    hit: NonNullable<ReturnType<PhysicsWorld['castRay']>>,
    rayOrigin: Vec3,
    dir: Vec3,
    cfg: WeaponConfig,
    entities: DamageableEntity[],
    allowImpactAudio: boolean
  ): { hitEntity: boolean; headshot: boolean; kill: boolean; playedImpactAudio: boolean } {
    const meta = hit.meta;
    const perPelletImpulse = cfg.impulse / Math.max(1, cfg.pellets);
    const impulseVec: Vec3 = {
      x: dir.x * perPelletImpulse,
      y: dir.y * perPelletImpulse + 4,
      z: dir.z * perPelletImpulse,
    };

    // 1. Bot / Entity hit
    if (meta.kind === 'bot' || (meta.entityId && meta.entityId !== this.player.id)) {
      const entity = entities.find(
        (e) =>
          e.id === meta.entityId ||
          e.getColliderHandle() === hit.colliderHandle ||
          e.getHeadColliderHandle?.() === hit.colliderHandle
      );

      if (entity && entity.alive) {
        // Respect TDM friendly fire
        const isFriendly =
          this.player.team !== 'ffa' && entity.team === this.player.team;
        if (!isFriendly) {
          // Headshot via dedicated head collider OR precise ray-to-head-sphere check
          // (handles body capsules whose upper hemisphere overlaps the inner head hitbox)
          let isHeadshot = Boolean(meta.isHead);
          if (!isHeadshot) {
            const eye = entity.getEyePosition();
            const toHeadX = eye.x - rayOrigin.x;
            const toHeadY = eye.y - rayOrigin.y;
            const toHeadZ = eye.z - rayOrigin.z;
            const proj = toHeadX * dir.x + toHeadY * dir.y + toHeadZ * dir.z;
            if (proj > 0 && Math.abs(proj - hit.distance) <= 0.48) {
              const dx = toHeadX - dir.x * proj;
              const dy = toHeadY - dir.y * proj;
              const dz = toHeadZ - dir.z * proj;
              const headRadius = PLAYER_HEAD_RADIUS * 1.32;
              if (
                dx * dx + dy * dy + dz * dz <= headRadius * headRadius &&
                hit.point.y >= entity.getPosition().y + 1.36
              ) {
                isHeadshot = true;
              }
            }
          }
          const distFalloff = this.computeDamageFalloff(cfg.id, hit.distance);
          const amount = Math.max(
            1,
            Math.round(cfg.damage * distFalloff * (isHeadshot ? HEADSHOT_MULTIPLIER : 1.0))
          );
          const wasAlive = entity.alive;
          entity.applyDamage({
            amount,
            source: cfg.id,
            attackerId: this.player.id,
            attackerName: this.player.name,
            hitPoint: hit.point,
            impulse: impulseVec,
            isHeadshot,
          });
          const killed = wasAlive && !entity.alive;

          this.events.emit('vfx:bulletImpact', {
            point: hit.point,
            normal: hit.normal,
            material: meta.material,
            isEntity: true,
          });
          return {
            hitEntity: true,
            headshot: isHeadshot,
            kill: killed,
            playedImpactAudio: false,
          };
        }
      }
      return { hitEntity: false, headshot: false, kill: false, playedImpactAudio: false };
    }

    // 2. Destructible architecture piece
    if (meta.kind === 'destructible' && meta.destructibleId) {
      const structDmg = cfg.damage * cfg.structuralDamageMultiplier;
      this.destructionSystem.damagePiece(
        meta.destructibleId,
        structDmg,
        hit.point,
        this.player.id,
        this.player.name,
        impulseVec
      );
    }

    // 3. Destructible campus tree
    if (meta.kind === 'tree') {
      const structDmg = cfg.damage * cfg.structuralDamageMultiplier;
      if (meta.treeId && this.treeSystem) {
        this.treeSystem.damageTree(
          meta.treeId,
          structDmg,
          hit.point,
          this.player.id,
          this.player.name,
          dir
        );
      } else if (meta.destructibleId) {
        this.destructionSystem.damagePiece(
          meta.destructibleId,
          structDmg,
          hit.point,
          this.player.id,
          this.player.name,
          impulseVec
        );
      }
    }

    // 4. Dynamic debris chunks & movable props receive crisp physical bullet impulse
    if (meta.kind === 'debris' || meta.kind === 'prop') {
      const col = this.physics.getCollider(hit.colliderHandle);
      const body = col?.parent();
      if (body && body.isValid() && body.isDynamic()) {
        body.wakeUp();
        const mass = Math.max(1, body.mass());
        const massBoost = clamp(Math.sqrt(mass / 40), 0.6, 3.2);
        const bulletForce = perPelletImpulse * 0.85 * massBoost;
        body.applyImpulseAtPoint(
          {
            x: dir.x * bulletForce,
            y: dir.y * bulletForce + bulletForce * 0.25,
            z: dir.z * bulletForce,
          },
          hit.point,
          true
        );
      }
      if (meta.destructibleId) {
        this.destructionSystem.damagePiece(
          meta.destructibleId,
          cfg.damage * cfg.structuralDamageMultiplier,
          hit.point,
          this.player.id,
          this.player.name,
          impulseVec
        );
      }
    }

    // 5. Surface bullet impact VFX & audio
    this.events.emit('vfx:bulletImpact', {
      point: hit.point,
      normal: hit.normal,
      material: meta.material,
      isEntity: false,
    });
    if (allowImpactAudio) {
      this.events.emit('audio:impact', {
        material: meta.material,
        position: hit.point,
        intensity: this.activeWeapon === 'shotgun' ? 0.9 : 0.55,
      });
    }

    return {
      hitEntity: false,
      headshot: false,
      kill: false,
      playedImpactAudio: allowImpactAudio,
    };
  }

  private computeDamageFalloff(weaponId: WeaponId, distance: number): number {
    if (weaponId === 'shotgun') {
      if (distance <= 12) return 1.0;
      return clamp(1.0 - (distance - 12) / 36, 0.32, 1.0);
    }
    if (distance <= 55) return 1.0;
    return clamp(1.0 - (distance - 55) / 110, 0.6, 1.0);
  }

  private computeCurrentSpread(cfg: WeaponConfig): number {
    const base = lerp(cfg.spreadHip, cfg.spreadAds, this.adsProgress);
    const moveFactor = clamp(this.player.getHorizontalSpeed() / PLAYER_SPRINT_SPEED, 0, 1.2);
    const airBonus = this.player.isGrounded() ? 0 : 0.014;
    const moveBonus = moveFactor * lerp(0.014, 0.004, this.adsProgress);
    return base + moveBonus + airBonus + this.spreadBloom * lerp(1.0, 0.45, this.adsProgress);
  }

  // ==========================================================================
  // PUBLIC QUERIES, DEPENDENCY UPDATES & LIFECYCLE
  // ==========================================================================

  getActiveWeaponId(): WeaponId {
    return this.activeWeapon;
  }

  getMuzzleWorldPosition(): Vec3 {
    if (this.player.getCameraMode() === 'fps' && this.viewmodelRoot.visible) {
      this.viewmodelRoot.updateMatrixWorld(true);
      const node =
        this.activeWeapon === 'rifle'
          ? this.rifleRig.muzzleNode
          : this.shotgunRig.muzzleNode;
      node.getWorldPosition(this.tmpMuzzle);
      return { x: this.tmpMuzzle.x, y: this.tmpMuzzle.y, z: this.tmpMuzzle.z };
    }
    this.player.getThirdPersonMuzzleWorldPosition(this.tmpMuzzle);
    return { x: this.tmpMuzzle.x, y: this.tmpMuzzle.y, z: this.tmpMuzzle.z };
  }

  getSpreadRatio(): number {
    const cfg = WEAPONS[this.activeWeapon];
    const spread = this.computeCurrentSpread(cfg);
    return clamp(spread / 0.11, 0, 1);
  }

  getHUDState(): WeaponHUDState {
    const cfg = WEAPONS[this.activeWeapon];
    const st = this.ammoState[this.activeWeapon];
    return {
      id: this.activeWeapon,
      name: cfg.name,
      shortName: cfg.shortName,
      ammo: st.ammo,
      magSize: cfg.magSize,
      reserve: st.reserve,
      reloading: this.reloading,
      reloadProgress: this.reloading ? clamp(this.reloadElapsed / cfg.reloadTime, 0, 1) : 0,
      isAds: this.adsProgress > 0.45,
      spread: this.getSpreadRatio(),
    };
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
    this.activeWeapon = 'rifle';
    this.pendingWeapon = null;
    this.ammoState.rifle = {
      ammo: WEAPONS.rifle.magSize,
      reserve: WEAPONS.rifle.reserveAmmo,
    };
    this.ammoState.shotgun = {
      ammo: WEAPONS.shotgun.magSize,
      reserve: WEAPONS.shotgun.reserveAmmo,
    };
    this.rifleRig.group.visible = true;
    this.shotgunRig.group.visible = false;
    this.fireCooldown = 0;
    this.reloading = false;
    this.reloadElapsed = 0;
    this.switchProgress = 1;
    this.adsProgress = 0;
    this.spreadBloom = 0;
    this.pumpAnim = 0;
    this.triggerDown = false;
    this.triggerConsumed = false;
    this.adsDown = false;
    this.recoilKickZ = 0;
    this.recoilKickPitch = 0;
    this.recoilKickRoll = 0;
    this.player.setAds(false);

    if (this.camera.fov !== CAMERA_FOV) {
      this.camera.fov = CAMERA_FOV;
      this.camera.updateProjectionMatrix();
    }
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    if (typeof window !== 'undefined') {
      window.removeEventListener('mousedown', this.onMouseDownBound);
      window.removeEventListener('mouseup', this.onMouseUpBound);
      window.removeEventListener('wheel', this.onWheelBound);
      window.removeEventListener('keydown', this.onKeyDownBound);
      window.removeEventListener('contextmenu', this.onContextMenuBound);
      window.removeEventListener('blur', this.onBlurBound);
    }

    const disposedGeos = new Set<THREE.BufferGeometry>();
    const disposedMats = new Set<THREE.Material>();
    this.viewmodelRoot.traverse((obj) => {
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
    this.camera.remove(this.viewmodelRoot);
  }
}
