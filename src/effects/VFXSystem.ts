import * as THREE from 'three';
import { MATERIALS, USTC_COLORS } from '../core/constants';
import type { EventBus } from '../core/events';
import type { MaterialType, Vec3 } from '../core/types';

// ============================================================================
// POOL CAPACITIES (Pre-allocated, zero per-frame GC)
// ============================================================================

const MAX_SMOKE_PUFFS = 420;
const MAX_FIRE_PUFFS = 260;
const MAX_EMBERS = 320;
const MAX_CHIPS = 340;
const MAX_GLASS_SHARDS = 180;
const MAX_PETALS = 260;
const MAX_SHOCKWAVES = 14;
const MAX_POINT_LIGHTS = 8;
const MAX_MUZZLE_FLARES = 6;
const MAX_TRACERS = 28;
const MAX_DECALS = 84;

// ============================================================================
// INTERNAL PARTICLE RECORDS
// ============================================================================

interface BillboardParticle {
  px: number;
  py: number;
  pz: number;
  vx: number;
  vy: number;
  vz: number;
  drag: number;
  gravity: number;
  age: number;
  life: number;
  sizeStart: number;
  sizeEnd: number;
  spin: number;
  spinSpeed: number;
  r0: number;
  g0: number;
  b0: number;
  r1: number;
  g1: number;
  b1: number;
  alphaPeak: number;
  fadeInFrac: number;
}

interface EmberParticle {
  px: number;
  py: number;
  pz: number;
  vx: number;
  vy: number;
  vz: number;
  gravity: number;
  drag: number;
  age: number;
  life: number;
  length: number;
  thickness: number;
  r0: number;
  g0: number;
  b0: number;
  r1: number;
  g1: number;
  b1: number;
  bounce: number;
}

interface ChipParticle {
  px: number;
  py: number;
  pz: number;
  vx: number;
  vy: number;
  vz: number;
  rx: number;
  ry: number;
  rz: number;
  vrx: number;
  vry: number;
  vrz: number;
  sx: number;
  sy: number;
  sz: number;
  gravity: number;
  age: number;
  life: number;
  r: number;
  g: number;
  b: number;
  bounce: number;
}

interface PetalParticle {
  px: number;
  py: number;
  pz: number;
  vx: number;
  vy: number;
  vz: number;
  rx: number;
  ry: number;
  rz: number;
  vrx: number;
  vry: number;
  vrz: number;
  scale: number;
  swayAmp: number;
  swayFreq: number;
  swayPhase: number;
  age: number;
  life: number;
  r: number;
  g: number;
  b: number;
}

interface ShockwaveSlot {
  mesh: THREE.Mesh;
  material: THREE.MeshBasicMaterial;
  active: boolean;
  age: number;
  life: number;
  startRadius: number;
  endRadius: number;
  peakOpacity: number;
}

interface LightSlot {
  light: THREE.PointLight;
  active: boolean;
  age: number;
  life: number;
  peakIntensity: number;
  colorStart: THREE.Color;
  colorEnd: THREE.Color;
  flicker: number;
}

interface MuzzleFlareSlot {
  group: THREE.Group;
  materials: THREE.MeshBasicMaterial[];
  active: boolean;
  age: number;
  life: number;
  baseScale: number;
}

interface TracerSlot {
  mesh: THREE.Mesh;
  material: THREE.MeshBasicMaterial;
  active: boolean;
  age: number;
  life: number;
  peakOpacity: number;
  length: number;
  radius: number;
}

interface DecalSlot {
  mesh: THREE.Mesh;
  material: THREE.MeshStandardMaterial;
  active: boolean;
}

// ============================================================================
// PROCEDURAL CANVAS TEXTURE GENERATORS
// ============================================================================

function createSmokeCloudTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    const puffs: Array<[number, number, number, number, number]> = [
      [128, 128, 92, 235, 0.42],
      [96, 114, 68, 250, 0.34],
      [158, 116, 66, 225, 0.32],
      [120, 158, 70, 200, 0.34],
      [154, 150, 58, 195, 0.3],
      [104, 148, 54, 210, 0.28],
      [130, 92, 58, 255, 0.34],
      [82, 134, 46, 220, 0.24],
      [174, 134, 44, 205, 0.22],
      [128, 128, 54, 255, 0.38],
      [112, 100, 42, 255, 0.26],
      [146, 106, 40, 240, 0.24],
      [136, 166, 48, 180, 0.26],
      [98, 164, 40, 185, 0.22],
    ];
    for (const [cx, cy, r, lum, alpha] of puffs) {
      const grad = ctx.createRadialGradient(cx, cy, r * 0.08, cx, cy, r);
      grad.addColorStop(0, `rgba(${lum}, ${lum}, ${lum}, ${alpha})`);
      grad.addColorStop(0.52, `rgba(${lum}, ${lum}, ${lum}, ${alpha * 0.55})`);
      grad.addColorStop(1, `rgba(${lum}, ${lum}, ${lum}, 0)`);
      ctx.fillStyle = grad;
      ctx.beginPath();
      ctx.arc(cx, cy, r, 0, Math.PI * 2);
      ctx.fill();
    }
    // Soft radial vignette mask so quad edges are strictly 0 alpha
    ctx.globalCompositeOperation = 'destination-in';
    const mask = ctx.createRadialGradient(128, 128, 20, 128, 128, 124);
    mask.addColorStop(0, 'rgba(255,255,255,1)');
    mask.addColorStop(0.75, 'rgba(255,255,255,0.85)');
    mask.addColorStop(1, 'rgba(255,255,255,0)');
    ctx.fillStyle = mask;
    ctx.fillRect(0, 0, size, size);
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createFirePlasmaTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    // Hot core glow
    const core = ctx.createRadialGradient(128, 128, 4, 128, 128, 118);
    core.addColorStop(0, 'rgba(255, 255, 255, 1.0)');
    core.addColorStop(0.22, 'rgba(255, 245, 215, 0.92)');
    core.addColorStop(0.48, 'rgba(255, 190, 120, 0.56)');
    core.addColorStop(0.76, 'rgba(235, 110, 45, 0.18)');
    core.addColorStop(1, 'rgba(180, 40, 10, 0)');
    ctx.fillStyle = core;
    ctx.fillRect(0, 0, size, size);

    // Turbulent plasma lobes
    ctx.globalCompositeOperation = 'lighter';
    const lobes: Array<[number, number, number, number]> = [
      [108, 104, 56, 0.45],
      [152, 112, 50, 0.42],
      [122, 152, 54, 0.38],
      [148, 146, 44, 0.34],
      [98, 138, 46, 0.35],
      [130, 88, 44, 0.4],
    ];
    for (const [cx, cy, r, a] of lobes) {
      const g = ctx.createRadialGradient(cx, cy, r * 0.1, cx, cy, r);
      g.addColorStop(0, `rgba(255, 245, 220, ${a})`);
      g.addColorStop(0.6, `rgba(255, 170, 90, ${a * 0.35})`);
      g.addColorStop(1, 'rgba(255, 100, 20, 0)');
      ctx.fillStyle = g;
      ctx.beginPath();
      ctx.arc(cx, cy, r, 0, Math.PI * 2);
      ctx.fill();
    }
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createShockwaveRingTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    const grad = ctx.createRadialGradient(128, 128, 56, 128, 128, 124);
    grad.addColorStop(0, 'rgba(255, 230, 170, 0)');
    grad.addColorStop(0.45, 'rgba(255, 220, 165, 0.08)');
    grad.addColorStop(0.74, 'rgba(255, 238, 200, 0.55)');
    grad.addColorStop(0.86, 'rgba(255, 252, 236, 0.96)');
    grad.addColorStop(0.94, 'rgba(255, 210, 145, 0.45)');
    grad.addColorStop(1, 'rgba(255, 180, 100, 0)');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, size, size);
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createMuzzleStarTexture(): THREE.CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    // Elongated flame cone pointing along +X (canvas right = barrel forward)
    const grad = ctx.createRadialGradient(28, 64, 3, 56, 64, 62);
    grad.addColorStop(0, 'rgba(255, 255, 255, 1)');
    grad.addColorStop(0.28, 'rgba(255, 240, 180, 0.95)');
    grad.addColorStop(0.62, 'rgba(255, 155, 45, 0.52)');
    grad.addColorStop(1, 'rgba(255, 90, 15, 0)');
    ctx.fillStyle = grad;
    ctx.beginPath();
    ctx.moveTo(6, 64);
    ctx.quadraticCurveTo(44, 18, 124, 64);
    ctx.quadraticCurveTo(44, 110, 6, 64);
    ctx.closePath();
    ctx.fill();

    // Side muzzle brake gas jets
    const side = ctx.createRadialGradient(24, 64, 2, 24, 64, 52);
    side.addColorStop(0, 'rgba(255, 250, 220, 0.95)');
    side.addColorStop(0.55, 'rgba(255, 165, 60, 0.45)');
    side.addColorStop(1, 'rgba(255, 100, 20, 0)');
    ctx.fillStyle = side;
    ctx.beginPath();
    ctx.ellipse(24, 64, 16, 52, 0, 0, Math.PI * 2);
    ctx.fill();
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createPetalTexture(): THREE.CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    const grad = ctx.createLinearGradient(64, 116, 64, 12);
    grad.addColorStop(0, 'rgba(255, 255, 255, 0.96)');
    grad.addColorStop(0.55, 'rgba(248, 244, 246, 0.92)');
    grad.addColorStop(1, 'rgba(235, 228, 232, 0.85)');
    ctx.fillStyle = grad;
    ctx.beginPath();
    ctx.moveTo(64, 116);
    ctx.bezierCurveTo(22, 92, 16, 40, 44, 18);
    ctx.quadraticCurveTo(56, 12, 64, 28); // Delicate sakura notch
    ctx.quadraticCurveTo(72, 12, 84, 18);
    ctx.bezierCurveTo(112, 40, 106, 92, 64, 116);
    ctx.closePath();
    ctx.fill();

    // Subtle central vein
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.45)';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(64, 108);
    ctx.lineTo(64, 34);
    ctx.stroke();
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createBulletHoleTexture(): THREE.CanvasTexture {
  const size = 128;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);

    // Outer pale pulverized concrete dust rim
    const dust = ctx.createRadialGradient(64, 64, 16, 64, 64, 58);
    dust.addColorStop(0, 'rgba(180, 175, 165, 0.65)');
    dust.addColorStop(0.55, 'rgba(145, 140, 132, 0.35)');
    dust.addColorStop(1, 'rgba(120, 115, 108, 0)');
    ctx.fillStyle = dust;
    ctx.fillRect(0, 0, size, size);

    // Radial micro-cracks
    ctx.strokeStyle = 'rgba(28, 25, 22, 0.78)';
    ctx.lineWidth = 1.8;
    const crackAngles = [0.2, 0.95, 1.75, 2.5, 3.4, 4.3, 5.2, 5.95];
    for (let i = 0; i < crackAngles.length; i++) {
      const a = crackAngles[i];
      const len = 26 + ((i * 19) % 24);
      const midA = a + (i % 2 === 0 ? 0.12 : -0.11);
      ctx.beginPath();
      ctx.moveTo(64 + Math.cos(a) * 10, 64 + Math.sin(a) * 10);
      ctx.lineTo(64 + Math.cos(midA) * (len * 0.55), 64 + Math.sin(midA) * (len * 0.55));
      ctx.lineTo(64 + Math.cos(a) * len, 64 + Math.sin(a) * len);
      ctx.stroke();
    }

    // Chipped dark crater ring
    const ring = ctx.createRadialGradient(64, 64, 8, 64, 64, 24);
    ring.addColorStop(0, 'rgba(14, 12, 11, 0.96)');
    ring.addColorStop(0.58, 'rgba(38, 34, 30, 0.9)');
    ring.addColorStop(0.84, 'rgba(92, 86, 78, 0.55)');
    ring.addColorStop(1, 'rgba(92, 86, 78, 0)');
    ctx.fillStyle = ring;
    ctx.beginPath();
    ctx.arc(64, 64, 24, 0, Math.PI * 2);
    ctx.fill();
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function createScorchMarkTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.clearRect(0, 0, size, size);
    // Carbonized soot center
    const soot = ctx.createRadialGradient(128, 128, 12, 128, 128, 122);
    soot.addColorStop(0, 'rgba(12, 10, 9, 0.92)');
    soot.addColorStop(0.38, 'rgba(22, 19, 17, 0.78)');
    soot.addColorStop(0.7, 'rgba(42, 36, 32, 0.34)');
    soot.addColorStop(1, 'rgba(30, 26, 22, 0)');
    ctx.fillStyle = soot;
    ctx.fillRect(0, 0, size, size);

    // Streaky radial blast rays
    for (let i = 0; i < 24; i++) {
      const angle = (i / 24) * Math.PI * 2 + (i % 3) * 0.08;
      const len = 76 + ((i * 29) % 44);
      const width = 4 + (i % 4) * 3;
      ctx.save();
      ctx.translate(128, 128);
      ctx.rotate(angle);
      const ray = ctx.createLinearGradient(10, 0, len, 0);
      ray.addColorStop(0, 'rgba(15, 12, 10, 0.55)');
      ray.addColorStop(0.6, 'rgba(26, 22, 20, 0.25)');
      ray.addColorStop(1, 'rgba(26, 22, 20, 0)');
      ctx.fillStyle = ray;
      ctx.beginPath();
      ctx.moveTo(10, -width * 0.5);
      ctx.lineTo(len, 0);
      ctx.lineTo(10, width * 0.5);
      ctx.closePath();
      ctx.fill();
      ctx.restore();
    }
  }
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

// ============================================================================
// CUSTOM GEOMETRIES (Jagged chips & triangular glass shards)
// ============================================================================

function createJaggedChipGeometry(): THREE.BufferGeometry {
  const geo = new THREE.OctahedronGeometry(0.08, 0);
  const pos = geo.attributes.position;
  // Slightly asymmetric jagged rock/chip silhouette
  const scales = [1.3, 0.72, 1.05, 0.85, 1.2, 0.9];
  for (let i = 0; i < pos.count; i++) {
    const s = scales[i % scales.length];
    pos.setXYZ(i, pos.getX(i) * s * 1.15, pos.getY(i) * s * 0.75, pos.getZ(i) * s);
  }
  geo.computeVertexNormals();
  return geo;
}

function createGlassShardGeometry(): THREE.BufferGeometry {
  const geo = new THREE.BufferGeometry();
  // Thin sharp triangular prism shard
  const vertices = new Float32Array([
    // Front face
    0.0, 0.14, 0.008,
    -0.065, -0.09, 0.008,
    0.085, -0.055, 0.008,
    // Back face
    0.0, 0.14, -0.008,
    0.085, -0.055, -0.008,
    -0.065, -0.09, -0.008,
  ]);
  geo.setAttribute('position', new THREE.BufferAttribute(vertices, 3));
  geo.computeVertexNormals();
  return geo;
}

function createBillboardMaterial(
  texture: THREE.CanvasTexture,
  additive: boolean
): THREE.ShaderMaterial {
  return new THREE.ShaderMaterial({
    transparent: true,
    depthTest: true,
    depthWrite: false,
    blending: additive ? THREE.AdditiveBlending : THREE.NormalBlending,
    uniforms: {
      uMap: { value: texture },
      uIntensity: { value: additive ? 2.1 : 1.0 },
    },
    vertexShader: /* glsl */ `
      attribute vec4 aTint;
      attribute float aSpin;
      varying vec2 vUv;
      varying vec4 vTint;

      void main() {
        vUv = uv;
        vTint = aTint;

        vec3 center = (modelMatrix * instanceMatrix * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
        float sx = length(instanceMatrix[0].xyz);
        float sy = length(instanceMatrix[1].xyz);

        vec3 camRight = vec3(viewMatrix[0][0], viewMatrix[1][0], viewMatrix[2][0]);
        vec3 camUp    = vec3(viewMatrix[0][1], viewMatrix[1][1], viewMatrix[2][1]);

        float c = cos(aSpin);
        float s = sin(aSpin);
        vec2 rot = vec2(
          position.x * c - position.y * s,
          position.x * s + position.y * c
        );

        vec3 worldPos = center + camRight * (rot.x * sx) + camUp * (rot.y * sy);
        gl_Position = projectionMatrix * viewMatrix * vec4(worldPos, 1.0);
      }
    `,
    fragmentShader: /* glsl */ `
      uniform sampler2D uMap;
      uniform float uIntensity;
      varying vec2 vUv;
      varying vec4 vTint;

      void main() {
        vec4 tex = texture2D(uMap, vUv);
        float alpha = tex.a * vTint.a;
        if (alpha < 0.004) discard;
        gl_FragColor = vec4(tex.rgb * vTint.rgb * uIntensity, alpha);
        #include <tonemapping_fragment>
        #include <colorspace_fragment>
      }
    `,
  });
}

// ============================================================================
// MATERIAL PALETTE HELPERS
// ============================================================================

const MATERIAL_DUST_COLORS: Record<MaterialType, number> = {
  concrete: 0xcbc4b8,
  brick: 0xb65c47,
  glass: 0xd0ecf8,
  wood: 0xab8257,
  foliage: 0x628c4b,
  metal: 0x6d757e,
  stone: 0xa2a09a,
  ground: 0x918b80,
};

const CHERRY_PETAL_PALETTE = [
  USTC_COLORS.CHERRY_BLOSSOM,
  USTC_COLORS.CHERRY_BLOSSOM_DEEP,
  0xffdce7,
  0xfff1f5,
  0xf2a3bc,
];

const FOLIAGE_LEAF_PALETTE = [
  USTC_COLORS.FOLIAGE_GREEN,
  USTC_COLORS.LAWN_GREEN,
  0x6da34e,
  0x3c6934,
  0xd5ad42, // Autumnal golden ginkgo accents
];

// ============================================================================
// MAIN VFX SYSTEM
// ============================================================================

/**
 * High-realism pooled Three.js VFX system for USTC Campus Combat.
 * Renders multi-layer volumetric explosions, material-aware structural dust/chips,
 * glittering glass shatters, fluttering cherry blossom petals, velocity-stretched
 * glowing embers with ground bounce, 3D muzzle flashes, bullet tracers, and
 * ring-buffered bullet-hole / blast-scorch surface decals — all with zero per-frame GC.
 */
export class VFXSystem {
  private readonly scene: THREE.Scene;
  private readonly events: EventBus;
  private readonly root = new THREE.Group();
  private readonly unsubscribers: Array<() => void> = [];

  // Shared procedural textures
  private readonly smokeTex: THREE.CanvasTexture;
  private readonly fireTex: THREE.CanvasTexture;
  private readonly shockwaveTex: THREE.CanvasTexture;
  private readonly muzzleStarTex: THREE.CanvasTexture;
  private readonly petalTex: THREE.CanvasTexture;
  private readonly bulletHoleTex: THREE.CanvasTexture;
  private readonly scorchTex: THREE.CanvasTexture;

  // Instanced billboard layers (smoke/dust + additive fire/plasma)
  private readonly smokeMesh: THREE.InstancedMesh;
  private readonly smokeTints: THREE.InstancedBufferAttribute;
  private readonly smokeSpins: THREE.InstancedBufferAttribute;
  private readonly smokePool: BillboardParticle[] = [];
  private smokeActive = 0;

  private readonly fireMesh: THREE.InstancedMesh;
  private readonly fireTints: THREE.InstancedBufferAttribute;
  private readonly fireSpins: THREE.InstancedBufferAttribute;
  private readonly firePool: BillboardParticle[] = [];
  private fireActive = 0;

  // Instanced 3D velocity-stretched glowing embers/sparks
  private readonly emberMesh: THREE.InstancedMesh;
  private readonly emberPool: EmberParticle[] = [];
  private emberActive = 0;

  // Instanced 3D material micro-chips & wood splinters
  private readonly chipMesh: THREE.InstancedMesh;
  private readonly chipPool: ChipParticle[] = [];
  private chipActive = 0;

  // Instanced 3D glittering glass shards
  private readonly glassMesh: THREE.InstancedMesh;
  private readonly glassPool: ChipParticle[] = [];
  private glassActive = 0;

  // Instanced 3D fluttering cherry blossom petals & foliage leaves
  private readonly petalMesh: THREE.InstancedMesh;
  private readonly petalPool: PetalParticle[] = [];
  private petalActive = 0;

  // Pooled shockwave rings, dynamic point lights, muzzle flares, tracers & surface decals
  private readonly shockwaves: ShockwaveSlot[] = [];
  private readonly lights: LightSlot[] = [];
  private readonly muzzleFlares: MuzzleFlareSlot[] = [];
  private readonly tracers: TracerSlot[] = [];
  private readonly decals: DecalSlot[] = [];
  private decalCursor = 0;

  // Shared geometries & materials for clean disposal
  private readonly disposableGeometries: THREE.BufferGeometry[] = [];
  private readonly disposableMaterials: THREE.Material[] = [];

  // Reusable scratch math objects (zero per-frame allocations!)
  private readonly tmpMat = new THREE.Matrix4();
  private readonly tmpPos = new THREE.Vector3();
  private readonly tmpQuat = new THREE.Quaternion();
  private readonly tmpScale = new THREE.Vector3();
  private readonly tmpEuler = new THREE.Euler();
  private readonly tmpDir = new THREE.Vector3();
  private readonly tmpVecA = new THREE.Vector3();
  private readonly tmpColor = new THREE.Color();
  private readonly upAxis = new THREE.Vector3(0, 1, 0);
  private readonly zAxis = new THREE.Vector3(0, 0, 1);

  constructor(scene: THREE.Scene, events: EventBus) {
    this.scene = scene;
    this.events = events;
    this.root.name = 'VFXSystemRoot';
    this.scene.add(this.root);

    // 1. Generate procedural CanvasTextures
    this.smokeTex = createSmokeCloudTexture();
    this.fireTex = createFirePlasmaTexture();
    this.shockwaveTex = createShockwaveRingTexture();
    this.muzzleStarTex = createMuzzleStarTexture();
    this.petalTex = createPetalTexture();
    this.bulletHoleTex = createBulletHoleTexture();
    this.scorchTex = createScorchMarkTexture();

    // 2. Smoke & Material Dust Billboard Layer (NormalBlending)
    const smokeGeo = new THREE.PlaneGeometry(1, 1);
    const smokeTintArray = new Float32Array(MAX_SMOKE_PUFFS * 4);
    const smokeSpinArray = new Float32Array(MAX_SMOKE_PUFFS);
    this.smokeTints = new THREE.InstancedBufferAttribute(smokeTintArray, 4);
    this.smokeTints.setUsage(THREE.DynamicDrawUsage);
    this.smokeSpins = new THREE.InstancedBufferAttribute(smokeSpinArray, 1);
    this.smokeSpins.setUsage(THREE.DynamicDrawUsage);
    smokeGeo.setAttribute('aTint', this.smokeTints);
    smokeGeo.setAttribute('aSpin', this.smokeSpins);
    const smokeMat = createBillboardMaterial(this.smokeTex, false);
    this.disposableGeometries.push(smokeGeo);
    this.disposableMaterials.push(smokeMat);

    this.smokeMesh = new THREE.InstancedMesh(smokeGeo, smokeMat, MAX_SMOKE_PUFFS);
    this.smokeMesh.count = 0;
    this.smokeMesh.frustumCulled = false;
    this.smokeMesh.renderOrder = 20;
    this.root.add(this.smokeMesh);
    for (let i = 0; i < MAX_SMOKE_PUFFS; i++) {
      this.smokePool.push(this.createEmptyBillboard());
    }

    // 3. Additive Fireball, Plasma & Flash Billboard Layer
    const fireGeo = new THREE.PlaneGeometry(1, 1);
    const fireTintArray = new Float32Array(MAX_FIRE_PUFFS * 4);
    const fireSpinArray = new Float32Array(MAX_FIRE_PUFFS);
    this.fireTints = new THREE.InstancedBufferAttribute(fireTintArray, 4);
    this.fireTints.setUsage(THREE.DynamicDrawUsage);
    this.fireSpins = new THREE.InstancedBufferAttribute(fireSpinArray, 1);
    this.fireSpins.setUsage(THREE.DynamicDrawUsage);
    fireGeo.setAttribute('aTint', this.fireTints);
    fireGeo.setAttribute('aSpin', this.fireSpins);
    const fireMat = createBillboardMaterial(this.fireTex, true);
    this.disposableGeometries.push(fireGeo);
    this.disposableMaterials.push(fireMat);

    this.fireMesh = new THREE.InstancedMesh(fireGeo, fireMat, MAX_FIRE_PUFFS);
    this.fireMesh.count = 0;
    this.fireMesh.frustumCulled = false;
    this.fireMesh.renderOrder = 24;
    this.root.add(this.fireMesh);
    for (let i = 0; i < MAX_FIRE_PUFFS; i++) {
      this.firePool.push(this.createEmptyBillboard());
    }

    // 4. Velocity-Stretched Glowing Embers & Metal Sparks
    const emberGeo = new THREE.BoxGeometry(1, 1, 1);
    const emberMat = new THREE.MeshBasicMaterial({
      color: 0xffffff,
      transparent: true,
      opacity: 0.96,
      blending: THREE.AdditiveBlending,
      depthWrite: false,
    });
    this.disposableGeometries.push(emberGeo);
    this.disposableMaterials.push(emberMat);

    this.emberMesh = new THREE.InstancedMesh(emberGeo, emberMat, MAX_EMBERS);
    this.emberMesh.count = 0;
    this.emberMesh.frustumCulled = false;
    this.emberMesh.renderOrder = 25;
    this.emberMesh.setColorAt(0, this.tmpColor.setHex(0xffffff));
    this.root.add(this.emberMesh);
    for (let i = 0; i < MAX_EMBERS; i++) {
      this.emberPool.push({
        px: 0, py: 0, pz: 0,
        vx: 0, vy: 0, vz: 0,
        gravity: -14, drag: 0.6,
        age: 0, life: 1,
        length: 0.2, thickness: 0.02,
        r0: 1, g0: 0.95, b0: 0.7,
        r1: 1, g1: 0.25, b1: 0.05,
        bounce: 0.42,
      });
    }

    // 5. 3D Material Micro-Chips & Wood Splinters
    const chipGeo = createJaggedChipGeometry();
    const chipMat = new THREE.MeshStandardMaterial({
      color: 0xffffff,
      roughness: 0.85,
      metalness: 0.08,
    });
    this.disposableGeometries.push(chipGeo);
    this.disposableMaterials.push(chipMat);

    this.chipMesh = new THREE.InstancedMesh(chipGeo, chipMat, MAX_CHIPS);
    this.chipMesh.count = 0;
    this.chipMesh.frustumCulled = false;
    this.chipMesh.castShadow = false;
    this.chipMesh.receiveShadow = true;
    this.chipMesh.setColorAt(0, this.tmpColor.setHex(0xffffff));
    this.root.add(this.chipMesh);
    for (let i = 0; i < MAX_CHIPS; i++) {
      this.chipPool.push(this.createEmptyChip());
    }

    // 6. 3D Glittering Glass Shards
    const glassGeo = createGlassShardGeometry();
    const glassMat = new THREE.MeshStandardMaterial({
      color: 0xdff5ff,
      emissive: 0x3b7fa1,
      emissiveIntensity: 0.35,
      roughness: 0.08,
      metalness: 0.65,
      transparent: true,
      opacity: 0.78,
      side: THREE.DoubleSide,
    });
    this.disposableGeometries.push(glassGeo);
    this.disposableMaterials.push(glassMat);

    this.glassMesh = new THREE.InstancedMesh(glassGeo, glassMat, MAX_GLASS_SHARDS);
    this.glassMesh.count = 0;
    this.glassMesh.frustumCulled = false;
    this.glassMesh.renderOrder = 16;
    this.glassMesh.setColorAt(0, this.tmpColor.setHex(0xcbefff));
    this.root.add(this.glassMesh);
    for (let i = 0; i < MAX_GLASS_SHARDS; i++) {
      this.glassPool.push(this.createEmptyChip());
    }

    // 7. 3D Fluttering Cherry Blossom Petals & Leaves
    const petalGeo = new THREE.PlaneGeometry(0.16, 0.19);
    const petalMat = new THREE.MeshStandardMaterial({
      map: this.petalTex,
      color: 0xffffff,
      roughness: 0.65,
      metalness: 0.0,
      transparent: true,
      alphaTest: 0.2,
      side: THREE.DoubleSide,
    });
    this.disposableGeometries.push(petalGeo);
    this.disposableMaterials.push(petalMat);

    this.petalMesh = new THREE.InstancedMesh(petalGeo, petalMat, MAX_PETALS);
    this.petalMesh.count = 0;
    this.petalMesh.frustumCulled = false;
    this.petalMesh.setColorAt(0, this.tmpColor.setHex(USTC_COLORS.CHERRY_BLOSSOM));
    this.root.add(this.petalMesh);
    for (let i = 0; i < MAX_PETALS; i++) {
      this.petalPool.push({
        px: 0, py: 0, pz: 0,
        vx: 0, vy: 0, vz: 0,
        rx: 0, ry: 0, rz: 0,
        vrx: 0, vry: 0, vrz: 0,
        scale: 1,
        swayAmp: 0.6, swayFreq: 2.5, swayPhase: 0,
        age: 0, life: 4.5,
        r: 1, g: 0.78, b: 0.85,
      });
    }

    // 8. Expanding Shockwave Rings
    const shockGeo = new THREE.PlaneGeometry(2, 2);
    this.disposableGeometries.push(shockGeo);
    for (let i = 0; i < MAX_SHOCKWAVES; i++) {
      const mat = new THREE.MeshBasicMaterial({
        map: this.shockwaveTex,
        color: 0xffe4b8,
        transparent: true,
        opacity: 0,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
        side: THREE.DoubleSide,
      });
      this.disposableMaterials.push(mat);
      const mesh = new THREE.Mesh(shockGeo, mat);
      mesh.visible = false;
      mesh.renderOrder = 22;
      this.root.add(mesh);
      this.shockwaves.push({
        mesh,
        material: mat,
        active: false,
        age: 0,
        life: 0.4,
        startRadius: 0.5,
        endRadius: 10,
        peakOpacity: 0.9,
      });
    }

    // 9. Pooled Dynamic PointLights (Explosions + Muzzle Flashes)
    for (let i = 0; i < MAX_POINT_LIGHTS; i++) {
      const light = new THREE.PointLight(0xffb86c, 0, 26, 1.6);
      light.visible = false;
      this.root.add(light);
      this.lights.push({
        light,
        active: false,
        age: 0,
        life: 0.5,
        peakIntensity: 20,
        colorStart: new THREE.Color(0xfff4d4),
        colorEnd: new THREE.Color(0xff4a0a),
        flicker: 0,
      });
    }

    // 10. Layered 3D Cross-Star Muzzle Flash Pool
    const flarePlaneGeo = new THREE.PlaneGeometry(0.46, 0.24);
    flarePlaneGeo.translate(0.2, 0, 0); // Origin sits right at barrel tip
    const flareCoreGeo = new THREE.PlaneGeometry(0.24, 0.24);
    this.disposableGeometries.push(flarePlaneGeo, flareCoreGeo);

    for (let i = 0; i < MAX_MUZZLE_FLARES; i++) {
      const group = new THREE.Group();
      group.visible = false;
      const matSide = new THREE.MeshBasicMaterial({
        map: this.muzzleStarTex,
        color: 0xffdf99,
        transparent: true,
        opacity: 0.95,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
        side: THREE.DoubleSide,
      });
      const matCore = new THREE.MeshBasicMaterial({
        map: this.fireTex,
        color: 0xfff8de,
        transparent: true,
        opacity: 0.95,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
        side: THREE.DoubleSide,
      });
      this.disposableMaterials.push(matSide, matCore);

      // Three intersecting planes along +X rotated by 60° for rich 3D volumetric star from any angle
      for (let p = 0; p < 3; p++) {
        const plane = new THREE.Mesh(flarePlaneGeo, matSide);
        plane.rotation.x = (p * Math.PI) / 3;
        plane.renderOrder = 26;
        group.add(plane);
      }
      // Front-facing perpendicular core glow
      const core = new THREE.Mesh(flareCoreGeo, matCore);
      core.rotation.y = Math.PI * 0.5;
      core.position.x = 0.05;
      core.renderOrder = 27;
      group.add(core);

      this.root.add(group);
      this.muzzleFlares.push({
        group,
        materials: [matSide, matCore],
        active: false,
        age: 0,
        life: 0.055,
        baseScale: 1,
      });
    }

    // 11. Luminous Bullet Tracer Beams
    const tracerGeo = new THREE.CylinderGeometry(0.012, 0.022, 1, 6, 1, true);
    tracerGeo.rotateX(Math.PI * 0.5); // Align cylinder along +Z for easy lookAt
    this.disposableGeometries.push(tracerGeo);

    for (let i = 0; i < MAX_TRACERS; i++) {
      const mat = new THREE.MeshBasicMaterial({
        color: 0xfff0b0,
        transparent: true,
        opacity: 0,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
      });
      this.disposableMaterials.push(mat);
      const mesh = new THREE.Mesh(tracerGeo, mat);
      mesh.visible = false;
      mesh.renderOrder = 23;
      this.root.add(mesh);
      this.tracers.push({
        mesh,
        material: mat,
        active: false,
        age: 0,
        life: 0.09,
        peakOpacity: 0.92,
        length: 1,
        radius: 1,
      });
    }

    // 12. Persistent Surface Bullet-Hole & Blast-Scorch Decal Ring Buffer
    const decalGeo = new THREE.PlaneGeometry(1, 1);
    this.disposableGeometries.push(decalGeo);
    for (let i = 0; i < MAX_DECALS; i++) {
      const mat = new THREE.MeshStandardMaterial({
        map: this.bulletHoleTex,
        transparent: true,
        opacity: 0.92,
        roughness: 0.95,
        metalness: 0.0,
        depthWrite: false,
        polygonOffset: true,
        polygonOffsetFactor: -2,
        polygonOffsetUnits: -2,
      });
      this.disposableMaterials.push(mat);
      const mesh = new THREE.Mesh(decalGeo, mat);
      mesh.visible = false;
      mesh.renderOrder = 6;
      this.root.add(mesh);
      this.decals.push({ mesh, material: mat, active: false });
    }

    this.subscribeEvents();
  }

  private createEmptyBillboard(): BillboardParticle {
    return {
      px: 0, py: 0, pz: 0,
      vx: 0, vy: 0, vz: 0,
      drag: 1.5, gravity: 0,
      age: 0, life: 1,
      sizeStart: 0.5, sizeEnd: 2.0,
      spin: 0, spinSpeed: 0,
      r0: 1, g0: 1, b0: 1,
      r1: 0.3, g1: 0.3, b1: 0.3,
      alphaPeak: 0.8, fadeInFrac: 0.1,
    };
  }

  private createEmptyChip(): ChipParticle {
    return {
      px: 0, py: 0, pz: 0,
      vx: 0, vy: 0, vz: 0,
      rx: 0, ry: 0, rz: 0,
      vrx: 0, vry: 0, vrz: 0,
      sx: 1, sy: 1, sz: 1,
      gravity: -15,
      age: 0, life: 1.4,
      r: 0.7, g: 0.7, b: 0.7,
      bounce: 0.32,
    };
  }

  private subscribeEvents(): void {
    this.unsubscribers.push(
      this.events.on('vfx:explosion', ({ position, radius, intensity }) => {
        this.spawnExplosion(position, radius, intensity);
      }),
      this.events.on('vfx:debrisBreak', ({ position, halfExtents, material, count }) => {
        this.spawnDebrisBreak(position, halfExtents, material, count);
      }),
      this.events.on('vfx:glassShatter', ({ position, normal, size }) => {
        this.spawnGlassShatter(position, normal, size);
      }),
      this.events.on('vfx:treeFall', ({ position, direction, isCherryBlossom }) => {
        this.spawnTreeFall(position, direction, isCherryBlossom);
      }),
      this.events.on('vfx:bulletImpact', ({ point, normal, material, isEntity }) => {
        this.spawnBulletImpact(point, normal, material, isEntity);
      }),
      this.events.on('vfx:muzzleFlash', ({ position, direction }) => {
        this.spawnMuzzleFlash(position, direction);
      }),
      this.events.on('vfx:tracer', ({ from, to, color, isBomb }) => {
        this.spawnTracer(from, to, color, isBomb);
      })
    );
  }

  // ============================================================================
  // PUBLIC SPAWN METHODS
  // ============================================================================

  /**
   * Multi-layer cinematic demolition explosion:
   * 1. Blinding warm-white -> ember PointLight flash
   * 2. Ground & tilted heat shockwave rings
   * 3. Layered volumetric fireball (hot white-yellow core + swirling orange-red plasma)
   * 4. Dense billowing soot-black & charcoal rising smoke column (2.6–3.8s)
   * 5. 45+ bright glowing embers/sparks arcing under gravity with ground bounce
   * 6. Low-altitude radial concrete dust shock-cloud
   * 7. Flying rubble chips + persistent ground blast scorch decal
   */
  spawnExplosion(position: Vec3, radius: number, intensity: number): void {
    const scale = Math.max(0.55, Math.min(2.2, (radius / 6.5) * Math.max(0.65, intensity)));
    const { x, y, z } = position;

    // 1. Blinding flash PointLight
    this.allocLight(
      x, y + 0.6, z,
      34 * scale,
      Math.max(18, radius * 4.2),
      0.72 + scale * 0.15,
      0xfff7dc,
      0xff4a0a,
      0.22
    );

    // 2. Expanding heat shockwave rings (ground-parallel + oblique blast ring)
    this.allocShockwave(
      x, Math.max(0.08, y), z,
      0.5 * scale,
      radius * 1.95,
      0.38,
      0.95,
      0xffe9c2,
      this.upAxis
    );
    this.tmpDir.set((Math.random() - 0.5) * 0.6, 0.85, (Math.random() - 0.5) * 0.6).normalize();
    this.allocShockwave(
      x, y + 0.35, z,
      0.4 * scale,
      radius * 1.45,
      0.32,
      0.72,
      0xffaa55,
      this.tmpDir
    );

    // 3. Hot white-yellow incandescent core flash puffs
    const coreCount = Math.round(10 * Math.min(1.5, scale));
    for (let i = 0; i < coreCount; i++) {
      const a = Math.random() * Math.PI * 2;
      const elev = (Math.random() - 0.25) * Math.PI * 0.65;
      const spd = (1.5 + Math.random() * 5.2) * scale;
      this.allocBillboard(this.firePool, true, {
        px: x + (Math.random() - 0.5) * 0.7 * scale,
        py: y + Math.random() * 0.5 * scale,
        pz: z + (Math.random() - 0.5) * 0.7 * scale,
        vx: Math.cos(a) * Math.cos(elev) * spd,
        vy: Math.sin(elev) * spd + 1.8 * scale,
        vz: Math.sin(a) * Math.cos(elev) * spd,
        drag: 3.4,
        gravity: 2.2,
        life: 0.24 + Math.random() * 0.22,
        sizeStart: (1.1 + Math.random() * 0.8) * scale,
        sizeEnd: (3.6 + Math.random() * 2.2) * scale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 4.0,
        colorStart: 0xfffce0,
        colorEnd: 0xff8c24,
        alphaPeak: 0.96,
        fadeInFrac: 0.06,
      });
    }

    // 3b. Swirling orange-red volumetric fireball plasma puffs
    const plasmaCount = Math.round(18 * Math.min(1.4, scale));
    for (let i = 0; i < plasmaCount; i++) {
      const a = Math.random() * Math.PI * 2;
      const rOff = (0.3 + Math.random() * 1.1) * scale;
      const spd = (3.5 + Math.random() * 8.0) * scale;
      this.allocBillboard(this.firePool, true, {
        px: x + Math.cos(a) * rOff,
        py: y + 0.2 + Math.random() * 0.9 * scale,
        pz: z + Math.sin(a) * rOff,
        vx: Math.cos(a) * spd,
        vy: (2.2 + Math.random() * 6.5) * scale,
        vz: Math.sin(a) * spd,
        drag: 2.6,
        gravity: 3.0, // Buoyant upward flame lick
        life: 0.42 + Math.random() * 0.46,
        sizeStart: (1.2 + Math.random() * 0.9) * scale,
        sizeEnd: (4.4 + Math.random() * 2.6) * scale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 3.4,
        colorStart: 0xffa533,
        colorEnd: 0xa81d08,
        alphaPeak: 0.86,
        fadeInFrac: 0.08,
      });
    }

    // 4. Dense billowing dark-grey & soot-black volumetric smoke column (2.6–3.7s)
    const smokeCount = Math.round(28 * Math.min(1.4, scale));
    for (let i = 0; i < smokeCount; i++) {
      const a = Math.random() * Math.PI * 2;
      const rOff = Math.random() * 1.6 * scale;
      const horizSpd = (1.6 + Math.random() * 5.2) * scale;
      const isDarkSoot = i % 3 !== 0;
      this.allocBillboard(this.smokePool, false, {
        px: x + Math.cos(a) * rOff,
        py: y + 0.35 + Math.random() * 1.2 * scale,
        pz: z + Math.sin(a) * rOff,
        vx: Math.cos(a) * horizSpd,
        vy: (2.6 + Math.random() * 5.2) * scale,
        vz: Math.sin(a) * horizSpd,
        drag: 1.45,
        gravity: 1.55, // Thermal buoyancy rise
        life: 2.5 + Math.random() * 1.25,
        sizeStart: (1.4 + Math.random() * 1.1) * scale,
        sizeEnd: (5.6 + Math.random() * 3.2) * scale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 1.35,
        colorStart: isDarkSoot ? 0x3b3632 : 0x5d564e,
        colorEnd: isDarkSoot ? 0x171616 : 0x2f2d2b,
        alphaPeak: isDarkSoot ? 0.84 : 0.72,
        fadeInFrac: 0.1,
      });
    }

    // 5. Low-altitude radial concrete dust shock-cloud billowing horizontally outward
    const dustRingCount = Math.round(20 * Math.min(1.3, scale));
    const groundY = Math.max(0.25, y - 0.3);
    for (let i = 0; i < dustRingCount; i++) {
      const a = (i / dustRingCount) * Math.PI * 2 + (Math.random() - 0.5) * 0.25;
      const spd = (7.5 + Math.random() * 7.5) * scale;
      this.allocBillboard(this.smokePool, false, {
        px: x + Math.cos(a) * 0.6 * scale,
        py: groundY + Math.random() * 0.45,
        pz: z + Math.sin(a) * 0.6 * scale,
        vx: Math.cos(a) * spd,
        vy: 0.6 + Math.random() * 1.8,
        vz: Math.sin(a) * spd,
        drag: 2.35,
        gravity: 0.35,
        life: 1.65 + Math.random() * 1.15,
        sizeStart: (1.1 + Math.random() * 0.7) * scale,
        sizeEnd: (4.2 + Math.random() * 2.4) * scale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 2.2,
        colorStart: 0xd0c6b6,
        colorEnd: 0x8f887d,
        alphaPeak: 0.62,
        fadeInFrac: 0.08,
      });
    }

    // 6. 48+ bright glowing embers/sparks arcing outward with ground bounce
    const emberCount = Math.round(48 * Math.min(1.4, scale));
    for (let i = 0; i < emberCount; i++) {
      const a = Math.random() * Math.PI * 2;
      const elev = 0.08 + Math.random() * 1.25;
      const spd = (9.0 + Math.random() * 16.5) * scale;
      this.allocEmber({
        px: x + (Math.random() - 0.5) * 0.8 * scale,
        py: y + 0.2 + Math.random() * 0.8 * scale,
        pz: z + (Math.random() - 0.5) * 0.8 * scale,
        vx: Math.cos(a) * Math.cos(elev) * spd,
        vy: Math.sin(elev) * spd + 2.5,
        vz: Math.sin(a) * Math.cos(elev) * spd,
        gravity: -15.5,
        drag: 0.55,
        life: 0.85 + Math.random() * 1.25,
        length: 0.28 + Math.random() * 0.42,
        thickness: 0.022 + Math.random() * 0.024,
        colorStart: 0xfff8cf,
        colorEnd: 0xff3b08,
        bounce: 0.46,
      });
    }

    // 7. Flying dark rubble micro-chips
    const chipCount = Math.round(28 * Math.min(1.4, scale));
    for (let i = 0; i < chipCount; i++) {
      const a = Math.random() * Math.PI * 2;
      const elev = 0.12 + Math.random() * 1.15;
      const spd = (6.5 + Math.random() * 13.5) * scale;
      const col = i % 3 === 0 ? 0x9c4d3a : i % 2 === 0 ? 0x625d55 : 0x3b3835;
      this.allocChip(this.chipPool, false, {
        px: x + (Math.random() - 0.5) * 1.0 * scale,
        py: y + 0.3 + Math.random() * 0.8 * scale,
        pz: z + (Math.random() - 0.5) * 1.0 * scale,
        vx: Math.cos(a) * Math.cos(elev) * spd,
        vy: Math.sin(elev) * spd + 2.0,
        vz: Math.sin(a) * Math.cos(elev) * spd,
        scale: (0.75 + Math.random() * 1.55) * scale,
        stretch: 1.0 + Math.random() * 0.6,
        gravity: -16.5,
        life: 1.4 + Math.random() * 1.2,
        color: col,
        bounce: 0.34,
      });
    }

    // 8. Ground blast scorch decal when detonating near ground/plaza level
    if (y < 2.2) {
      this.placeDecal(
        { x, y: 0.02, z },
        { x: 0, y: 1, z: 0 },
        Math.min(7.5, radius * 0.82),
        true,
        0x1d1a18
      );
    }
  }

  /**
   * Material-aware structural destruction dust plume + flying micro-chips.
   */
  spawnDebrisBreak(
    position: Vec3,
    halfExtents: Vec3,
    material: MaterialType,
    count: number
  ): void {
    const hx = Math.max(0.25, halfExtents.x);
    const hy = Math.max(0.25, halfExtents.y);
    const hz = Math.max(0.25, halfExtents.z);
    const volScale = Math.max(0.65, Math.min(2.2, Math.cbrt(hx * hy * hz * 2.4)));

    if (material === 'glass') {
      this.spawnGlassShatter(position, { x: 0, y: 0.25, z: 1 }, Math.max(hx, hy, hz) * 1.8);
      return;
    }

    const dustHex = MATERIAL_DUST_COLORS[material] ?? 0xc4bdb0;
    const matHex = MATERIALS[material]?.color ?? dustHex;

    // Dense lingering structural dust plume
    const puffCount = Math.min(22, Math.max(10, Math.round(count * 2.2 * volScale)));
    for (let i = 0; i < puffCount; i++) {
      const ox = (Math.random() - 0.5) * 2 * hx;
      const oy = (Math.random() - 0.5) * 2 * hy;
      const oz = (Math.random() - 0.5) * 2 * hz;
      const spd = (1.2 + Math.random() * 3.8) * volScale;
      const a = Math.random() * Math.PI * 2;
      this.allocBillboard(this.smokePool, false, {
        px: position.x + ox,
        py: position.y + oy,
        pz: position.z + oz,
        vx: Math.cos(a) * spd,
        vy: 0.4 + Math.random() * 2.4 * volScale,
        vz: Math.sin(a) * spd,
        drag: 1.8,
        gravity: -0.35, // Slow dusty settle
        life: 1.55 + Math.random() * 1.35,
        sizeStart: (0.85 + Math.random() * 0.75) * volScale,
        sizeEnd: (3.1 + Math.random() * 2.1) * volScale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 1.8,
        colorStart: dustHex,
        colorEnd: 0x7a746c,
        alphaPeak: material === 'concrete' || material === 'brick' ? 0.68 : 0.52,
        fadeInFrac: 0.1,
      });
    }

    // Flying material micro-chips / wood splinters
    const chipCount = Math.min(34, Math.max(14, Math.round(count * 3.4)));
    const isWood = material === 'wood';
    for (let i = 0; i < chipCount; i++) {
      const ox = (Math.random() - 0.5) * 1.9 * hx;
      const oy = (Math.random() - 0.5) * 1.9 * hy;
      const oz = (Math.random() - 0.5) * 1.9 * hz;
      const a = Math.random() * Math.PI * 2;
      const spd = (2.8 + Math.random() * 7.2) * volScale;
      this.allocChip(this.chipPool, false, {
        px: position.x + ox,
        py: position.y + oy,
        pz: position.z + oz,
        vx: Math.cos(a) * spd,
        vy: 1.2 + Math.random() * 5.2,
        vz: Math.sin(a) * spd,
        scale: (0.65 + Math.random() * 1.25) * Math.min(1.4, volScale),
        stretch: isWood ? 2.6 + Math.random() * 1.4 : 1.0 + Math.random() * 0.5,
        gravity: -15.5,
        life: 1.15 + Math.random() * 1.0,
        color: i % 4 === 0 ? dustHex : matHex,
        bounce: isWood ? 0.42 : 0.28,
      });
    }

    // Metal structural snap throws hot sparks too
    if (material === 'metal') {
      for (let i = 0; i < 16; i++) {
        const a = Math.random() * Math.PI * 2;
        const spd = 4.0 + Math.random() * 8.5;
        this.allocEmber({
          px: position.x + (Math.random() - 0.5) * hx,
          py: position.y + (Math.random() - 0.5) * hy,
          pz: position.z + (Math.random() - 0.5) * hz,
          vx: Math.cos(a) * spd,
          vy: 1.5 + Math.random() * 5.0,
          vz: Math.sin(a) * spd,
          gravity: -14.5,
          drag: 0.7,
          life: 0.45 + Math.random() * 0.55,
          length: 0.2 + Math.random() * 0.22,
          thickness: 0.016,
          colorStart: 0xfff8cf,
          colorEnd: 0xff8c1a,
          bounce: 0.5,
        });
      }
    }
  }

  /**
   * Glittering sky-tinted triangular glass shard shatter burst.
   */
  spawnGlassShatter(position: Vec3, normal: Vec3, size: number): void {
    const scale = Math.max(0.55, Math.min(2.2, size / 1.4));
    const nx = normal.x;
    const ny = normal.y;
    const nz = normal.z;

    const shardCount = Math.min(44, Math.max(26, Math.round(30 * scale)));
    for (let i = 0; i < shardCount; i++) {
      const spreadX = (Math.random() - 0.5) * 1.4 * scale;
      const spreadY = (Math.random() - 0.5) * 1.2 * scale;
      const spreadZ = (Math.random() - 0.5) * 1.4 * scale;
      const push = (1.6 + Math.random() * 5.8) * (Math.random() < 0.75 ? 1 : -0.5);
      const col = i % 3 === 0 ? 0xe8f9ff : i % 3 === 1 ? 0xa5d8f0 : 0x7cbcd9;

      this.allocChip(this.glassPool, true, {
        px: position.x + spreadX * 0.55,
        py: position.y + spreadY * 0.55,
        pz: position.z + spreadZ * 0.55,
        vx: nx * push + (Math.random() - 0.5) * 5.4,
        vy: ny * push + 0.8 + Math.random() * 4.2,
        vz: nz * push + (Math.random() - 0.5) * 5.4,
        scale: (0.7 + Math.random() * 1.25) * Math.min(1.4, scale),
        stretch: 0.85 + Math.random() * 0.6,
        gravity: -14.8,
        life: 1.25 + Math.random() * 1.0,
        color: col,
        bounce: 0.36,
      });
    }

    // Fine shimmering pulverized glass mist
    for (let i = 0; i < 6; i++) {
      this.allocBillboard(this.smokePool, false, {
        px: position.x + (Math.random() - 0.5) * 0.9 * scale,
        py: position.y + (Math.random() - 0.5) * 0.9 * scale,
        pz: position.z + (Math.random() - 0.5) * 0.9 * scale,
        vx: nx * (1.2 + Math.random() * 2.2) + (Math.random() - 0.5) * 2.0,
        vy: 0.4 + Math.random() * 1.6,
        vz: nz * (1.2 + Math.random() * 2.2) + (Math.random() - 0.5) * 2.0,
        drag: 2.6,
        gravity: -0.6,
        life: 0.7 + Math.random() * 0.5,
        sizeStart: 0.65 * scale,
        sizeEnd: 2.2 * scale,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 2.4,
        colorStart: 0xe6f7ff,
        colorEnd: 0xb6d9ea,
        alphaPeak: 0.4,
        fadeInFrac: 0.08,
      });
    }

    // Specular glints
    for (let i = 0; i < 10; i++) {
      this.allocEmber({
        px: position.x + (Math.random() - 0.5) * 0.8 * scale,
        py: position.y + (Math.random() - 0.5) * 0.8 * scale,
        pz: position.z + (Math.random() - 0.5) * 0.8 * scale,
        vx: nx * (2.5 + Math.random() * 4.5) + (Math.random() - 0.5) * 4.5,
        vy: 0.6 + Math.random() * 3.8,
        vz: nz * (2.5 + Math.random() * 4.5) + (Math.random() - 0.5) * 4.5,
        gravity: -13.0,
        drag: 0.9,
        life: 0.35 + Math.random() * 0.4,
        length: 0.14,
        thickness: 0.018,
        colorStart: 0xffffff,
        colorEnd: 0x9bdbf5,
        bounce: 0.3,
      });
    }
  }

  /**
   * Tree trunk splinter burst + 55 fluttering cherry blossom petals or green leaves.
   */
  spawnTreeFall(position: Vec3, direction: Vec3, isCherryBlossom: boolean): void {
    const dirLen = Math.hypot(direction.x, direction.y, direction.z) || 1;
    const dx = direction.x / dirLen;
    const dz = direction.z / dirLen;

    // Bark dust & wood splinters at trunk snap
    for (let i = 0; i < 8; i++) {
      this.allocBillboard(this.smokePool, false, {
        px: position.x + (Math.random() - 0.5) * 0.6,
        py: position.y + 0.8 + Math.random() * 0.9,
        pz: position.z + (Math.random() - 0.5) * 0.6,
        vx: dx * (1.2 + Math.random() * 2.5) + (Math.random() - 0.5) * 2.2,
        vy: 0.8 + Math.random() * 2.0,
        vz: dz * (1.2 + Math.random() * 2.5) + (Math.random() - 0.5) * 2.2,
        drag: 2.0,
        gravity: -0.4,
        life: 1.2 + Math.random() * 0.9,
        sizeStart: 0.65,
        sizeEnd: 2.4,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 1.8,
        colorStart: 0x9e7a56,
        colorEnd: 0x6c553f,
        alphaPeak: 0.52,
        fadeInFrac: 0.1,
      });
    }

    for (let i = 0; i < 20; i++) {
      const a = Math.random() * Math.PI * 2;
      const spd = 2.5 + Math.random() * 6.5;
      this.allocChip(this.chipPool, false, {
        px: position.x + (Math.random() - 0.5) * 0.45,
        py: position.y + 0.7 + Math.random() * 1.1,
        pz: position.z + (Math.random() - 0.5) * 0.45,
        vx: Math.cos(a) * spd + dx * 2.0,
        vy: 1.5 + Math.random() * 5.0,
        vz: Math.sin(a) * spd + dz * 2.0,
        scale: 0.75 + Math.random() * 1.0,
        stretch: 2.8 + Math.random() * 1.5,
        gravity: -15.0,
        life: 1.1 + Math.random() * 0.9,
        color: i % 2 === 0 ? USTC_COLORS.TREE_BARK : USTC_COLORS.WOOD_DESK,
        bounce: 0.38,
      });
    }

    // 55 fluttering cherry blossom petals (USTC Cherry Blossom Avenue!) or foliage leaves
    const palette = isCherryBlossom ? CHERRY_PETAL_PALETTE : FOLIAGE_LEAF_PALETTE;
    const petalCount = 56;
    for (let i = 0; i < petalCount; i++) {
      const canopyR = Math.random() * 3.2;
      const a = Math.random() * Math.PI * 2;
      const canopyH = 2.8 + Math.random() * 4.4;
      const colHex = palette[i % palette.length];
      this.allocPetal({
        px: position.x + Math.cos(a) * canopyR + dx * (1.0 + Math.random() * 2.4),
        py: position.y + canopyH,
        pz: position.z + Math.sin(a) * canopyR + dz * (1.0 + Math.random() * 2.4),
        vx: dx * (1.2 + Math.random() * 2.8) + (Math.random() - 0.5) * 2.6,
        vy: -0.4 + Math.random() * 2.2,
        vz: dz * (1.2 + Math.random() * 2.8) + (Math.random() - 0.5) * 2.6,
        scale: isCherryBlossom ? 0.75 + Math.random() * 0.65 : 1.05 + Math.random() * 0.85,
        swayAmp: 0.75 + Math.random() * 1.25,
        swayFreq: 1.6 + Math.random() * 2.2,
        life: 4.2 + Math.random() * 2.6,
        color: colHex,
      });
    }
  }

  /**
   * Material-specific bullet impact bursts + pooled persistent bullet-hole decals.
   */
  spawnBulletImpact(
    point: Vec3,
    normal: Vec3,
    material: MaterialType,
    isEntity: boolean
  ): void {
    const nx = normal.x;
    const ny = normal.y;
    const nz = normal.z;

    if (isEntity) {
      // Tactical hit spark burst (readable crimson-amber impact flash)
      this.allocBillboard(this.firePool, true, {
        px: point.x + nx * 0.04,
        py: point.y + ny * 0.04,
        pz: point.z + nz * 0.04,
        vx: nx * 0.5,
        vy: ny * 0.5,
        vz: nz * 0.5,
        drag: 5.0,
        gravity: 0,
        life: 0.14,
        sizeStart: 0.25,
        sizeEnd: 0.68,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: 4,
        colorStart: 0xffe4c4,
        colorEnd: 0xef3b3b,
        alphaPeak: 0.9,
        fadeInFrac: 0.05,
      });
      for (let i = 0; i < 10; i++) {
        this.allocEmber({
          px: point.x,
          py: point.y,
          pz: point.z,
          vx: nx * (2.5 + Math.random() * 4.5) + (Math.random() - 0.5) * 4.2,
          vy: ny * (2.5 + Math.random() * 4.5) + 0.5 + Math.random() * 3.0,
          vz: nz * (2.5 + Math.random() * 4.5) + (Math.random() - 0.5) * 4.2,
          gravity: -12.0,
          drag: 1.5,
          life: 0.22 + Math.random() * 0.22,
          length: 0.16 + Math.random() * 0.12,
          thickness: 0.016,
          colorStart: 0xfff0cc,
          colorEnd: 0xe62e2e,
          bounce: 0.2,
        });
      }
      return;
    }

    if (material === 'glass') {
      this.spawnGlassShatter(point, normal, 0.55);
      return;
    }

    if (material === 'foliage') {
      for (let i = 0; i < 10; i++) {
        const col =
          i % 3 === 0
            ? CHERRY_PETAL_PALETTE[i % CHERRY_PETAL_PALETTE.length]
            : FOLIAGE_LEAF_PALETTE[i % FOLIAGE_LEAF_PALETTE.length];
        this.allocPetal({
          px: point.x,
          py: point.y,
          pz: point.z,
          vx: nx * (1.2 + Math.random() * 2.5) + (Math.random() - 0.5) * 2.5,
          vy: 0.4 + Math.random() * 2.0,
          vz: nz * (1.2 + Math.random() * 2.5) + (Math.random() - 0.5) * 2.5,
          scale: 0.75 + Math.random() * 0.5,
          swayAmp: 0.65,
          swayFreq: 2.4,
          life: 2.4 + Math.random() * 1.4,
          color: col,
        });
      }
      return;
    }

    if (material === 'metal') {
      // Sharp yellow-white metallic ricochet sparks + crisp flash
      this.allocBillboard(this.firePool, true, {
        px: point.x + nx * 0.03,
        py: point.y + ny * 0.03,
        pz: point.z + nz * 0.03,
        vx: 0, vy: 0, vz: 0,
        drag: 4, gravity: 0,
        life: 0.1,
        sizeStart: 0.22,
        sizeEnd: 0.6,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: 6,
        colorStart: 0xffffff,
        colorEnd: 0xffb733,
        alphaPeak: 0.95,
        fadeInFrac: 0.05,
      });
      for (let i = 0; i < 15; i++) {
        const spd = 4.5 + Math.random() * 10.0;
        this.allocEmber({
          px: point.x + nx * 0.02,
          py: point.y + ny * 0.02,
          pz: point.z + nz * 0.02,
          vx: nx * spd * 0.75 + (Math.random() - 0.5) * spd,
          vy: ny * spd * 0.75 + 0.8 + Math.random() * spd * 0.65,
          vz: nz * spd * 0.75 + (Math.random() - 0.5) * spd,
          gravity: -14.5,
          drag: 0.65,
          life: 0.28 + Math.random() * 0.42,
          length: 0.22 + Math.random() * 0.22,
          thickness: 0.015,
          colorStart: 0xfffce0,
          colorEnd: 0xff8c14,
          bounce: 0.55,
        });
      }
      this.placeDecal(point, normal, 0.13 + Math.random() * 0.05, false, 0x3b4046);
      return;
    }

    // Concrete / brick / stone / wood / ground
    const dustHex = MATERIAL_DUST_COLORS[material] ?? 0xc8c0b4;
    const matHex = MATERIALS[material]?.color ?? dustHex;
    const isWood = material === 'wood';

    // Impact dust puffs
    const puffCount = isWood ? 4 : 6;
    for (let i = 0; i < puffCount; i++) {
      const push = 0.9 + Math.random() * 2.4;
      this.allocBillboard(this.smokePool, false, {
        px: point.x + nx * 0.05,
        py: point.y + ny * 0.05,
        pz: point.z + nz * 0.05,
        vx: nx * push + (Math.random() - 0.5) * 1.4,
        vy: ny * push + 0.35 + Math.random() * 1.1,
        vz: nz * push + (Math.random() - 0.5) * 1.4,
        drag: 2.8,
        gravity: -0.3,
        life: 0.55 + Math.random() * 0.55,
        sizeStart: 0.24 + Math.random() * 0.16,
        sizeEnd: 0.95 + Math.random() * 0.65,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 3.0,
        colorStart: dustHex,
        colorEnd: 0x8a837a,
        alphaPeak: 0.58,
        fadeInFrac: 0.08,
      });
    }

    // Flying material chips or wood splinters
    const chipCount = isWood ? 9 : 8;
    for (let i = 0; i < chipCount; i++) {
      const push = 2.0 + Math.random() * 4.8;
      this.allocChip(this.chipPool, false, {
        px: point.x + nx * 0.03,
        py: point.y + ny * 0.03,
        pz: point.z + nz * 0.03,
        vx: nx * push + (Math.random() - 0.5) * 3.4,
        vy: ny * push + 0.8 + Math.random() * 2.8,
        vz: nz * push + (Math.random() - 0.5) * 3.4,
        scale: 0.38 + Math.random() * 0.45,
        stretch: isWood ? 2.5 + Math.random() * 1.2 : 1.0,
        gravity: -15.5,
        life: 0.55 + Math.random() * 0.65,
        color: i % 3 === 0 ? dustHex : matHex,
        bounce: 0.3,
      });
    }

    // Subtle hot spark on stone/concrete/brick hit
    if (!isWood) {
      for (let i = 0; i < 4; i++) {
        this.allocEmber({
          px: point.x + nx * 0.02,
          py: point.y + ny * 0.02,
          pz: point.z + nz * 0.02,
          vx: nx * (2.5 + Math.random() * 3.5) + (Math.random() - 0.5) * 3.2,
          vy: ny * (2.5 + Math.random() * 3.5) + 0.8 + Math.random() * 2.0,
          vz: nz * (2.5 + Math.random() * 3.5) + (Math.random() - 0.5) * 3.2,
          gravity: -14,
          drag: 1.0,
          life: 0.16 + Math.random() * 0.16,
          length: 0.14,
          thickness: 0.012,
          colorStart: 0xfff5d1,
          colorEnd: 0xffa638,
          bounce: 0.35,
        });
      }
    }

    // Persistent surface bullet-hole decal
    const decalTint =
      material === 'brick'
        ? 0x7b3b2c
        : isWood
          ? 0x5c3e26
          : 0x99958d;
    this.placeDecal(point, normal, 0.15 + Math.random() * 0.07, false, decalTint);
  }

  /**
   * Brief intense muzzle PointLight + layered 3D cross-star emissive muzzle flare + gunsmoke wisp.
   */
  spawnMuzzleFlash(position: Vec3, direction: Vec3): void {
    // Brief dynamic flash light
    this.allocLight(
      position.x,
      position.y,
      position.z,
      9.5,
      11.0,
      0.06,
      0xfff0c2,
      0xff9829,
      0.0
    );

    // 3D cross-star flare aligned to muzzle direction with random roll
    const slot = this.findFreeMuzzleSlot();
    slot.active = true;
    slot.age = 0;
    slot.life = 0.055;
    slot.baseScale = 0.85 + Math.random() * 0.35;

    slot.group.position.set(position.x, position.y, position.z);
    this.tmpDir.set(direction.x, direction.y, direction.z);
    if (this.tmpDir.lengthSq() < 1e-6) {
      this.tmpDir.set(0, 0, -1);
    } else {
      this.tmpDir.normalize();
    }
    // Flare planes point along local +X -> align +X to tmpDir
    this.tmpQuat.setFromUnitVectors(this.tmpVecA.set(1, 0, 0), this.tmpDir);
    slot.group.quaternion.copy(this.tmpQuat);
    slot.group.rotateX(Math.random() * Math.PI * 2);
    slot.group.scale.setScalar(slot.baseScale);
    slot.group.visible = true;
    for (const mat of slot.materials) {
      mat.opacity = 0.96;
    }

    // Subtle rising gunsmoke wisp
    for (let i = 0; i < 2; i++) {
      this.allocBillboard(this.smokePool, false, {
        px: position.x + this.tmpDir.x * 0.08,
        py: position.y + this.tmpDir.y * 0.08,
        pz: position.z + this.tmpDir.z * 0.08,
        vx: this.tmpDir.x * (0.9 + i * 0.5) + (Math.random() - 0.5) * 0.45,
        vy: this.tmpDir.y * 0.6 + 0.45 + Math.random() * 0.4,
        vz: this.tmpDir.z * (0.9 + i * 0.5) + (Math.random() - 0.5) * 0.45,
        drag: 3.2,
        gravity: 0.4,
        life: 0.42 + Math.random() * 0.28,
        sizeStart: 0.14,
        sizeEnd: 0.62,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 2.2,
        colorStart: 0xe6e4df,
        colorEnd: 0x999894,
        alphaPeak: 0.26,
        fadeInFrac: 0.12,
      });
    }
  }

  /**
   * Crisp luminous high-speed bullet tracer beam fading smoothly over ~90ms.
   */
  spawnTracer(from: Vec3, to: Vec3, color?: number, isBomb?: boolean): void {
    const dx = to.x - from.x;
    const dy = to.y - from.y;
    const dz = to.z - from.z;
    const dist = Math.hypot(dx, dy, dz);
    if (dist < 0.05) return;

    const slot = this.findFreeTracerSlot();
    slot.active = true;
    slot.age = 0;
    slot.life = isBomb ? 0.18 : 0.092;
    slot.peakOpacity = isBomb ? 0.85 : 0.9;
    slot.length = dist;
    slot.radius = isBomb ? 2.4 : 1.0;

    slot.mesh.position.set(
      (from.x + to.x) * 0.5,
      (from.y + to.y) * 0.5,
      (from.z + to.z) * 0.5
    );
    slot.mesh.lookAt(to.x, to.y, to.z);
    slot.mesh.scale.set(slot.radius, slot.radius, dist);
    slot.material.color.setHex(color ?? (isBomb ? 0xff702b : 0xfff0b3));
    slot.material.opacity = slot.peakOpacity;
    slot.mesh.visible = true;

    if (isBomb) {
      // Bomb smoke & ember trail puff
      this.allocBillboard(this.smokePool, false, {
        px: from.x,
        py: from.y,
        pz: from.z,
        vx: (Math.random() - 0.5) * 0.5,
        vy: 0.35,
        vz: (Math.random() - 0.5) * 0.5,
        drag: 2.0,
        gravity: 0.3,
        life: 0.55,
        sizeStart: 0.2,
        sizeEnd: 0.85,
        spin: Math.random() * Math.PI * 2,
        spinSpeed: (Math.random() - 0.5) * 2.0,
        colorStart: 0x5c5752,
        colorEnd: 0x2b2928,
        alphaPeak: 0.45,
        fadeInFrac: 0.1,
      });
    }
  }

  // ============================================================================
  // FRAME UPDATE & LIFECYCLE
  // ============================================================================

  update(dt: number): void {
    if (dt <= 0) return;
    const clampedDt = Math.min(dt, 0.05);

    this.updateBillboards(
      this.smokePool,
      false,
      this.smokeMesh,
      this.smokeTints,
      this.smokeSpins,
      clampedDt
    );
    this.updateBillboards(
      this.firePool,
      true,
      this.fireMesh,
      this.fireTints,
      this.fireSpins,
      clampedDt
    );
    this.updateEmbers(clampedDt);
    this.updateChips(this.chipPool, false, this.chipMesh, clampedDt);
    this.updateChips(this.glassPool, true, this.glassMesh, clampedDt);
    this.updatePetals(clampedDt);
    this.updateShockwaves(clampedDt);
    this.updateLights(clampedDt);
    this.updateMuzzleFlares(clampedDt);
    this.updateTracers(clampedDt);
  }

  reset(): void {
    this.smokeActive = 0;
    this.smokeMesh.count = 0;

    this.fireActive = 0;
    this.fireMesh.count = 0;

    this.emberActive = 0;
    this.emberMesh.count = 0;

    this.chipActive = 0;
    this.chipMesh.count = 0;

    this.glassActive = 0;
    this.glassMesh.count = 0;

    this.petalActive = 0;
    this.petalMesh.count = 0;

    for (const s of this.shockwaves) {
      s.active = false;
      s.mesh.visible = false;
    }
    for (const l of this.lights) {
      l.active = false;
      l.light.intensity = 0;
      l.light.visible = false;
    }
    for (const m of this.muzzleFlares) {
      m.active = false;
      m.group.visible = false;
    }
    for (const t of this.tracers) {
      t.active = false;
      t.mesh.visible = false;
    }
    for (const d of this.decals) {
      d.active = false;
      d.mesh.visible = false;
    }
    this.decalCursor = 0;
  }

  dispose(): void {
    for (const unsub of this.unsubscribers) {
      unsub();
    }
    this.unsubscribers.length = 0;
    this.reset();

    this.scene.remove(this.root);

    for (const geo of this.disposableGeometries) {
      geo.dispose();
    }
    for (const mat of this.disposableMaterials) {
      mat.dispose();
    }
    this.smokeTex.dispose();
    this.fireTex.dispose();
    this.shockwaveTex.dispose();
    this.muzzleStarTex.dispose();
    this.petalTex.dispose();
    this.bulletHoleTex.dispose();
    this.scorchTex.dispose();
  }

  // ============================================================================
  // POOL ALLOCATORS (Zero GC, oldest-eviction fallback)
  // ============================================================================

  private allocBillboard(
    pool: BillboardParticle[],
    isFire: boolean,
    cfg: {
      px: number; py: number; pz: number;
      vx: number; vy: number; vz: number;
      drag: number; gravity: number;
      life: number; sizeStart: number; sizeEnd: number;
      spin: number; spinSpeed: number;
      colorStart: number; colorEnd: number;
      alphaPeak: number; fadeInFrac: number;
    }
  ): void {
    const cap = pool.length;
    let idx: number;
    if (isFire) {
      if (this.fireActive < cap) {
        idx = this.fireActive++;
      } else {
        idx = this.findOldestBillboard(pool, cap);
      }
    } else {
      if (this.smokeActive < cap) {
        idx = this.smokeActive++;
      } else {
        idx = this.findOldestBillboard(pool, cap);
      }
    }

    const p = pool[idx];
    p.px = cfg.px;
    p.py = cfg.py;
    p.pz = cfg.pz;
    p.vx = cfg.vx;
    p.vy = cfg.vy;
    p.vz = cfg.vz;
    p.drag = cfg.drag;
    p.gravity = cfg.gravity;
    p.age = 0;
    p.life = Math.max(0.05, cfg.life);
    p.sizeStart = cfg.sizeStart;
    p.sizeEnd = cfg.sizeEnd;
    p.spin = cfg.spin;
    p.spinSpeed = cfg.spinSpeed;

    this.tmpColor.setHex(cfg.colorStart);
    p.r0 = this.tmpColor.r;
    p.g0 = this.tmpColor.g;
    p.b0 = this.tmpColor.b;

    this.tmpColor.setHex(cfg.colorEnd);
    p.r1 = this.tmpColor.r;
    p.g1 = this.tmpColor.g;
    p.b1 = this.tmpColor.b;

    p.alphaPeak = cfg.alphaPeak;
    p.fadeInFrac = cfg.fadeInFrac;
  }

  private findOldestBillboard(pool: BillboardParticle[], count: number): number {
    let bestIdx = 0;
    let maxRatio = -1;
    for (let i = 0; i < count; i++) {
      const r = pool[i].age / pool[i].life;
      if (r > maxRatio) {
        maxRatio = r;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  private allocEmber(cfg: {
    px: number; py: number; pz: number;
    vx: number; vy: number; vz: number;
    gravity: number; drag: number;
    life: number; length: number; thickness: number;
    colorStart: number; colorEnd: number; bounce: number;
  }): void {
    let idx: number;
    if (this.emberActive < MAX_EMBERS) {
      idx = this.emberActive++;
    } else {
      idx = 0;
      let maxR = -1;
      for (let i = 0; i < MAX_EMBERS; i++) {
        const r = this.emberPool[i].age / this.emberPool[i].life;
        if (r > maxR) {
          maxR = r;
          idx = i;
        }
      }
    }
    const e = this.emberPool[idx];
    e.px = cfg.px;
    e.py = cfg.py;
    e.pz = cfg.pz;
    e.vx = cfg.vx;
    e.vy = cfg.vy;
    e.vz = cfg.vz;
    e.gravity = cfg.gravity;
    e.drag = cfg.drag;
    e.age = 0;
    e.life = Math.max(0.06, cfg.life);
    e.length = cfg.length;
    e.thickness = cfg.thickness;

    this.tmpColor.setHex(cfg.colorStart);
    e.r0 = this.tmpColor.r;
    e.g0 = this.tmpColor.g;
    e.b0 = this.tmpColor.b;

    this.tmpColor.setHex(cfg.colorEnd);
    e.r1 = this.tmpColor.r;
    e.g1 = this.tmpColor.g;
    e.b1 = this.tmpColor.b;

    e.bounce = cfg.bounce;
  }

  private allocChip(
    pool: ChipParticle[],
    isGlass: boolean,
    cfg: {
      px: number; py: number; pz: number;
      vx: number; vy: number; vz: number;
      scale: number; stretch: number;
      gravity: number; life: number; color: number; bounce: number;
    }
  ): void {
    const cap = pool.length;
    let idx: number;
    if (isGlass) {
      if (this.glassActive < cap) {
        idx = this.glassActive++;
      } else {
        idx = this.findOldestChip(pool, cap);
      }
    } else {
      if (this.chipActive < cap) {
        idx = this.chipActive++;
      } else {
        idx = this.findOldestChip(pool, cap);
      }
    }
    const c = pool[idx];
    c.px = cfg.px;
    c.py = cfg.py;
    c.pz = cfg.pz;
    c.vx = cfg.vx;
    c.vy = cfg.vy;
    c.vz = cfg.vz;
    c.rx = Math.random() * Math.PI * 2;
    c.ry = Math.random() * Math.PI * 2;
    c.rz = Math.random() * Math.PI * 2;
    c.vrx = (Math.random() - 0.5) * 16;
    c.vry = (Math.random() - 0.5) * 16;
    c.vrz = (Math.random() - 0.5) * 16;
    c.sx = cfg.scale;
    c.sy = cfg.scale * (isGlass ? 1.0 : 0.72);
    c.sz = cfg.scale * cfg.stretch;
    c.gravity = cfg.gravity;
    c.age = 0;
    c.life = Math.max(0.2, cfg.life);
    this.tmpColor.setHex(cfg.color);
    c.r = this.tmpColor.r;
    c.g = this.tmpColor.g;
    c.b = this.tmpColor.b;
    c.bounce = cfg.bounce;
  }

  private findOldestChip(pool: ChipParticle[], count: number): number {
    let bestIdx = 0;
    let maxR = -1;
    for (let i = 0; i < count; i++) {
      const r = pool[i].age / pool[i].life;
      if (r > maxR) {
        maxR = r;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  private allocPetal(cfg: {
    px: number; py: number; pz: number;
    vx: number; vy: number; vz: number;
    scale: number; swayAmp: number; swayFreq: number;
    life: number; color: number;
  }): void {
    let idx: number;
    if (this.petalActive < MAX_PETALS) {
      idx = this.petalActive++;
    } else {
      idx = 0;
      let maxR = -1;
      for (let i = 0; i < MAX_PETALS; i++) {
        const r = this.petalPool[i].age / this.petalPool[i].life;
        if (r > maxR) {
          maxR = r;
          idx = i;
        }
      }
    }
    const p = this.petalPool[idx];
    p.px = cfg.px;
    p.py = cfg.py;
    p.pz = cfg.pz;
    p.vx = cfg.vx;
    p.vy = cfg.vy;
    p.vz = cfg.vz;
    p.rx = Math.random() * Math.PI * 2;
    p.ry = Math.random() * Math.PI * 2;
    p.rz = Math.random() * Math.PI * 2;
    p.vrx = (Math.random() - 0.5) * 4.5;
    p.vry = (Math.random() - 0.5) * 3.8;
    p.vrz = (Math.random() - 0.5) * 4.5;
    p.scale = cfg.scale;
    p.swayAmp = cfg.swayAmp;
    p.swayFreq = cfg.swayFreq;
    p.swayPhase = Math.random() * Math.PI * 2;
    p.age = 0;
    p.life = Math.max(1.0, cfg.life);
    this.tmpColor.setHex(cfg.color);
    p.r = this.tmpColor.r;
    p.g = this.tmpColor.g;
    p.b = this.tmpColor.b;
  }

  private allocShockwave(
    x: number,
    y: number,
    z: number,
    startRadius: number,
    endRadius: number,
    life: number,
    peakOpacity: number,
    colorHex: number,
    normal: THREE.Vector3
  ): void {
    let chosen = this.shockwaves[0];
    let maxRatio = -1;
    for (const s of this.shockwaves) {
      if (!s.active) {
        chosen = s;
        break;
      }
      const r = s.age / s.life;
      if (r > maxRatio) {
        maxRatio = r;
        chosen = s;
      }
    }
    chosen.active = true;
    chosen.age = 0;
    chosen.life = life;
    chosen.startRadius = startRadius;
    chosen.endRadius = endRadius;
    chosen.peakOpacity = peakOpacity;

    chosen.mesh.position.set(x, y, z);
    this.tmpQuat.setFromUnitVectors(this.zAxis, normal);
    chosen.mesh.quaternion.copy(this.tmpQuat);
    chosen.mesh.scale.setScalar(startRadius);
    chosen.material.color.setHex(colorHex);
    chosen.material.opacity = peakOpacity;
    chosen.mesh.visible = true;
  }

  private allocLight(
    x: number,
    y: number,
    z: number,
    intensity: number,
    distance: number,
    life: number,
    colorStartHex: number,
    colorEndHex: number,
    flicker: number
  ): void {
    let chosen = this.lights[0];
    let maxRatio = -1;
    for (const l of this.lights) {
      if (!l.active) {
        chosen = l;
        break;
      }
      const r = l.age / l.life;
      if (r > maxRatio) {
        maxRatio = r;
        chosen = l;
      }
    }
    chosen.active = true;
    chosen.age = 0;
    chosen.life = life;
    chosen.peakIntensity = intensity;
    chosen.colorStart.setHex(colorStartHex);
    chosen.colorEnd.setHex(colorEndHex);
    chosen.flicker = flicker;

    chosen.light.position.set(x, y, z);
    chosen.light.distance = distance;
    chosen.light.intensity = intensity;
    chosen.light.color.copy(chosen.colorStart);
    chosen.light.visible = true;
  }

  private findFreeMuzzleSlot(): MuzzleFlareSlot {
    let oldest = this.muzzleFlares[0];
    let maxAge = -1;
    for (const slot of this.muzzleFlares) {
      if (!slot.active) return slot;
      if (slot.age > maxAge) {
        maxAge = slot.age;
        oldest = slot;
      }
    }
    return oldest;
  }

  private findFreeTracerSlot(): TracerSlot {
    let oldest = this.tracers[0];
    let maxAge = -1;
    for (const slot of this.tracers) {
      if (!slot.active) return slot;
      if (slot.age > maxAge) {
        maxAge = slot.age;
        oldest = slot;
      }
    }
    return oldest;
  }

  private placeDecal(
    point: Vec3,
    normal: Vec3,
    size: number,
    isScorch: boolean,
    tintHex: number
  ): void {
    const slotIdx = this.decalCursor;
    const slot = this.decals[slotIdx];
    this.decalCursor = (this.decalCursor + 1) % MAX_DECALS;

    this.tmpDir.set(normal.x, normal.y, normal.z);
    if (this.tmpDir.lengthSq() < 1e-6) {
      this.tmpDir.set(0, 1, 0);
    } else {
      this.tmpDir.normalize();
    }

    // Offset slightly along surface normal + tiny ring-slot bias to eliminate z-fighting
    const offset = 0.016 + slotIdx * 0.00018;
    slot.mesh.position.set(
      point.x + this.tmpDir.x * offset,
      point.y + this.tmpDir.y * offset,
      point.z + this.tmpDir.z * offset
    );

    this.tmpQuat.setFromUnitVectors(this.zAxis, this.tmpDir);
    slot.mesh.quaternion.copy(this.tmpQuat);
    slot.mesh.rotateZ(Math.random() * Math.PI * 2);
    slot.mesh.scale.set(size, size, 1);

    const targetMap = isScorch ? this.scorchTex : this.bulletHoleTex;
    if (slot.material.map !== targetMap) {
      slot.material.map = targetMap;
      slot.material.needsUpdate = true;
    }
    slot.material.color.setHex(tintHex);
    slot.material.opacity = isScorch ? 0.86 : 0.92;
    slot.mesh.visible = true;
    slot.active = true;
  }

  // ============================================================================
  // UPDATE LOOPS (Zero allocations, O(1) swap-remove compaction)
  // ============================================================================

  private updateBillboards(
    pool: BillboardParticle[],
    isFire: boolean,
    mesh: THREE.InstancedMesh,
    tintAttr: THREE.InstancedBufferAttribute,
    spinAttr: THREE.InstancedBufferAttribute,
    dt: number
  ): void {
    let active = isFire ? this.fireActive : this.smokeActive;
    const tintArr = tintAttr.array as Float32Array;
    const spinArr = spinAttr.array as Float32Array;

    let i = 0;
    while (i < active) {
      const p = pool[i];
      p.age += dt;
      if (p.age >= p.life) {
        active--;
        if (i < active) {
          this.copyBillboard(p, pool[active]);
        }
        continue;
      }

      const dragFactor = Math.exp(-p.drag * dt);
      p.vx *= dragFactor;
      p.vy = p.vy * dragFactor + p.gravity * dt;
      p.vz *= dragFactor;

      p.px += p.vx * dt;
      p.py += p.vy * dt;
      p.pz += p.vz * dt;
      if (p.py < 0.12) {
        p.py = 0.12;
        if (p.vy < 0) p.vy *= -0.15;
      }
      p.spin += p.spinSpeed * dt;

      const t = p.age / p.life;
      const easeOut = 1 - (1 - t) * (1 - t);
      const size = p.sizeStart + (p.sizeEnd - p.sizeStart) * easeOut;

      let alpha: number;
      if (t < p.fadeInFrac) {
        alpha = (t / Math.max(0.001, p.fadeInFrac)) * p.alphaPeak;
      } else {
        const fadeT = (t - p.fadeInFrac) / Math.max(0.001, 1 - p.fadeInFrac);
        alpha = p.alphaPeak * (1 - fadeT) * (1 - fadeT * 0.45);
      }

      const cT = isFire ? Math.pow(t, 0.7) : t;
      const r = p.r0 + (p.r1 - p.r0) * cT;
      const g = p.g0 + (p.g1 - p.g0) * cT;
      const b = p.b0 + (p.b1 - p.b0) * cT;

      this.tmpMat.makeScale(size, size, 1);
      this.tmpMat.setPosition(p.px, p.py, p.pz);
      mesh.setMatrixAt(i, this.tmpMat);

      const base = i * 4;
      tintArr[base] = r;
      tintArr[base + 1] = g;
      tintArr[base + 2] = b;
      tintArr[base + 3] = alpha;
      spinArr[i] = p.spin;

      i++;
    }

    if (isFire) {
      this.fireActive = active;
    } else {
      this.smokeActive = active;
    }
    mesh.count = active;
    if (active > 0) {
      mesh.instanceMatrix.needsUpdate = true;
      tintAttr.needsUpdate = true;
      spinAttr.needsUpdate = true;
    }
  }

  private copyBillboard(dst: BillboardParticle, src: BillboardParticle): void {
    dst.px = src.px; dst.py = src.py; dst.pz = src.pz;
    dst.vx = src.vx; dst.vy = src.vy; dst.vz = src.vz;
    dst.drag = src.drag; dst.gravity = src.gravity;
    dst.age = src.age; dst.life = src.life;
    dst.sizeStart = src.sizeStart; dst.sizeEnd = src.sizeEnd;
    dst.spin = src.spin; dst.spinSpeed = src.spinSpeed;
    dst.r0 = src.r0; dst.g0 = src.g0; dst.b0 = src.b0;
    dst.r1 = src.r1; dst.g1 = src.g1; dst.b1 = src.b1;
    dst.alphaPeak = src.alphaPeak; dst.fadeInFrac = src.fadeInFrac;
  }

  private updateEmbers(dt: number): void {
    let active = this.emberActive;
    let i = 0;
    while (i < active) {
      const e = this.emberPool[i];
      e.age += dt;
      if (e.age >= e.life) {
        active--;
        if (i < active) {
          this.copyEmber(e, this.emberPool[active]);
        }
        continue;
      }

      const dragFactor = Math.exp(-e.drag * dt);
      e.vx *= dragFactor;
      e.vy = e.vy * dragFactor + e.gravity * dt;
      e.vz *= dragFactor;

      e.px += e.vx * dt;
      e.py += e.vy * dt;
      e.pz += e.vz * dt;

      // Realistic ground bounce with friction
      if (e.py <= 0.04) {
        e.py = 0.04;
        if (e.vy < -0.5) {
          e.vy = Math.abs(e.vy) * e.bounce;
          e.vx *= 0.72;
          e.vz *= 0.72;
        } else {
          e.vy = 0;
          e.vx *= 0.84;
          e.vz *= 0.84;
        }
      }

      const t = e.age / e.life;
      const speed = Math.hypot(e.vx, e.vy, e.vz);
      const streak = Math.max(e.thickness * 1.4, Math.min(e.length * 1.6, e.length * (0.28 + speed * 0.09))) * (1 - t * 0.4);
      const thick = e.thickness * (1 - t * 0.55);

      if (speed > 0.05) {
        this.tmpDir.set(e.vx / speed, e.vy / speed, e.vz / speed);
        this.tmpQuat.setFromUnitVectors(this.zAxis, this.tmpDir);
      } else {
        this.tmpQuat.identity();
      }
      this.tmpPos.set(e.px, e.py, e.pz);
      this.tmpScale.set(thick, thick, streak);
      this.tmpMat.compose(this.tmpPos, this.tmpQuat, this.tmpScale);
      this.emberMesh.setMatrixAt(i, this.tmpMat);

      const brightness = (1 - t * t) * (0.85 + 0.15 * Math.sin(e.age * 38 + i));
      this.tmpColor.setRGB(
        (e.r0 + (e.r1 - e.r0) * t) * brightness,
        (e.g0 + (e.g1 - e.g0) * t) * brightness,
        (e.b0 + (e.b1 - e.b0) * t) * brightness
      );
      this.emberMesh.setColorAt(i, this.tmpColor);

      i++;
    }

    this.emberActive = active;
    this.emberMesh.count = active;
    if (active > 0) {
      this.emberMesh.instanceMatrix.needsUpdate = true;
      if (this.emberMesh.instanceColor) {
        this.emberMesh.instanceColor.needsUpdate = true;
      }
    }
  }

  private copyEmber(dst: EmberParticle, src: EmberParticle): void {
    dst.px = src.px; dst.py = src.py; dst.pz = src.pz;
    dst.vx = src.vx; dst.vy = src.vy; dst.vz = src.vz;
    dst.gravity = src.gravity; dst.drag = src.drag;
    dst.age = src.age; dst.life = src.life;
    dst.length = src.length; dst.thickness = src.thickness;
    dst.r0 = src.r0; dst.g0 = src.g0; dst.b0 = src.b0;
    dst.r1 = src.r1; dst.g1 = src.g1; dst.b1 = src.b1;
    dst.bounce = src.bounce;
  }

  private updateChips(
    pool: ChipParticle[],
    isGlass: boolean,
    mesh: THREE.InstancedMesh,
    dt: number
  ): void {
    let active = isGlass ? this.glassActive : this.chipActive;
    let i = 0;
    while (i < active) {
      const c = pool[i];
      c.age += dt;
      if (c.age >= c.life) {
        active--;
        if (i < active) {
          this.copyChip(c, pool[active]);
        }
        continue;
      }

      c.vy += c.gravity * dt;
      c.px += c.vx * dt;
      c.py += c.vy * dt;
      c.pz += c.vz * dt;

      if (c.py <= 0.04) {
        c.py = 0.04;
        if (c.vy < -0.6) {
          c.vy = Math.abs(c.vy) * c.bounce;
          c.vx *= 0.65;
          c.vz *= 0.65;
          c.vrx *= 0.6;
          c.vry *= 0.6;
          c.vrz *= 0.6;
        } else {
          c.vy = 0;
          c.vx *= 0.8;
          c.vz *= 0.8;
          c.vrx *= 0.7;
          c.vry *= 0.7;
          c.vrz *= 0.7;
        }
      }

      c.rx += c.vrx * dt;
      c.ry += c.vry * dt;
      c.rz += c.vrz * dt;

      const t = c.age / c.life;
      const shrink = t > 0.72 ? Math.max(0.01, 1 - (t - 0.72) / 0.28) : 1.0;

      this.tmpPos.set(c.px, c.py, c.pz);
      this.tmpEuler.set(c.rx, c.ry, c.rz);
      this.tmpQuat.setFromEuler(this.tmpEuler);
      this.tmpScale.set(c.sx * shrink, c.sy * shrink, c.sz * shrink);
      this.tmpMat.compose(this.tmpPos, this.tmpQuat, this.tmpScale);
      mesh.setMatrixAt(i, this.tmpMat);

      // Subtle sun glint boost for rotating glass shards
      if (isGlass) {
        const glint = 0.88 + 0.32 * Math.abs(Math.sin(c.rx * 2.1 + c.ry));
        this.tmpColor.setRGB(
          Math.min(1.3, c.r * glint),
          Math.min(1.3, c.g * glint),
          Math.min(1.3, c.b * glint)
        );
      } else {
        this.tmpColor.setRGB(c.r, c.g, c.b);
      }
      mesh.setColorAt(i, this.tmpColor);

      i++;
    }

    if (isGlass) {
      this.glassActive = active;
    } else {
      this.chipActive = active;
    }
    mesh.count = active;
    if (active > 0) {
      mesh.instanceMatrix.needsUpdate = true;
      if (mesh.instanceColor) {
        mesh.instanceColor.needsUpdate = true;
      }
    }
  }

  private copyChip(dst: ChipParticle, src: ChipParticle): void {
    dst.px = src.px; dst.py = src.py; dst.pz = src.pz;
    dst.vx = src.vx; dst.vy = src.vy; dst.vz = src.vz;
    dst.rx = src.rx; dst.ry = src.ry; dst.rz = src.rz;
    dst.vrx = src.vrx; dst.vry = src.vry; dst.vrz = src.vrz;
    dst.sx = src.sx; dst.sy = src.sy; dst.sz = src.sz;
    dst.gravity = src.gravity; dst.age = src.age; dst.life = src.life;
    dst.r = src.r; dst.g = src.g; dst.b = src.b; dst.bounce = src.bounce;
  }

  private updatePetals(dt: number): void {
    let active = this.petalActive;
    let i = 0;
    while (i < active) {
      const p = this.petalPool[i];
      p.age += dt;
      if (p.age >= p.life) {
        active--;
        if (i < active) {
          this.copyPetal(p, this.petalPool[active]);
        }
        continue;
      }

      // Aerodynamic drag + gentle terminal downward drift + sinusoidal breeze sway
      const drag = Math.exp(-1.7 * dt);
      p.vx *= drag;
      p.vz *= drag;
      p.vy += (-1.35 - p.vy) * Math.min(1, 2.4 * dt);

      const phase = p.age * p.swayFreq + p.swayPhase;
      const windX = Math.sin(phase) * p.swayAmp + 0.35;
      const windZ = Math.cos(phase * 0.78) * p.swayAmp * 0.85;

      p.px += (p.vx + windX) * dt;
      p.py += p.vy * dt;
      p.pz += (p.vz + windZ) * dt;

      if (p.py <= 0.03) {
        p.py = 0.03;
        p.vy = 0;
        p.vx *= 0.6;
        p.vz *= 0.6;
        p.vrx *= 0.4;
        p.vry *= 0.4;
        p.vrz *= 0.4;
      } else {
        p.rx += (p.vrx + Math.sin(phase) * 1.4) * dt;
        p.ry += p.vry * dt;
        p.rz += (p.vrz + Math.cos(phase) * 1.6) * dt;
      }

      const t = p.age / p.life;
      const scale = p.scale * (t > 0.8 ? Math.max(0.01, 1 - (t - 0.8) / 0.2) : 1.0);

      this.tmpPos.set(p.px, p.py, p.pz);
      this.tmpEuler.set(p.rx, p.ry, p.rz);
      this.tmpQuat.setFromEuler(this.tmpEuler);
      this.tmpScale.set(scale, scale, scale);
      this.tmpMat.compose(this.tmpPos, this.tmpQuat, this.tmpScale);
      this.petalMesh.setMatrixAt(i, this.tmpMat);

      this.tmpColor.setRGB(p.r, p.g, p.b);
      this.petalMesh.setColorAt(i, this.tmpColor);

      i++;
    }

    this.petalActive = active;
    this.petalMesh.count = active;
    if (active > 0) {
      this.petalMesh.instanceMatrix.needsUpdate = true;
      if (this.petalMesh.instanceColor) {
        this.petalMesh.instanceColor.needsUpdate = true;
      }
    }
  }

  private copyPetal(dst: PetalParticle, src: PetalParticle): void {
    dst.px = src.px; dst.py = src.py; dst.pz = src.pz;
    dst.vx = src.vx; dst.vy = src.vy; dst.vz = src.vz;
    dst.rx = src.rx; dst.ry = src.ry; dst.rz = src.rz;
    dst.vrx = src.vrx; dst.vry = src.vry; dst.vrz = src.vrz;
    dst.scale = src.scale; dst.swayAmp = src.swayAmp;
    dst.swayFreq = src.swayFreq; dst.swayPhase = src.swayPhase;
    dst.age = src.age; dst.life = src.life;
    dst.r = src.r; dst.g = src.g; dst.b = src.b;
  }

  private updateShockwaves(dt: number): void {
    for (const s of this.shockwaves) {
      if (!s.active) continue;
      s.age += dt;
      if (s.age >= s.life) {
        s.active = false;
        s.mesh.visible = false;
        continue;
      }
      const t = s.age / s.life;
      const easeOut = 1 - Math.pow(1 - t, 3);
      const r = s.startRadius + (s.endRadius - s.startRadius) * easeOut;
      s.mesh.scale.setScalar(r);
      s.material.opacity = s.peakOpacity * (1 - t) * (1 - t * 0.5);
    }
  }

  private updateLights(dt: number): void {
    for (const l of this.lights) {
      if (!l.active) continue;
      l.age += dt;
      if (l.age >= l.life) {
        l.active = false;
        l.light.intensity = 0;
        l.light.visible = false;
        continue;
      }
      const t = l.age / l.life;
      const decay = Math.pow(1 - t, 2.2);
      const flick = l.flicker > 0 ? 1 + Math.sin(l.age * 46) * l.flicker * (1 - t) : 1;
      l.light.intensity = l.peakIntensity * decay * flick;
      l.light.color.copy(l.colorStart).lerp(l.colorEnd, Math.min(1, t * 1.45));
    }
  }

  private updateMuzzleFlares(dt: number): void {
    for (const m of this.muzzleFlares) {
      if (!m.active) continue;
      m.age += dt;
      if (m.age >= m.life) {
        m.active = false;
        m.group.visible = false;
        continue;
      }
      const t = m.age / m.life;
      const s = m.baseScale * (1.05 - t * 0.45);
      m.group.scale.setScalar(s);
      const op = Math.max(0, 1 - t * t);
      for (const mat of m.materials) {
        mat.opacity = op;
      }
    }
  }

  private updateTracers(dt: number): void {
    for (const tr of this.tracers) {
      if (!tr.active) continue;
      tr.age += dt;
      if (tr.age >= tr.life) {
        tr.active = false;
        tr.mesh.visible = false;
        continue;
      }
      const t = tr.age / tr.life;
      const fade = 1 - t;
      tr.material.opacity = tr.peakOpacity * fade * fade;
      const widthScale = tr.radius * (0.45 + 0.55 * fade);
      tr.mesh.scale.set(widthScale, widthScale, tr.length);
    }
  }
}
