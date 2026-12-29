import * as THREE from 'three';
import { GRAPPLE_CONFIG, PLAYER_HEIGHT } from '../core/constants';
import type { TeamId, Vec3 } from '../core/types';

export interface BotMeshOptions {
  name: string;
  team: TeamId;
  maxHp?: number;
}

interface TeamPalette {
  armor: number;
  armorDark: number;
  fatigues: number;
  visor: number;
  accent: number;
  badgeHex: string;
  hpBarHex: string;
  grappleColor: number;
}

const TEAM_PALETTES: Record<TeamId, TeamPalette> = {
  blue: {
    armor: 0x004c97, // USTC Blue
    armorDark: 0x003366,
    fatigues: 0x1e2a3a,
    visor: 0x22e3ff, // Cyan tactical visor
    accent: 0x38bdf8,
    badgeHex: '#38bdf8',
    hpBarHex: '#22d3ee',
    grappleColor: GRAPPLE_CONFIG.ROPE_COLOR,
  },
  red: {
    armor: 0xc92a2a, // Crimson enemy
    armorDark: 0x7f1d1d,
    fatigues: 0x23262c,
    visor: 0xffaa22, // Amber visor
    accent: 0xff6b4a,
    badgeHex: '#f87171',
    hpBarHex: '#ef4444',
    grappleColor: 0xff9f43,
  },
  ffa: {
    armor: 0xc92a2a, // Crimson hostile silhouette
    armorDark: 0x7c1f1f,
    fatigues: 0x252429,
    visor: 0xffae1a, // Glowing amber visor
    accent: 0xff922b,
    badgeHex: '#ffa94d',
    hpBarHex: '#f97316',
    grappleColor: 0xffa94d,
  },
};

const BILLBOARD_VISIBLE_DIST = 30;
const DEATH_COLLAPSE_DURATION = 0.48;
const DEATH_FADE_START = 3.5;
const DEATH_FADE_DURATION = 0.95;

function clamp(v: number, min: number, max: number): number {
  return v < min ? min : v > max ? max : v;
}

function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * clamp(t, 0, 1);
}

/**
 * 1:1 human-scale (1.75m tall) articulated 3D tactical humanoid soldier mesh
 * with procedural stride/aim/recoil/grapple/death animations, visible 3D
 * grapple cable, and a floating world-space callsign + health bar billboard.
 */
export class BotMesh {
  /** Top-level world-origin container added once to the Three.js scene. */
  readonly root: THREE.Group;
  /** Positioned & yaw-rotated humanoid root at the bot's feet (y = 0 local). */
  readonly avatarGroup: THREE.Group;

  private readonly bodyPivot: THREE.Group;
  private readonly torsoPivot: THREE.Group;
  private readonly headPivot: THREE.Group;
  private readonly leftHipPivot: THREE.Group;
  private readonly rightHipPivot: THREE.Group;
  private readonly leftKneePivot: THREE.Group;
  private readonly rightKneePivot: THREE.Group;
  private readonly leftShoulderPivot: THREE.Group;
  private readonly rightShoulderPivot: THREE.Group;
  private readonly weaponPivot: THREE.Group;
  private readonly rifleGroup: THREE.Group;
  private readonly muzzleAnchor: THREE.Object3D;
  private readonly grappleHandAnchor: THREE.Object3D;

  // World-space grapple cable & anchor claw
  private readonly grappleGroup: THREE.Group;
  private readonly grappleCableMesh: THREE.Mesh;
  private readonly grappleClawMesh: THREE.Mesh;

  // Floating health bar & callsign billboard
  private readonly billboardSprite: THREE.Sprite;
  private readonly billboardCanvas: HTMLCanvasElement | null;
  private readonly billboardCtx: CanvasRenderingContext2D | null;
  private readonly billboardTexture: THREE.Texture;

  private readonly palette: TeamPalette;
  private readonly callsign: string;
  private readonly fadeMaterials: THREE.MeshStandardMaterial[] = [];
  private readonly hitFlashMaterials: THREE.MeshStandardMaterial[] = [];
  private readonly originalEmissives = new Map<THREE.MeshStandardMaterial, THREE.Color>();
  private readonly disposables: Array<{ dispose(): void }> = [];

  // Animation state
  private stridePhase = 0;
  private strideBlend = 0;
  private idleTime = 0;
  private currentAimPitch = 0;
  private recoilAmount = 0;
  private hitFlashTimer = 0;
  private deathTimer = 0;
  private deathFallSide = 1;
  private wasDead = false;
  private currentOpacity = 1;

  // Billboard dirty tracking
  private lastBillboardHp = -1;
  private lastBillboardMaxHp = -1;

  // Scratch vectors to avoid per-frame allocations
  private readonly tmpVecA = new THREE.Vector3();
  private readonly tmpVecB = new THREE.Vector3();
  private readonly tmpVecC = new THREE.Vector3();
  private readonly tmpQuat = new THREE.Quaternion();
  private readonly upAxis = new THREE.Vector3(0, 1, 0);

  constructor(options: BotMeshOptions) {
    this.callsign = options.name;
    this.palette = TEAM_PALETTES[options.team];

    this.root = new THREE.Group();
    this.root.name = `BotRoot_${options.name}`;

    this.avatarGroup = new THREE.Group();
    this.avatarGroup.name = `BotAvatar_${options.name}`;
    this.root.add(this.avatarGroup);

    this.bodyPivot = new THREE.Group();
    this.avatarGroup.add(this.bodyPivot);

    // Build shared materials for this soldier
    const armorMat = this.makeStandardMat(this.palette.armor, 0.45, 0.25, true);
    const armorDarkMat = this.makeStandardMat(this.palette.armorDark, 0.55, 0.2, true);
    const fatiguesMat = this.makeStandardMat(this.palette.fatigues, 0.84, 0.05, true);
    const gearMat = this.makeStandardMat(0x2d3239, 0.72, 0.18, false);
    const bootMat = this.makeStandardMat(0x181a1e, 0.8, 0.1, false);
    const skinMaskMat = this.makeStandardMat(0x25282e, 0.88, 0.04, false);
    const gunMetalMat = this.makeStandardMat(0x1f242b, 0.36, 0.72, false);
    const gunAccentMat = this.makeStandardMat(0x3a424d, 0.45, 0.55, false);
    const visorMat = this.makeStandardMat(this.palette.visor, 0.15, 0.4, false, this.palette.visor, 1.35);
    const accentGlowMat = this.makeStandardMat(
      this.palette.accent,
      0.3,
      0.2,
      false,
      this.palette.accent,
      0.65
    );

    // ========================================================================
    // LEGS (Hip at y = 0.88m -> Knee at y = 0.44m -> Boot sole at y = 0.00m)
    // ========================================================================
    const buildLeg = (sideX: number): { hip: THREE.Group; knee: THREE.Group } => {
      const hip = new THREE.Group();
      hip.position.set(sideX, 0.88, 0);
      this.bodyPivot.add(hip);

      const thigh = this.makeBox(0.155, 0.44, 0.165, fatiguesMat);
      thigh.position.set(0, -0.22, 0);
      hip.add(thigh);

      // Thigh tactical holster/pouch
      const thighStrap = this.makeBox(0.168, 0.09, 0.175, gearMat);
      thighStrap.position.set(0, -0.2, 0);
      hip.add(thighStrap);

      // Armored knee pad
      const kneePad = this.makeBox(0.14, 0.11, 0.06, armorDarkMat);
      kneePad.position.set(0, -0.42, 0.08);
      hip.add(kneePad);

      const knee = new THREE.Group();
      knee.position.set(0, -0.44, 0);
      hip.add(knee);

      const shin = this.makeBox(0.135, 0.34, 0.145, fatiguesMat);
      shin.position.set(0, -0.17, 0);
      knee.add(shin);

      // Shin guard strip
      const shinPlate = this.makeBox(0.12, 0.24, 0.04, armorDarkMat);
      shinPlate.position.set(0, -0.16, 0.072);
      knee.add(shinPlate);

      // Combat boot (height 0.12m, centered at -0.38 -> bottom at -0.44, world y=0.00)
      const boot = this.makeBox(0.14, 0.12, 0.25, bootMat);
      boot.position.set(0, -0.38, 0.045);
      knee.add(boot);

      return { hip, knee };
    };

    const leftLeg = buildLeg(0.115);
    this.leftHipPivot = leftLeg.hip;
    this.leftKneePivot = leftLeg.knee;

    const rightLeg = buildLeg(-0.115);
    this.rightHipPivot = rightLeg.hip;
    this.rightKneePivot = rightLeg.knee;

    // Pelvis & tactical utility belt (y = 0.88 .. 0.98)
    const pelvis = this.makeBox(0.36, 0.12, 0.23, fatiguesMat);
    pelvis.position.set(0, 0.91, 0);
    this.bodyPivot.add(pelvis);

    const belt = this.makeBox(0.39, 0.07, 0.25, gearMat);
    belt.position.set(0, 0.95, 0);
    this.bodyPivot.add(belt);

    const beltBuckle = this.makeBox(0.08, 0.06, 0.03, armorMat);
    beltBuckle.position.set(0, 0.95, 0.13);
    this.bodyPivot.add(beltBuckle);

    // ========================================================================
    // TORSO (y = 0.96 .. 1.44m)
    // ========================================================================
    this.torsoPivot = new THREE.Group();
    this.torsoPivot.position.set(0, 0.96, 0);
    this.bodyPivot.add(this.torsoPivot);

    // Base torso
    const torsoCore = this.makeBox(0.39, 0.46, 0.23, fatiguesMat);
    torsoCore.position.set(0, 0.23, 0);
    this.torsoPivot.add(torsoCore);

    // Armored plate carrier vest (team color primary)
    const chestVest = this.makeBox(0.42, 0.36, 0.27, armorMat);
    chestVest.position.set(0, 0.25, 0.005);
    this.torsoPivot.add(chestVest);

    // Chest rig magazine pouches (3 crisp front pouches)
    for (let i = -1; i <= 1; i++) {
      const pouch = this.makeBox(0.085, 0.13, 0.06, armorDarkMat);
      pouch.position.set(i * 0.105, 0.17, 0.155);
      this.torsoPivot.add(pouch);
    }

    // Glowing team ID strip across upper chest & back
    const frontStrip = this.makeBox(0.28, 0.035, 0.02, accentGlowMat);
    frontStrip.position.set(0, 0.37, 0.145);
    this.torsoPivot.add(frontStrip);

    const backStrip = this.makeBox(0.24, 0.035, 0.02, accentGlowMat);
    backStrip.position.set(0, 0.39, -0.14);
    this.torsoPivot.add(backStrip);

    // Armored collar
    const collar = this.makeBox(0.24, 0.06, 0.22, armorDarkMat);
    collar.position.set(0, 0.46, -0.01);
    this.torsoPivot.add(collar);

    // Tactical backpack + comm antenna
    const backpack = this.makeBox(0.3, 0.34, 0.16, gearMat);
    backpack.position.set(0, 0.24, -0.195);
    this.torsoPivot.add(backpack);

    const packAccent = this.makeBox(0.24, 0.1, 0.03, armorDarkMat);
    packAccent.position.set(0, 0.31, -0.275);
    this.torsoPivot.add(packAccent);

    const antennaGeo = new THREE.CylinderGeometry(0.007, 0.01, 0.28, 6);
    this.disposables.push(antennaGeo);
    const antenna = new THREE.Mesh(antennaGeo, gunMetalMat);
    antenna.position.set(0.11, 0.52, -0.21);
    antenna.castShadow = true;
    this.torsoPivot.add(antenna);

    // ========================================================================
    // HEAD & HELMET (World y = 1.46 .. 1.75m exact!)
    // ========================================================================
    this.headPivot = new THREE.Group();
    this.headPivot.position.set(0, 0.5, 0); // World y = 1.46
    this.torsoPivot.add(this.headPivot);

    const neckGeo = new THREE.CylinderGeometry(0.065, 0.075, 0.09, 8);
    this.disposables.push(neckGeo);
    const neck = new THREE.Mesh(neckGeo, skinMaskMat);
    neck.position.set(0, 0.02, 0);
    this.headPivot.add(neck);

    // Head base / tactical balaclava
    const headBase = this.makeBox(0.2, 0.21, 0.21, skinMaskMat);
    headBase.position.set(0, 0.145, 0);
    this.headPivot.add(headBase);

    // Helmet upper shell (crown reaches local y = 0.29 -> world y = 1.75m!)
    const helmetCrown = this.makeBox(0.235, 0.135, 0.255, armorMat);
    helmetCrown.position.set(0, 0.222, -0.005);
    this.headPivot.add(helmetCrown);

    // Angled helmet brow brim
    const helmetBrim = this.makeBox(0.23, 0.035, 0.07, armorDarkMat);
    helmetBrim.position.set(0, 0.205, 0.125);
    this.headPivot.add(helmetBrim);

    // Side helmet ear-pro pods
    const earL = this.makeBox(0.04, 0.09, 0.09, gearMat);
    earL.position.set(0.122, 0.15, -0.01);
    this.headPivot.add(earL);

    const earR = this.makeBox(0.04, 0.09, 0.09, gearMat);
    earR.position.set(-0.122, 0.15, -0.01);
    this.headPivot.add(earR);

    // Bright glowing tactical visor
    const visor = this.makeBox(0.195, 0.072, 0.04, visorMat);
    visor.position.set(0, 0.158, 0.105);
    this.headPivot.add(visor);

    // ========================================================================
    // SHOULDERS, ARMS & TACTICAL RIFLE
    // ========================================================================
    this.weaponPivot = new THREE.Group();
    this.weaponPivot.position.set(0, 0.39, 0.04); // World y = 1.35m shoulder aim line
    this.torsoPivot.add(this.weaponPivot);

    // Right arm (trigger arm, x = -0.26)
    this.rightShoulderPivot = new THREE.Group();
    this.rightShoulderPivot.position.set(-0.265, 0, -0.02);
    this.weaponPivot.add(this.rightShoulderPivot);

    const rightPauldron = this.makeBox(0.145, 0.13, 0.17, armorMat);
    rightPauldron.position.set(-0.01, 0.01, 0);
    this.rightShoulderPivot.add(rightPauldron);

    const rightUpperArm = this.makeBox(0.115, 0.28, 0.12, fatiguesMat);
    rightUpperArm.position.set(0, -0.14, 0.05);
    rightUpperArm.rotation.x = -0.55;
    this.rightShoulderPivot.add(rightUpperArm);

    const rightForearm = this.makeBox(0.1, 0.26, 0.105, armorDarkMat);
    rightForearm.position.set(0.055, -0.17, 0.23);
    rightForearm.rotation.x = -1.42;
    rightForearm.rotation.z = 0.22;
    this.rightShoulderPivot.add(rightForearm);

    // Left arm (support / grapple launcher arm, x = +0.26)
    this.leftShoulderPivot = new THREE.Group();
    this.leftShoulderPivot.position.set(0.265, 0, -0.02);
    this.weaponPivot.add(this.leftShoulderPivot);

    const leftPauldron = this.makeBox(0.145, 0.13, 0.17, armorMat);
    leftPauldron.position.set(0.01, 0.01, 0);
    this.leftShoulderPivot.add(leftPauldron);

    const leftUpperArm = this.makeBox(0.115, 0.28, 0.12, fatiguesMat);
    leftUpperArm.position.set(-0.02, -0.13, 0.09);
    leftUpperArm.rotation.x = -0.75;
    leftUpperArm.rotation.z = -0.2;
    this.leftShoulderPivot.add(leftUpperArm);

    const leftForearm = this.makeBox(0.1, 0.28, 0.105, armorDarkMat);
    leftForearm.position.set(-0.18, -0.16, 0.34);
    leftForearm.rotation.x = -1.48;
    leftForearm.rotation.z = -0.62;
    this.leftShoulderPivot.add(leftForearm);

    // Wrist-mounted grapple emitter anchor on left forearm
    this.grappleHandAnchor = new THREE.Object3D();
    this.grappleHandAnchor.position.set(-0.24, -0.15, 0.48);
    this.leftShoulderPivot.add(this.grappleHandAnchor);

    // 3D Tactical Rifle (QBZ-191 silhouette) mounted cleanly in weaponPivot
    this.rifleGroup = new THREE.Group();
    this.rifleGroup.position.set(-0.17, -0.13, 0.34);
    this.weaponPivot.add(this.rifleGroup);

    const receiver = this.makeBox(0.068, 0.105, 0.42, gunMetalMat);
    receiver.position.set(0, 0, 0.05);
    this.rifleGroup.add(receiver);

    const stock = this.makeBox(0.058, 0.115, 0.22, gunAccentMat);
    stock.position.set(0, -0.01, -0.24);
    this.rifleGroup.add(stock);

    const handguard = this.makeBox(0.062, 0.085, 0.26, gunAccentMat);
    handguard.position.set(0, 0.005, 0.34);
    this.rifleGroup.add(handguard);

    const barrelGeo = new THREE.CylinderGeometry(0.016, 0.018, 0.34, 8);
    barrelGeo.rotateX(Math.PI * 0.5);
    this.disposables.push(barrelGeo);
    const barrel = new THREE.Mesh(barrelGeo, gunMetalMat);
    barrel.position.set(0, 0.012, 0.56);
    barrel.castShadow = true;
    this.rifleGroup.add(barrel);

    const muzzleBrake = this.makeBox(0.036, 0.036, 0.065, gunAccentMat);
    muzzleBrake.position.set(0, 0.012, 0.72);
    this.rifleGroup.add(muzzleBrake);

    const magazine = this.makeBox(0.046, 0.19, 0.075, gunAccentMat);
    magazine.position.set(0, -0.125, 0.12);
    magazine.rotation.x = 0.22;
    this.rifleGroup.add(magazine);

    const grip = this.makeBox(0.042, 0.12, 0.055, gearMat);
    grip.position.set(0, -0.095, -0.07);
    grip.rotation.x = -0.28;
    this.rifleGroup.add(grip);

    // Top tactical optic + subtle glowing sight accent
    const opticBody = this.makeBox(0.05, 0.058, 0.11, gearMat);
    opticBody.position.set(0, 0.082, 0.04);
    this.rifleGroup.add(opticBody);

    const opticGlow = this.makeBox(0.028, 0.028, 0.012, accentGlowMat);
    opticGlow.position.set(0, 0.082, 0.096);
    this.rifleGroup.add(opticGlow);

    // Muzzle world-space anchor at exact barrel tip
    this.muzzleAnchor = new THREE.Object3D();
    this.muzzleAnchor.position.set(0, 0.012, 0.77);
    this.rifleGroup.add(this.muzzleAnchor);

    // ========================================================================
    // WORLD-SPACE GRAPPLE LINE & ANCHOR CLAW
    // ========================================================================
    this.grappleGroup = new THREE.Group();
    this.grappleGroup.visible = false;
    this.root.add(this.grappleGroup);

    const cableGeo = new THREE.CylinderGeometry(0.022, 0.022, 1, 6);
    this.disposables.push(cableGeo);
    const cableMat = new THREE.MeshBasicMaterial({
      color: this.palette.grappleColor,
      transparent: true,
      opacity: 0.92,
    });
    this.disposables.push(cableMat);
    this.grappleCableMesh = new THREE.Mesh(cableGeo, cableMat);
    this.grappleGroup.add(this.grappleCableMesh);

    const clawGeo = new THREE.ConeGeometry(0.11, 0.28, 6);
    this.disposables.push(clawGeo);
    const clawMat = new THREE.MeshStandardMaterial({
      color: 0xdbeafe,
      emissive: this.palette.grappleColor,
      emissiveIntensity: 0.85,
      metalness: 0.8,
      roughness: 0.25,
    });
    this.disposables.push(clawMat);
    this.grappleClawMesh = new THREE.Mesh(clawGeo, clawMat);
    this.grappleGroup.add(this.grappleClawMesh);

    // ========================================================================
    // FLOATING WORLD-SPACE HEALTH BAR & CALLSIGN BILLBOARD
    // ========================================================================
    if (typeof document !== 'undefined') {
      const canvas = document.createElement('canvas');
      canvas.width = 256;
      canvas.height = 64;
      this.billboardCanvas = canvas;
      this.billboardCtx = canvas.getContext('2d');
      const tex = new THREE.CanvasTexture(canvas);
      tex.colorSpace = THREE.SRGBColorSpace;
      tex.needsUpdate = true;
      this.billboardTexture = tex;
    } else {
      this.billboardCanvas = null;
      this.billboardCtx = null;
      const fallback = new THREE.DataTexture(new Uint8Array([0, 0, 0, 0]), 1, 1);
      fallback.needsUpdate = true;
      this.billboardTexture = fallback;
    }
    this.disposables.push(this.billboardTexture);

    const spriteMat = new THREE.SpriteMaterial({
      map: this.billboardTexture,
      transparent: true,
      depthTest: true,
      depthWrite: false,
    });
    this.disposables.push(spriteMat);

    this.billboardSprite = new THREE.Sprite(spriteMat);
    this.billboardSprite.scale.set(1.45, 0.36, 1);
    this.billboardSprite.position.set(0, PLAYER_HEIGHT + 0.36, 0);
    this.billboardSprite.visible = false;
    this.root.add(this.billboardSprite);

    this.redrawBillboard(options.maxHp ?? 100, options.maxHp ?? 100);
  }

  private makeStandardMat(
    color: number,
    roughness: number,
    metalness: number,
    enableHitFlash: boolean,
    emissive = 0x000000,
    emissiveIntensity = 0
  ): THREE.MeshStandardMaterial {
    const mat = new THREE.MeshStandardMaterial({
      color,
      roughness,
      metalness,
      emissive,
      emissiveIntensity,
      transparent: false,
      opacity: 1,
    });
    this.disposables.push(mat);
    this.fadeMaterials.push(mat);
    if (enableHitFlash) {
      this.hitFlashMaterials.push(mat);
      this.originalEmissives.set(mat, mat.emissive.clone());
    }
    return mat;
  }

  private makeBox(
    w: number,
    h: number,
    d: number,
    mat: THREE.Material
  ): THREE.Mesh {
    const geo = new THREE.BoxGeometry(w, h, d);
    this.disposables.push(geo);
    const mesh = new THREE.Mesh(geo, mat);
    mesh.castShadow = true;
    mesh.receiveShadow = true;
    return mesh;
  }

  /** Syncs the soldier's world feet position and heading yaw (radians, +Z forward). */
  setTransform(pos: Vec3, yaw: number): void {
    this.avatarGroup.position.set(pos.x, pos.y, pos.z);
    this.avatarGroup.rotation.y = yaw;
    this.billboardSprite.position.set(pos.x, pos.y + PLAYER_HEIGHT + 0.36, pos.z);
  }

  /** Triggers a brief recoil kick on the rifle when firing a round. */
  triggerFireRecoil(): void {
    this.recoilAmount = Math.min(1, this.recoilAmount + 0.72);
  }

  /** Triggers a crisp emissive flash when hit by bullets/explosions/debris. */
  triggerHitFlash(): void {
    this.hitFlashTimer = 0.1;
  }

  /** Returns the world-space 3D position of the tactical rifle's muzzle tip. */
  getMuzzleWorldPosition(): Vec3 {
    this.avatarGroup.updateWorldMatrix(true, true);
    this.muzzleAnchor.getWorldPosition(this.tmpVecA);
    return { x: this.tmpVecA.x, y: this.tmpVecA.y, z: this.tmpVecA.z };
  }

  /** Returns the world-space 3D position of the left-wrist grapple launcher. */
  getGrappleHandWorldPosition(): Vec3 {
    this.avatarGroup.updateWorldMatrix(true, true);
    this.grappleHandAnchor.getWorldPosition(this.tmpVecA);
    return { x: this.tmpVecA.x, y: this.tmpVecA.y, z: this.tmpVecA.z };
  }

  /**
   * Renders or hides a visible 3D tactical grapple line between `from` and `to`
   * in world coordinates. Pass `to = null` to hide the grapple cable.
   */
  setGrappleLine(from: Vec3, to: Vec3 | null): void {
    if (!to) {
      this.grappleGroup.visible = false;
      return;
    }

    this.tmpVecA.set(from.x, from.y, from.z);
    this.tmpVecB.set(to.x, to.y, to.z);
    this.tmpVecC.subVectors(this.tmpVecB, this.tmpVecA);

    const len = this.tmpVecC.length();
    if (len < 0.05) {
      this.grappleGroup.visible = false;
      return;
    }

    this.grappleGroup.visible = true;

    // Position cable midpoint and orient +Y cylinder along segment
    this.grappleCableMesh.position
      .copy(this.tmpVecA)
      .addScaledVector(this.tmpVecC, 0.5);
    this.grappleCableMesh.scale.set(1, len, 1);

    const dir = this.tmpVecC.multiplyScalar(1 / len);
    this.tmpQuat.setFromUnitVectors(this.upAxis, dir);
    this.grappleCableMesh.quaternion.copy(this.tmpQuat);

    // Anchor claw at target tip pointing into anchor surface
    this.grappleClawMesh.position.copy(this.tmpVecB);
    this.grappleClawMesh.quaternion.copy(this.tmpQuat);
  }

  /**
   * Updates floating world-space callsign + health bar visibility and content.
   * Visible when alive and either damaged or within 30m of the camera.
   */
  updateBillboard(
    cameraPos: Vec3 | undefined,
    hp: number,
    maxHp: number,
    alive: boolean
  ): void {
    if (!alive) {
      this.billboardSprite.visible = false;
      return;
    }

    const roundedHp = Math.max(0, Math.ceil(hp));
    const roundedMax = Math.max(1, Math.ceil(maxHp));
    if (roundedHp !== this.lastBillboardHp || roundedMax !== this.lastBillboardMaxHp) {
      this.redrawBillboard(roundedHp, roundedMax);
    }

    const isDamaged = roundedHp < roundedMax;
    if (!cameraPos) {
      this.billboardSprite.visible = isDamaged;
      return;
    }

    const dx = this.avatarGroup.position.x - cameraPos.x;
    const dy = this.avatarGroup.position.y + PLAYER_HEIGHT - cameraPos.y;
    const dz = this.avatarGroup.position.z - cameraPos.z;
    const dist = Math.hypot(dx, dy, dz);

    const shouldShow = isDamaged || dist <= BILLBOARD_VISIBLE_DIST;
    this.billboardSprite.visible = shouldShow;
    if (shouldShow) {
      // Gentle distance scale compensation so callsigns stay legible without towering up close
      const scaleFactor = clamp(0.85 + dist * 0.014, 0.85, 1.45);
      this.billboardSprite.scale.set(1.45 * scaleFactor, 0.36 * scaleFactor, 1);
    }
  }

  private redrawBillboard(hp: number, maxHp: number): void {
    this.lastBillboardHp = hp;
    this.lastBillboardMaxHp = maxHp;

    const ctx = this.billboardCtx;
    const canvas = this.billboardCanvas;
    if (!ctx || !canvas) return;

    const w = canvas.width;
    const h = canvas.height;
    ctx.clearRect(0, 0, w, h);

    // Translucent dark tactical backing pill
    ctx.fillStyle = 'rgba(10, 16, 28, 0.78)';
    this.fillRoundRect(ctx, 6, 4, w - 12, h - 8, 10);

    // Subtle colored top accent border
    ctx.strokeStyle = this.palette.badgeHex;
    ctx.lineWidth = 2;
    this.strokeRoundRect(ctx, 6, 4, w - 12, h - 8, 10);

    // Team indicator dot + callsign
    ctx.fillStyle = this.palette.badgeHex;
    ctx.beginPath();
    ctx.arc(24, 24, 5.5, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#f8fafc';
    ctx.font = '700 22px "Microsoft YaHei", "PingFang SC", "Segoe UI", sans-serif';
    ctx.textAlign = 'left';
    ctx.textBaseline = 'middle';
    ctx.fillText(this.callsign, 38, 24);

    // Numeric HP on right
    ctx.fillStyle = 'rgba(226, 232, 240, 0.88)';
    ctx.font = '700 17px "Segoe UI", Arial, sans-serif';
    ctx.textAlign = 'right';
    ctx.fillText(`${hp}`, w - 18, 24);

    // Health bar track
    const barX = 16;
    const barY = 42;
    const barW = w - 32;
    const barH = 10;
    ctx.fillStyle = 'rgba(255, 255, 255, 0.16)';
    this.fillRoundRect(ctx, barX, barY, barW, barH, 4);

    // Health bar fill
    const ratio = clamp(hp / maxHp, 0, 1);
    if (ratio > 0) {
      ctx.fillStyle = ratio < 0.3 ? '#ff4d4f' : this.palette.hpBarHex;
      this.fillRoundRect(ctx, barX, barY, Math.max(4, barW * ratio), barH, 4);
    }

    this.billboardTexture.needsUpdate = true;
  }

  private fillRoundRect(
    ctx: CanvasRenderingContext2D,
    x: number,
    y: number,
    w: number,
    h: number,
    r: number
  ): void {
    const radius = Math.min(r, w * 0.5, h * 0.5);
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.arcTo(x + w, y, x + w, y + h, radius);
    ctx.arcTo(x + w, y + h, x, y + h, radius);
    ctx.arcTo(x, y + h, x, y, radius);
    ctx.arcTo(x, y, x + w, y, radius);
    ctx.closePath();
    ctx.fill();
  }

  private strokeRoundRect(
    ctx: CanvasRenderingContext2D,
    x: number,
    y: number,
    w: number,
    h: number,
    r: number
  ): void {
    const radius = Math.min(r, w * 0.5, h * 0.5);
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.arcTo(x + w, y, x + w, y + h, radius);
    ctx.arcTo(x + w, y + h, x, y + h, radius);
    ctx.arcTo(x, y + h, x, y, radius);
    ctx.arcTo(x, y, x + w, y, radius);
    ctx.closePath();
    ctx.stroke();
  }

  /**
   * Procedural skeletal animation controller.
   */
  updateAnimation(
    dt: number,
    speed: number,
    isGrounded: boolean,
    isAiming: boolean,
    aimPitch: number,
    isDead: boolean,
    isGrappling: boolean
  ): void {
    const safeDt = Math.min(dt, 0.1);
    this.idleTime += safeDt;

    // Update hit flash decay
    if (this.hitFlashTimer > 0) {
      this.hitFlashTimer = Math.max(0, this.hitFlashTimer - safeDt);
      const flashStrength = this.hitFlashTimer / 0.1;
      for (const mat of this.hitFlashMaterials) {
        mat.emissive.setRGB(flashStrength * 0.85, flashStrength * 0.25, flashStrength * 0.2);
        mat.emissiveIntensity = flashStrength > 0.01 ? 0.9 : 0;
      }
    } else {
      for (const mat of this.hitFlashMaterials) {
        const orig = this.originalEmissives.get(mat);
        if (orig) mat.emissive.copy(orig);
        mat.emissiveIntensity = 0;
      }
    }

    // Decay rifle firing recoil
    if (this.recoilAmount > 0.001) {
      this.recoilAmount *= Math.exp(-16 * safeDt);
    } else {
      this.recoilAmount = 0;
    }

    // ========================================================================
    // DEATH COLLAPSE & PRE-RESPAWN FADE
    // ========================================================================
    if (isDead) {
      if (!this.wasDead) {
        this.wasDead = true;
        this.deathTimer = 0;
        this.deathFallSide = Math.random() > 0.5 ? 1 : -1;
        this.grappleGroup.visible = false;
      }

      this.deathTimer += safeDt;
      const collapseT = clamp(this.deathTimer / DEATH_COLLAPSE_DURATION, 0, 1);
      // Gravity-accelerated fall curve with tiny settle bounce
      const eased =
        collapseT < 0.82
          ? (collapseT / 0.82) * (collapseT / 0.82)
          : 1 - Math.sin(((collapseT - 0.82) / 0.18) * Math.PI) * 0.04;

      this.bodyPivot.rotation.x = -eased * Math.PI * 0.47;
      this.bodyPivot.rotation.z = eased * 0.18 * this.deathFallSide;
      this.bodyPivot.position.y = lerp(0, 0.16, eased);

      // Relax limbs as soldier falls
      this.leftHipPivot.rotation.x = lerp(this.leftHipPivot.rotation.x, 0.2, safeDt * 8);
      this.rightHipPivot.rotation.x = lerp(this.rightHipPivot.rotation.x, -0.15, safeDt * 8);
      this.leftKneePivot.rotation.x = lerp(this.leftKneePivot.rotation.x, 0.35, safeDt * 8);
      this.rightKneePivot.rotation.x = lerp(this.rightKneePivot.rotation.x, 0.2, safeDt * 8);
      this.weaponPivot.rotation.x = lerp(this.weaponPivot.rotation.x, 0.45, safeDt * 7);

      // Fade cleanly right before respawn
      if (this.deathTimer >= DEATH_FADE_START) {
        const fadeT = clamp(
          (this.deathTimer - DEATH_FADE_START) / DEATH_FADE_DURATION,
          0,
          1
        );
        this.setOpacity(1 - fadeT);
      }
      return;
    }

    // Restore pose & opacity on respawn
    if (this.wasDead) {
      this.wasDead = false;
      this.deathTimer = 0;
      this.bodyPivot.rotation.set(0, 0, 0);
      this.bodyPivot.position.set(0, 0, 0);
      this.setOpacity(1);
    }

    // Smoothly track aim pitch (negative X rotation tilts +Z forward UP)
    const clampedPitch = clamp(aimPitch, -1.15, 1.15);
    this.currentAimPitch = lerp(this.currentAimPitch, clampedPitch, safeDt * 14);

    // ========================================================================
    // GRAPPLING / AIRBORNE / GROUNDED LOCOMOTION
    // ========================================================================
    if (isGrappling) {
      // Zip-line hero pose: torso angled forward, left arm extended along cable, legs trailing
      this.bodyPivot.position.y = lerp(this.bodyPivot.position.y, 0.05, safeDt * 10);
      this.bodyPivot.rotation.x = lerp(this.bodyPivot.rotation.x, 0.22, safeDt * 10);
      this.bodyPivot.rotation.z = lerp(this.bodyPivot.rotation.z, 0, safeDt * 10);

      this.leftHipPivot.rotation.x = lerp(this.leftHipPivot.rotation.x, 0.38, safeDt * 10);
      this.rightHipPivot.rotation.x = lerp(this.rightHipPivot.rotation.x, 0.14, safeDt * 10);
      this.leftKneePivot.rotation.x = lerp(this.leftKneePivot.rotation.x, 0.55, safeDt * 10);
      this.rightKneePivot.rotation.x = lerp(this.rightKneePivot.rotation.x, 0.32, safeDt * 10);

      // Left arm thrusts forward aiming the grapple cable
      this.leftShoulderPivot.rotation.x = lerp(
        this.leftShoulderPivot.rotation.x,
        -0.72,
        safeDt * 14
      );
      this.leftShoulderPivot.rotation.z = lerp(
        this.leftShoulderPivot.rotation.z,
        0.15,
        safeDt * 14
      );
    } else if (!isGrounded) {
      // Airborne / jumping / falling balance pose
      this.bodyPivot.position.y = lerp(this.bodyPivot.position.y, 0, safeDt * 8);
      this.bodyPivot.rotation.x = lerp(this.bodyPivot.rotation.x, 0.08, safeDt * 8);
      this.bodyPivot.rotation.z = lerp(this.bodyPivot.rotation.z, 0, safeDt * 8);

      this.leftHipPivot.rotation.x = lerp(this.leftHipPivot.rotation.x, -0.35, safeDt * 8);
      this.rightHipPivot.rotation.x = lerp(this.rightHipPivot.rotation.x, 0.28, safeDt * 8);
      this.leftKneePivot.rotation.x = lerp(this.leftKneePivot.rotation.x, 0.65, safeDt * 8);
      this.rightKneePivot.rotation.x = lerp(this.rightKneePivot.rotation.x, 0.45, safeDt * 8);

      this.leftShoulderPivot.rotation.x = lerp(this.leftShoulderPivot.rotation.x, 0, safeDt * 10);
      this.leftShoulderPivot.rotation.z = lerp(this.leftShoulderPivot.rotation.z, 0, safeDt * 10);
    } else {
      // Grounded stride cycle proportional to horizontal speed
      const targetStride = clamp(speed / 5.2, 0, 1.15);
      this.strideBlend = lerp(this.strideBlend, targetStride, safeDt * 10);

      if (speed > 0.2) {
        this.stridePhase += safeDt * Math.max(2.0, speed) * 2.15;
      }

      const s = Math.sin(this.stridePhase);
      const c = Math.cos(this.stridePhase);
      const amp = this.strideBlend;

      // Legs swing cleanly in opposite phase with knee lift during forward swing
      this.leftHipPivot.rotation.x = -s * 0.62 * amp;
      this.rightHipPivot.rotation.x = s * 0.62 * amp;
      this.leftKneePivot.rotation.x = Math.max(0, c) * 0.85 * amp + 0.06 * amp;
      this.rightKneePivot.rotation.x = Math.max(0, -c) * 0.85 * amp + 0.06 * amp;

      // Subtle step bob & tactical forward lean
      const bob = Math.abs(s) * 0.05 * amp;
      const breath = Math.sin(this.idleTime * 2.3) * 0.008 * (1 - clamp(amp, 0, 1));
      this.bodyPivot.position.y = bob + breath;
      this.bodyPivot.rotation.x = lerp(
        this.bodyPivot.rotation.x,
        (isAiming ? 0.05 : 0.11) * amp,
        safeDt * 10
      );
      this.bodyPivot.rotation.z = lerp(this.bodyPivot.rotation.z, s * 0.03 * amp, safeDt * 10);

      // Left arm smoothly returns to rifle foregrip
      this.leftShoulderPivot.rotation.x = lerp(this.leftShoulderPivot.rotation.x, 0, safeDt * 12);
      this.leftShoulderPivot.rotation.z = lerp(this.leftShoulderPivot.rotation.z, 0, safeDt * 12);
    }

    // ========================================================================
    // TORSO, HEAD & RIFLE AIMING + RECOIL KICK
    // ========================================================================
    const readyPitch = isAiming ? this.currentAimPitch : this.currentAimPitch * 0.35 - 0.12;
    const recoilPitch = this.recoilAmount * 0.16;

    // Torso subtle twist when patrolling vs squared up when aiming
    const targetTorsoYaw = isAiming ? 0.08 : Math.sin(this.stridePhase) * 0.08 * this.strideBlend;
    this.torsoPivot.rotation.y = lerp(this.torsoPivot.rotation.y, targetTorsoYaw, safeDt * 12);

    // Head tracks vertical aim target
    this.headPivot.rotation.x = -this.currentAimPitch * 0.68;
    this.headPivot.rotation.y = -this.torsoPivot.rotation.y * 0.7;

    // Weapon rig pitches accurately toward target + recoil kick
    this.weaponPivot.rotation.x = -(readyPitch + recoilPitch);

    // Rifle kicks straight back along -Z when firing
    this.rifleGroup.position.z = 0.34 - this.recoilAmount * 0.075;
    this.rifleGroup.position.y = -0.13 + (isAiming ? 0.03 : -0.02) + this.recoilAmount * 0.015;
  }

  private setOpacity(alpha: number): void {
    const clamped = clamp(alpha, 0, 1);
    if (Math.abs(clamped - this.currentOpacity) < 0.01) return;
    this.currentOpacity = clamped;
    const needsTransparent = clamped < 0.99;
    for (const mat of this.fadeMaterials) {
      if (mat.transparent !== needsTransparent) {
        mat.transparent = needsTransparent;
        mat.needsUpdate = true;
      }
      mat.opacity = clamped;
    }
    this.avatarGroup.visible = clamped > 0.02;
  }

  dispose(): void {
    for (const item of this.disposables) {
      item.dispose();
    }
    this.disposables.length = 0;
    this.fadeMaterials.length = 0;
    this.hitFlashMaterials.length = 0;
    this.originalEmissives.clear();
  }
}
