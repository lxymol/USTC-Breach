import * as THREE from 'three';
import {
  COLLISION_GROUP,
  GRAPPLE_CONFIG,
  makeCollisionGroups,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type { GrappleHUDState, MaterialType, Vec3 } from '../core/types';
import type { PlayerController } from './PlayerController';

export interface GrappleSystemOptions {
  player: PlayerController;
  physics: PhysicsWorld;
  camera: THREE.PerspectiveCamera;
  scene: THREE.Scene;
  events: EventBus;
}

type GrappleState = 'ready' | 'firing' | 'pulling' | 'cooldown';

const GRAPPLE_TARGET_FILTER_GROUPS = makeCollisionGroups(
  COLLISION_GROUP.ALL,
  COLLISION_GROUP.WORLD | COLLISION_GROUP.PROP | COLLISION_GROUP.TREE
);

const CLAW_LAUNCH_SPEED = 145; // m/s fast visual streak to anchor
const VAULT_SLINGSHOT_UP_SPEED = 9.5; // m/s crisp Space mid-grapple vault over parapets
const ROOF_MANTLE_UP_SPEED = 7.4; // m/s gentle automatic top-out lift onto rooftops
const FALL_PROTECTION_AFTER_DETACH = 2.5; // seconds
const CABLE_SEGMENTS = 10;

interface GrappleVisualRig {
  root: THREE.Group;
  clawGroup: THREE.Group;
  coreSegments: THREE.Mesh[];
  sheathSegments: THREE.Mesh[];
}

function clamp(v: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, v));
}

/**
 * Tactical Grappling Hook System (Apex Pathfinder / Titanfall 2 feel).
 * Provides live 42m architectural target acquisition, streaking 3D metallic claw +
 * glowing cyan-core steel tension cable, hybrid winch-pull + lateral swing steering,
 * upward ledge-clearance assist, Space mid-grapple slingshot vaulting onto 3rd-floor roofs,
 * and automatic rooftop mantle top-out.
 */
export class GrappleSystem {
  private readonly player: PlayerController;
  private readonly physics: PhysicsWorld;
  private readonly camera: THREE.PerspectiveCamera;
  private readonly scene: THREE.Scene;
  private readonly events: EventBus;

  private state: GrappleState = 'ready';
  private cooldownRemaining = 0;
  private inputEnabled = true;

  // Live target acquisition telemetry
  private canAttach = false;
  private targetDistance: number | null = null;
  private targetPoint: Vec3 | null = null;
  private targetNormal: Vec3 | null = null;
  private targetMaterial: MaterialType = 'concrete';
  private targetColliderHandle = -1;

  // Active grapple anchor & kinematics
  private readonly anchorPoint = new THREE.Vector3();
  private readonly anchorNormal = new THREE.Vector3(0, 1, 0);
  private anchorMaterial: MaterialType = 'concrete';
  private anchorColliderHandle = -1;
  private readonly clawPosition = new THREE.Vector3();
  private readonly launchOrigin = new THREE.Vector3();
  private launchDistance = 0;
  private launchTraveled = 0;
  private pullElapsed = 0;
  private vibrationPhase = 0;

  // 3D visuals
  private readonly visuals: GrappleVisualRig;

  // Scratch vectors to avoid per-frame allocations
  private readonly tmpOrigin = new THREE.Vector3();
  private readonly tmpDir = new THREE.Vector3();
  private readonly tmpHandPos = new THREE.Vector3();
  private readonly tmpToAnchor = new THREE.Vector3();
  private readonly tmpPullDir = new THREE.Vector3();
  private readonly tmpLateral = new THREE.Vector3();
  private readonly tmpSegStart = new THREE.Vector3();
  private readonly tmpSegEnd = new THREE.Vector3();
  private readonly tmpSegMid = new THREE.Vector3();
  private readonly tmpSegDir = new THREE.Vector3();
  private readonly tmpUp = new THREE.Vector3(0, 1, 0);
  private readonly tmpQuat = new THREE.Quaternion();
  private readonly tmpPerp = new THREE.Vector3();

  private readonly onKeyDownBound: (e: KeyboardEvent) => void;
  private disposed = false;

  constructor(options: GrappleSystemOptions) {
    this.player = options.player;
    this.physics = options.physics;
    this.camera = options.camera;
    this.scene = options.scene;
    this.events = options.events;

    this.visuals = this.buildVisualRig();
    this.visuals.root.visible = false;
    this.scene.add(this.visuals.root);

    this.onKeyDownBound = this.handleKeyDown.bind(this);
    if (typeof window !== 'undefined') {
      window.addEventListener('keydown', this.onKeyDownBound);
    }
  }

  // ==========================================================================
  // 3D CLAW & GLOWING TENSION CABLE VISUALS
  // ==========================================================================

  private buildVisualRig(): GrappleVisualRig {
    const root = new THREE.Group();
    root.name = 'GrappleVisualRig';
    root.frustumCulled = false;

    // 3D Metallic Grapple Claw
    const clawGroup = new THREE.Group();
    const titaniumMat = new THREE.MeshStandardMaterial({
      color: 0x3b4452,
      roughness: 0.3,
      metalness: 0.88,
    });
    const glowMat = new THREE.MeshBasicMaterial({
      color: GRAPPLE_CONFIG.ROPE_COLOR,
    });

    // Central shaft along +Y (aligned to travel vector via quaternion)
    const hub = new THREE.Mesh(
      new THREE.CylinderGeometry(0.032, 0.045, 0.24, 8),
      titaniumMat
    );
    clawGroup.add(hub);

    // Glowing cyan collar
    const collar = new THREE.Mesh(
      new THREE.TorusGeometry(0.046, 0.011, 8, 16),
      glowMat
    );
    collar.rotation.x = Math.PI * 0.5;
    collar.position.y = -0.02;
    clawGroup.add(collar);

    // 3 metallic anchor prongs flaring outward
    for (let i = 0; i < 3; i++) {
      const ang = (i / 3) * Math.PI * 2;
      const prongPivot = new THREE.Group();
      prongPivot.rotation.y = ang;
      const arm = new THREE.Mesh(
        new THREE.BoxGeometry(0.018, 0.16, 0.024),
        titaniumMat
      );
      arm.position.set(0.055, 0.05, 0);
      arm.rotation.z = -0.58;
      prongPivot.add(arm);

      const hookTip = new THREE.Mesh(
        new THREE.ConeGeometry(0.016, 0.065, 6),
        titaniumMat
      );
      hookTip.position.set(0.095, 0.11, 0);
      hookTip.rotation.z = -0.15;
      prongPivot.add(hookTip);

      clawGroup.add(prongPivot);
    }
    root.add(clawGroup);

    // Segmented dynamic 3D tension cable (sleek braided titanium sheath + glowing cyan core)
    const coreGeo = new THREE.CylinderGeometry(0.0055, 0.0055, 1, 8, 1, true);
    const sheathGeo = new THREE.CylinderGeometry(0.011, 0.011, 1, 8, 1, true);
    const coreMat = new THREE.MeshBasicMaterial({
      color: GRAPPLE_CONFIG.ROPE_COLOR,
    });
    const sheathMat = new THREE.MeshStandardMaterial({
      color: 0x252c36,
      roughness: 0.36,
      metalness: 0.86,
      transparent: true,
      opacity: 0.72,
    });

    const coreSegments: THREE.Mesh[] = [];
    const sheathSegments: THREE.Mesh[] = [];
    for (let i = 0; i < CABLE_SEGMENTS; i++) {
      const core = new THREE.Mesh(coreGeo, coreMat);
      core.frustumCulled = false;
      const sheath = new THREE.Mesh(sheathGeo, sheathMat);
      sheath.frustumCulled = false;
      root.add(core, sheath);
      coreSegments.push(core);
      sheathSegments.push(sheath);
    }

    return { root, clawGroup, coreSegments, sheathSegments };
  }

  // ==========================================================================
  // INPUT & PUBLIC ACTIVATION CONTROLS
  // ==========================================================================

  private handleKeyDown(e: KeyboardEvent): void {
    if (!this.inputEnabled || !this.player.alive || e.repeat) return;
    if (e.code === 'Space' && this.state === 'pulling') {
      this.player.consumeJumpJustPressed();
      this.detach(true);
      return;
    }
    if (e.code === 'KeyE' || e.code === 'KeyF') {
      if (this.state === 'firing' || this.state === 'pulling') {
        this.detach(false);
      } else {
        this.activate();
      }
    }
  }

  setInputEnabled(enabled: boolean): void {
    this.inputEnabled = enabled;
  }

  /**
   * Attempts to fire the grappling hook at the currently acquired target.
   */
  activate(): boolean {
    if (!this.player.alive || this.state !== 'ready') return false;

    // Ensure target acquisition is fresh right at activation time
    this.updateTargetAcquisition();
    if (!this.canAttach || !this.targetPoint) return false;

    this.anchorPoint.set(this.targetPoint.x, this.targetPoint.y, this.targetPoint.z);
    if (this.targetNormal) {
      this.anchorNormal.set(this.targetNormal.x, this.targetNormal.y, this.targetNormal.z);
    } else {
      this.anchorNormal.set(0, 1, 0);
    }
    this.anchorMaterial = this.targetMaterial;
    this.anchorColliderHandle = this.targetColliderHandle;

    this.player.getLeftHandWorldPosition(this.launchOrigin);
    this.clawPosition.copy(this.launchOrigin);
    this.launchDistance = Math.max(0.5, this.launchOrigin.distanceTo(this.anchorPoint));
    this.launchTraveled = 0;
    this.pullElapsed = 0;
    this.vibrationPhase = 0;
    this.state = 'firing';
    this.visuals.root.visible = true;

    this.events.emit('audio:grapple', {
      phase: 'fire',
      position: {
        x: this.launchOrigin.x,
        y: this.launchOrigin.y,
        z: this.launchOrigin.z,
      },
    });
    return true;
  }

  /**
   * Detaches an active grapple. When `vaultBoost` is true (Space mid-grapple),
   * applies a crisp upward slingshot jump while preserving horizontal momentum.
   */
  detach(vaultBoost = false): void {
    if (this.state !== 'firing' && this.state !== 'pulling') return;

    const wasPulling = this.state === 'pulling';
    const playerPos = this.player.getPosition();
    const vel = this.player.getVelocity();

    if (wasPulling && vaultBoost) {
      // Slingshot vault boost — soar effortlessly over multi-story roof parapets!
      const horizSpeed = Math.hypot(vel.x, vel.z);
      let vx = vel.x;
      let vz = vel.z;
      if (horizSpeed < 11.0) {
        const dx = this.anchorPoint.x - playerPos.x;
        const dz = this.anchorPoint.z - playerPos.z;
        const dLen = Math.hypot(dx, dz);
        if (dLen > 0.25) {
          vx = (dx / dLen) * 11.5;
          vz = (dz / dLen) * 11.5;
        }
      }
      const vy = Math.max(
        vel.y + GRAPPLE_CONFIG.UPWARD_SLINGSHOT_BOOST * 0.75,
        VAULT_SLINGSHOT_UP_SPEED
      );
      this.player.setVelocity({ x: vx, y: vy, z: vz });
      this.events.emit('vfx:screenShake', { intensity: 0.06, duration: 0.1 });
    } else if (wasPulling && this.anchorPoint.y > playerPos.y + 0.35) {
      // Smooth rooftop mantle boost so approaching a roof edge lands cleanly ON TOP
      const dx = this.anchorPoint.x - playerPos.x;
      const dz = this.anchorPoint.z - playerPos.z;
      const dLen = Math.hypot(dx, dz);
      const nudgeX = dLen > 0.2 ? (dx / dLen) * 4.5 : 0;
      const nudgeZ = dLen > 0.2 ? (dz / dLen) * 4.5 : 0;
      this.player.setVelocity({
        x: Math.abs(vel.x) > 4.5 ? vel.x * 0.85 : nudgeX,
        y: Math.max(vel.y, ROOF_MANTLE_UP_SPEED),
        z: Math.abs(vel.z) > 4.5 ? vel.z * 0.85 : nudgeZ,
      });
    }

    this.player.setGrappleActive(false, null);
    this.player.grantFallProtection(FALL_PROTECTION_AFTER_DETACH);
    this.visuals.root.visible = false;
    this.state = 'cooldown';
    this.cooldownRemaining = GRAPPLE_CONFIG.COOLDOWN;

    this.events.emit('audio:grapple', {
      phase: 'detach',
      position: playerPos,
    });
  }

  // ==========================================================================
  // TARGET ACQUISITION, PHYSICS PULL & VISUAL RENDERING
  // ==========================================================================

  /**
   * Call during fixed-timestep simulation BEFORE PlayerController.fixedUpdate(dt)
   * so grapple velocity directly drives Rapier character movement.
   */
  fixedUpdate(dt: number): void {
    if (dt <= 0) return;

    if (!this.player.alive) {
      if (this.state === 'firing' || this.state === 'pulling') {
        this.detach(false);
      }
      return;
    }

    if (this.state === 'cooldown') {
      this.cooldownRemaining = Math.max(0, this.cooldownRemaining - dt);
      if (this.cooldownRemaining <= 0) {
        this.cooldownRemaining = 0;
        this.state = 'ready';
      }
      return;
    }

    if (this.state === 'firing') {
      this.launchTraveled += CLAW_LAUNCH_SPEED * dt;
      const t = clamp(this.launchTraveled / this.launchDistance, 0, 1);
      this.clawPosition.lerpVectors(this.launchOrigin, this.anchorPoint, t);

      if (t >= 1) {
        this.state = 'pulling';
        this.pullElapsed = 0;
        this.player.setGrappleActive(true, {
          x: this.anchorPoint.x,
          y: this.anchorPoint.y,
          z: this.anchorPoint.z,
        });
        // Give an instant crisp initial impulse toward the anchor + slight vertical lift
        const center = this.player.getCenterPosition();
        this.tmpToAnchor.set(
          this.anchorPoint.x - center.x,
          this.anchorPoint.y - center.y,
          this.anchorPoint.z - center.z
        );
        const dist = Math.max(0.1, this.tmpToAnchor.length());
        this.tmpPullDir.copy(this.tmpToAnchor).divideScalar(dist);
        const curVel = this.player.getVelocity();
        this.player.setVelocity({
          x: curVel.x * 0.45 + this.tmpPullDir.x * 12.0,
          y: Math.max(curVel.y * 0.35 + this.tmpPullDir.y * 12.0, this.anchorPoint.y > center.y ? 6.5 : 2.5),
          z: curVel.z * 0.45 + this.tmpPullDir.z * 12.0,
        });

        this.events.emit('audio:grapple', {
          phase: 'attach',
          position: {
            x: this.anchorPoint.x,
            y: this.anchorPoint.y,
            z: this.anchorPoint.z,
          },
        });
        this.events.emit('vfx:bulletImpact', {
          point: {
            x: this.anchorPoint.x,
            y: this.anchorPoint.y,
            z: this.anchorPoint.z,
          },
          normal: {
            x: this.anchorNormal.x,
            y: this.anchorNormal.y,
            z: this.anchorNormal.z,
          },
          material: 'metal',
          isEntity: false,
        });
        this.events.emit('vfx:screenShake', { intensity: 0.08, duration: 0.12 });
      }
      return;
    }

    if (this.state === 'pulling') {
      this.pullElapsed += dt;

      // Space mid-grapple triggers immediate slingshot vault boost!
      if (this.player.consumeJumpJustPressed()) {
        this.detach(true);
        return;
      }

      // If anchor collider was blasted away mid-grapple, detach cleanly
      if (
        this.anchorColliderHandle !== -1 &&
        this.physics.getCollider(this.anchorColliderHandle) === null
      ) {
        this.detach(false);
        return;
      }

      const center = this.player.getCenterPosition();
      const feet = this.player.getPosition();
      this.tmpToAnchor.set(
        this.anchorPoint.x - center.x,
        this.anchorPoint.y - center.y,
        this.anchorPoint.z - center.z
      );
      const dist = this.tmpToAnchor.length();

      if (
        dist <= GRAPPLE_CONFIG.DETACH_DISTANCE ||
        this.pullElapsed >= GRAPPLE_CONFIG.MAX_DURATION
      ) {
        this.detach(false);
        return;
      }

      // Hybrid winch pull + upward ledge-clearance assist + lateral swing steering
      this.tmpPullDir.copy(this.tmpToAnchor).divideScalar(Math.max(0.001, dist));

      // Bias trajectory upward when anchor is above player's feet so we arc cleanly over ledges
      const heightDiff = this.anchorPoint.y - feet.y;
      if (heightDiff > 0.6) {
        const ledgeBias = clamp(0.16 + (1 - clamp(dist / 16, 0, 1)) * 0.24, 0.16, 0.42);
        this.tmpPullDir.y += ledgeBias;
        this.tmpPullDir.normalize();
      }

      // Lateral A/D swing control perpendicular to cable
      const input = this.player.getMovementInput();
      const yaw = this.player.getYaw();
      this.tmpLateral.set(Math.cos(yaw), 0, -Math.sin(yaw));

      const targetVx =
        this.tmpPullDir.x * GRAPPLE_CONFIG.PULL_SPEED +
        this.tmpLateral.x * input.right * GRAPPLE_CONFIG.PULL_SPEED * GRAPPLE_CONFIG.AIR_CONTROL_FACTOR * 0.65;
      const targetVy = this.tmpPullDir.y * GRAPPLE_CONFIG.PULL_SPEED;
      const targetVz =
        this.tmpPullDir.z * GRAPPLE_CONFIG.PULL_SPEED +
        this.tmpLateral.z * input.right * GRAPPLE_CONFIG.PULL_SPEED * GRAPPLE_CONFIG.AIR_CONTROL_FACTOR * 0.65;

      const cur = this.player.getVelocity();
      const accelStep = GRAPPLE_CONFIG.PULL_ACCELERATION * dt;
      const dvx = targetVx - cur.x;
      const dvy = targetVy - cur.y;
      const dvz = targetVz - cur.z;
      const dvLen = Math.hypot(dvx, dvy, dvz);

      let nextVx = targetVx;
      let nextVy = targetVy;
      let nextVz = targetVz;
      if (dvLen > accelStep && dvLen > 1e-4) {
        const ratio = accelStep / dvLen;
        nextVx = cur.x + dvx * ratio;
        nextVy = cur.y + dvy * ratio;
        nextVz = cur.z + dvz * ratio;
      }

      // Slight vertical tension lift so cable stays snappy over wide gaps
      nextVy += 1.4 * dt;

      this.player.setVelocity({ x: nextVx, y: nextVy, z: nextVz });
    }
  }

  /**
   * Per-frame target acquisition & 3D claw/cable mesh update.
   */
  update(dt: number): void {
    this.updateTargetAcquisition();

    if (this.state === 'firing' || this.state === 'pulling') {
      this.vibrationPhase += dt * (this.state === 'firing' ? 42 : 24);
      this.updateCableVisuals();
    } else {
      this.visuals.root.visible = false;
    }
  }

  private updateTargetAcquisition(): void {
    if (!this.player.alive || !this.physics.isInitialized) {
      this.canAttach = false;
      this.targetDistance = null;
      this.targetPoint = null;
      this.targetNormal = null;
      this.targetColliderHandle = -1;
      return;
    }

    this.camera.updateMatrixWorld(true);
    this.camera.getWorldPosition(this.tmpOrigin);
    this.camera.getWorldDirection(this.tmpDir).normalize();

    const hit = this.physics.castRay(
      { x: this.tmpOrigin.x, y: this.tmpOrigin.y, z: this.tmpOrigin.z },
      { x: this.tmpDir.x, y: this.tmpDir.y, z: this.tmpDir.z },
      GRAPPLE_CONFIG.MAX_RANGE,
      this.player.getSelfColliderHandles(),
      GRAPPLE_TARGET_FILTER_GROUPS,
      true
    );

    if (
      hit &&
      hit.distance >= GRAPPLE_CONFIG.MIN_ATTACH_DISTANCE &&
      hit.meta.kind !== 'player' &&
      hit.meta.kind !== 'bot' &&
      hit.meta.kind !== 'debris'
    ) {
      this.canAttach = true;
      this.targetDistance = hit.distance;
      this.targetPoint = hit.point;
      this.targetNormal = hit.normal;
      this.targetMaterial = hit.meta.material;
      this.targetColliderHandle = hit.colliderHandle;
    } else {
      this.canAttach = false;
      this.targetDistance = null;
      this.targetPoint = null;
      this.targetNormal = null;
      this.targetColliderHandle = -1;
    }
  }

  private updateCableVisuals(): void {
    this.visuals.root.visible = true;
    this.player.getLeftHandWorldPosition(this.tmpHandPos);
    const tipPos = this.state === 'firing' ? this.clawPosition : this.anchorPoint;

    // Orient and position 3D grapple claw
    this.tmpSegDir.subVectors(tipPos, this.tmpHandPos);
    const totalLen = Math.max(0.05, this.tmpSegDir.length());
    this.tmpSegDir.divideScalar(totalLen);

    this.visuals.clawGroup.position.copy(tipPos);
    this.tmpQuat.setFromUnitVectors(this.tmpUp, this.tmpSegDir);
    this.visuals.clawGroup.quaternion.copy(this.tmpQuat);

    // Perpendicular wave axis for live cable whip / tension vibration
    if (Math.abs(this.tmpSegDir.y) > 0.92) {
      this.tmpPerp.set(1, 0, 0).cross(this.tmpSegDir).normalize();
    } else {
      this.tmpPerp.set(0, 1, 0).cross(this.tmpSegDir).normalize();
    }
    const waveAmp = this.state === 'firing' ? 0.14 : 0.025;

    for (let i = 0; i < CABLE_SEGMENTS; i++) {
      const t0 = i / CABLE_SEGMENTS;
      const t1 = (i + 1) / CABLE_SEGMENTS;

      const env0 = Math.sin(t0 * Math.PI);
      const env1 = Math.sin(t1 * Math.PI);
      const vib0 = Math.sin(t0 * Math.PI * 3 - this.vibrationPhase) * waveAmp * env0;
      const vib1 = Math.sin(t1 * Math.PI * 3 - this.vibrationPhase) * waveAmp * env1;

      this.tmpSegStart
        .lerpVectors(this.tmpHandPos, tipPos, t0)
        .addScaledVector(this.tmpPerp, vib0);
      this.tmpSegEnd
        .lerpVectors(this.tmpHandPos, tipPos, t1)
        .addScaledVector(this.tmpPerp, vib1);

      this.tmpSegMid.addVectors(this.tmpSegStart, this.tmpSegEnd).multiplyScalar(0.5);
      this.tmpSegDir.subVectors(this.tmpSegEnd, this.tmpSegStart);
      const segLen = Math.max(0.01, this.tmpSegDir.length());
      this.tmpSegDir.divideScalar(segLen);
      this.tmpQuat.setFromUnitVectors(this.tmpUp, this.tmpSegDir);

      // Subtle perspective-balanced radial scale: ultra-sleek near wrist, crisp across 35m plaza
      const tMid = (t0 + t1) * 0.5;
      const radialScale = 0.62 + tMid * 0.85;

      const core = this.visuals.coreSegments[i];
      core.position.copy(this.tmpSegMid);
      core.quaternion.copy(this.tmpQuat);
      core.scale.set(radialScale, segLen, radialScale);

      const sheath = this.visuals.sheathSegments[i];
      sheath.position.copy(this.tmpSegMid);
      sheath.quaternion.copy(this.tmpQuat);
      sheath.scale.set(radialScale, segLen, radialScale);
    }
  }

  // ==========================================================================
  // PUBLIC QUERIES & LIFECYCLE
  // ==========================================================================

  isActive(): boolean {
    return this.state === 'firing' || this.state === 'pulling';
  }

  getTargetPoint(): Vec3 | null {
    return this.targetPoint ? { ...this.targetPoint } : null;
  }

  getAnchorMaterial(): MaterialType {
    return this.anchorMaterial;
  }

  getHUDState(): GrappleHUDState {
    return {
      state: this.state,
      cooldownRemaining: this.cooldownRemaining,
      cooldownTotal: GRAPPLE_CONFIG.COOLDOWN,
      inRange: this.canAttach,
      targetDistance: this.targetDistance,
    };
  }

  reset(): void {
    this.player.setGrappleActive(false, null);
    this.state = 'ready';
    this.cooldownRemaining = 0;
    this.canAttach = false;
    this.targetDistance = null;
    this.targetPoint = null;
    this.targetNormal = null;
    this.targetColliderHandle = -1;
    this.anchorColliderHandle = -1;
    this.pullElapsed = 0;
    this.visuals.root.visible = false;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    if (typeof window !== 'undefined') {
      window.removeEventListener('keydown', this.onKeyDownBound);
    }

    const disposedGeos = new Set<THREE.BufferGeometry>();
    const disposedMats = new Set<THREE.Material>();
    this.visuals.root.traverse((obj) => {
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
    this.scene.remove(this.visuals.root);
  }
}
