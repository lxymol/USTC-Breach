import * as THREE from 'three';
import {
  COLLISION_PRESETS,
  DEBRIS_CONFIG,
  MATERIALS,
  USTC_COLORS,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type { TextureFactory } from '../core/TextureFactory';
import type {
  DamageableEntity,
  DebrisBody,
  DebrisImpactEvent,
  DestructiblePiece,
  IDestructionSystem,
  MaterialType,
  Quat,
  Vec3,
} from '../core/types';

export type EntityLookupFn = (entityId: string) => DamageableEntity | undefined;

interface PendingCollapse {
  pieceId: string;
  triggerAt: number;
  attackerId: string | null;
  attackerName: string;
  origin: Vec3;
}

interface ManagedDebris extends DebrisBody {
  baseScale: THREE.Vector3;
  fadingOut: boolean;
  fadeStartTime: number;
  external: boolean;
}

const DEBRIS_FADE_DURATION = 0.55;
const CHUNK_VARIANT_COUNT = 12;
const GLASS_VARIANT_COUNT = 4;
const WOOD_VARIANT_COUNT = 4;

/**
 * Deterministic PRNG (Mulberry32) for consistent jagged chunk geometries.
 */
function createSeededRng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * Builds an irregular jagged 3D polyhedron from a subdivided box while keeping
 * coincident seam vertices welded (zero cracks) and assigning exterior vs fracture
 * interior material groups (group 0 = exterior facade, group 1 = rough rubble interior).
 */
function createJaggedChunkGeometry(seed: number): THREE.BufferGeometry {
  const rng = createSeededRng(seed);
  const geo = new THREE.BoxGeometry(1, 1, 1, 2, 2, 2);
  const pos = geo.attributes.position as THREE.BufferAttribute;

  // Pick asymmetric corner shear & taper factors per variant
  const shearX = (rng() - 0.5) * 0.28;
  const shearZ = (rng() - 0.5) * 0.28;
  const topTaper = 0.78 + rng() * 0.34;
  const cornerClipAxisX = rng() > 0.5 ? 1 : -1;
  const cornerClipAxisY = rng() > 0.5 ? 1 : -1;
  const cornerClipAxisZ = rng() > 0.5 ? 1 : -1;

  // Map quantized original coordinates -> consistent displaced coordinates so shared edges stay welded
  const displacedMap = new Map<string, [number, number, number]>();

  for (let i = 0; i < pos.count; i++) {
    const ox = pos.getX(i);
    const oy = pos.getY(i);
    const oz = pos.getZ(i);
    const key = `${Math.round(ox * 100)},${Math.round(oy * 100)},${Math.round(oz * 100)}`;

    let target = displacedMap.get(key);
    if (!target) {
      let x = ox;
      let y = oy;
      let z = oz;

      // Apply subtle asymmetric taper & shear
      if (oy > 0.1) {
        x *= topTaper;
        z *= topTaper;
      }
      x += oy * shearX;
      z += oy * shearZ;

      // Chip one major corner diagonally for authentic fractured masonry silhouette
      if (
        ox * cornerClipAxisX > 0.35 &&
        oy * cornerClipAxisY > 0.35 &&
        oz * cornerClipAxisZ > 0.35
      ) {
        x *= 0.62;
        y *= 0.65;
        z *= 0.64;
      }

      // Deterministic jagged fracture displacement on edges & mid-face vertices
      const edgeNoise = 0.16;
      const dx = (rng() - 0.5) * 2 * edgeNoise;
      const dy = (rng() - 0.5) * 2 * edgeNoise;
      const dz = (rng() - 0.5) * 2 * edgeNoise;

      x = Math.max(-0.56, Math.min(0.56, x + dx));
      y = Math.max(-0.56, Math.min(0.56, y + dy));
      z = Math.max(-0.56, Math.min(0.56, z + dz));

      target = [x, y, z];
      displacedMap.set(key, target);
    }

    pos.setXYZ(i, target[0], target[1], target[2]);
  }

  // Re-map BoxGeometry's 6 face groups:
  // Front (+Z = 4) and Back (-Z = 5) remain exterior facade (group 0);
  // Fractured sides (+X=0, -X=1, +Y=2, -Y=3) get rough fractured rubble interior (group 1).
  for (const grp of geo.groups) {
    grp.materialIndex = grp.materialIndex === 4 || grp.materialIndex === 5 ? 0 : 1;
  }

  pos.needsUpdate = true;
  geo.computeVertexNormals();
  return geo;
}

/**
 * Builds a sharp jagged triangular/polygonal glass shard prism.
 */
function createGlassShardGeometry(seed: number): THREE.BufferGeometry {
  const rng = createSeededRng(seed);
  const shape = new THREE.Shape();
  const points = 3 + (seed % 2);
  const baseAngle = rng() * Math.PI * 2;
  for (let i = 0; i < points; i++) {
    const ang = baseAngle + (i / points) * Math.PI * 2 + (rng() - 0.5) * 0.45;
    const rad = 0.32 + rng() * 0.32;
    const px = Math.cos(ang) * rad;
    const py = Math.sin(ang) * rad;
    if (i === 0) shape.moveTo(px, py);
    else shape.lineTo(px, py);
  }
  shape.closePath();

  const geo = new THREE.ExtrudeGeometry(shape, {
    depth: 0.08,
    bevelEnabled: false,
  });
  geo.center();
  geo.computeVertexNormals();
  return geo;
}

/**
 * Builds an irregular splintered wood plank chunk.
 */
function createWoodSplinterGeometry(seed: number): THREE.BufferGeometry {
  const rng = createSeededRng(seed);
  const geo = new THREE.BoxGeometry(1, 0.45, 0.35, 3, 1, 1);
  const pos = geo.attributes.position as THREE.BufferAttribute;
  const displacedMap = new Map<string, [number, number, number]>();

  for (let i = 0; i < pos.count; i++) {
    const ox = pos.getX(i);
    const oy = pos.getY(i);
    const oz = pos.getZ(i);
    const key = `${Math.round(ox * 100)},${Math.round(oy * 100)},${Math.round(oz * 100)}`;

    let target = displacedMap.get(key);
    if (!target) {
      let x = ox;
      let y = oy;
      let z = oz;
      if (Math.abs(ox) > 0.4) {
        // Jagged splintered ends
        x += (rng() - 0.5) * 0.24;
        y *= 0.65 + rng() * 0.45;
      } else {
        y += (rng() - 0.5) * 0.08;
        z += (rng() - 0.5) * 0.08;
      }
      target = [x, y, z];
      displacedMap.set(key, target);
    }
    pos.setXYZ(i, target[0], target[1], target[2]);
  }

  pos.needsUpdate = true;
  geo.computeVertexNormals();
  return geo;
}

/**
 * Structural destruction manager for USTC East Campus.
 * Handles destructible architectural pieces, load-bearing cascade collapses,
 * staged fracture textures, jagged Rapier3D dynamic rubble chunks, and
 * kinetic falling-debris entity crush damage with attacker kill attribution.
 */
export class DestructionSystem implements IDestructionSystem {
  private readonly pieces = new Map<string, DestructiblePiece>();
  private readonly reverseDependents = new Map<string, Set<string>>();
  private readonly pendingCollapses: PendingCollapse[] = [];
  private readonly pendingSet = new Set<string>();

  private readonly activeDebris: ManagedDebris[] = [];
  private readonly debrisByCollider = new Map<number, ManagedDebris>();
  private readonly debrisGroup = new THREE.Group();

  private readonly chunkGeometries: THREE.BufferGeometry[] = [];
  private readonly glassGeometries: THREE.BufferGeometry[] = [];
  private readonly woodGeometries: THREE.BufferGeometry[] = [];

  private readonly crackedMaterialCache = new Map<string, THREE.MeshStandardMaterial>();
  private readonly debrisMaterialCache = new Map<MaterialType, THREE.Material | THREE.Material[]>();

  private entityLookup: EntityLookupFn | null = null;
  private unsubscribeDebris: (() => void) | null = null;

  private elapsedTime = 0;
  private destroyedCount = 0;
  private debrisIdCounter = 0;

  // Reusable math temporaries to avoid per-frame allocations
  private readonly tmpQuat = new THREE.Quaternion();
  private readonly tmpEuler = new THREE.Euler();

  constructor(
    private readonly physics: PhysicsWorld,
    private readonly events: EventBus,
    private readonly textures: TextureFactory,
    private readonly worldGroup: THREE.Group,
    entityLookup?: EntityLookupFn
  ) {
    this.entityLookup = entityLookup ?? null;
    this.debrisGroup.name = 'DynamicDebrisGroup';
    this.worldGroup.add(this.debrisGroup);

    this.initGeometryPools();
    this.initDebrisMaterials();

    this.unsubscribeDebris = this.physics.onDebrisEntityCollision((event) => {
      this.handleDebrisImpact(event);
    });
  }

  setEntityLookup(fn: EntityLookupFn): void {
    this.entityLookup = fn;
  }

  private initGeometryPools(): void {
    for (let i = 0; i < CHUNK_VARIANT_COUNT; i++) {
      this.chunkGeometries.push(createJaggedChunkGeometry(5101 + i * 317));
    }
    for (let i = 0; i < GLASS_VARIANT_COUNT; i++) {
      this.glassGeometries.push(createGlassShardGeometry(7207 + i * 193));
    }
    for (let i = 0; i < WOOD_VARIANT_COUNT; i++) {
      this.woodGeometries.push(createWoodSplinterGeometry(9311 + i * 251));
    }
  }

  private initDebrisMaterials(): void {
    const rubbleMat = this.textures.createMaterial('concrete', {
      textureKey: 'rubble',
      repeatX: 1,
      repeatY: 1,
      bumpScale: 0.06,
    });

    const brickExterior = this.textures.createMaterial('brick', {
      textureKey: 'brick_cracked_2',
      repeatX: 1,
      repeatY: 1,
    });
    const concreteExterior = this.textures.createMaterial('concrete', {
      textureKey: 'concrete_cracked_2',
      repeatX: 1,
      repeatY: 1,
    });
    const stoneExterior = this.textures.createMaterial('stone', {
      textureKey: 'granite_plaza',
      repeatX: 1,
      repeatY: 1,
      tint: 0xd8d3c9,
    });
    const woodMat = this.textures.createMaterial('wood', {
      textureKey: 'wood',
      repeatX: 1,
      repeatY: 1,
    });
    const metalMat = this.textures.createMaterial('metal', {
      textureKey: 'metal',
      repeatX: 1,
      repeatY: 1,
    });
    const glassMat = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.WINDOW_GLASS,
      roughness: 0.1,
      metalness: 0.2,
      transparent: true,
      opacity: 0.58,
      side: THREE.DoubleSide,
    });
    const foliageMat = this.textures.createMaterial('foliage', {
      textureKey: 'foliage',
    });

    this.debrisMaterialCache.set('brick', [brickExterior, rubbleMat]);
    this.debrisMaterialCache.set('concrete', [concreteExterior, rubbleMat]);
    this.debrisMaterialCache.set('stone', [stoneExterior, rubbleMat]);
    this.debrisMaterialCache.set('wood', woodMat);
    this.debrisMaterialCache.set('metal', metalMat);
    this.debrisMaterialCache.set('glass', glassMat);
    this.debrisMaterialCache.set('foliage', foliageMat);
    this.debrisMaterialCache.set('ground', rubbleMat);
  }

  // ==========================================================================
  // PIECE REGISTRATION & STRUCTURAL SUPPORT GRAPH
  // ==========================================================================

  registerPiece(piece: DestructiblePiece): void {
    piece.damageStage = piece.damageStage ?? 0;
    this.pieces.set(piece.id, piece);

    // Register forward links (piece -> dependent)
    for (const depId of piece.supportIds) {
      let set = this.reverseDependents.get(piece.id);
      if (!set) {
        set = new Set();
        this.reverseDependents.set(piece.id, set);
      }
      set.add(depId);

      const dep = this.pieces.get(depId);
      if (dep && !dep.supportedByIds.includes(piece.id)) {
        dep.supportedByIds.push(piece.id);
      }
    }

    // Register reverse links (supporter -> piece)
    for (const supId of piece.supportedByIds) {
      let set = this.reverseDependents.get(supId);
      if (!set) {
        set = new Set();
        this.reverseDependents.set(supId, set);
      }
      set.add(piece.id);

      const sup = this.pieces.get(supId);
      if (sup && !sup.supportIds.includes(piece.id)) {
        sup.supportIds.push(piece.id);
      }
    }
  }

  /**
   * Allows external world systems (such as falling trees in TreeSystem) to
   * register dynamic debris bodies for unified crush-damage attribution and counts.
   */
  registerExternalDebris(debris: DebrisBody): void {
    const managed: ManagedDebris = {
      ...debris,
      baseScale: debris.mesh.scale.clone(),
      fadingOut: false,
      fadeStartTime: 0,
      external: true,
    };
    this.activeDebris.push(managed);
    this.debrisByCollider.set(debris.collider.handle, managed);
  }

  getPiece(pieceId: string): DestructiblePiece | undefined {
    return this.pieces.get(pieceId);
  }

  getActiveDebrisCount(): number {
    return this.activeDebris.length;
  }

  getDestroyedPieceCount(): number {
    return this.destroyedCount;
  }

  getTotalPieceCount(): number {
    return this.pieces.size;
  }

  // ==========================================================================
  // DAMAGE, VISUAL CRACK STAGES & STRUCTURAL CASCADE COLLAPSE
  // ==========================================================================

  damagePiece(
    pieceId: string,
    amount: number,
    hitPoint: Vec3,
    attackerId: string | null = null,
    attackerName = '未知战士',
    impulse?: Vec3
  ): boolean {
    const piece = this.pieces.get(pieceId);
    if (!piece || piece.destroyed || amount <= 0) return false;

    const matCfg = MATERIALS[piece.material];
    if (!matCfg.destructible) return false;

    piece.hp = Math.max(0, piece.hp - amount);

    if (piece.hp <= 0) {
      this.destroyPiece(piece, hitPoint, attackerId, attackerName, impulse);
      return true;
    }

    // Apply visual fracture stages at <= 65% HP and <= 30% HP
    const ratio = piece.hp / Math.max(1, piece.maxHp);
    const targetStage: 0 | 1 | 2 = ratio <= 0.3 ? 2 : ratio <= 0.65 ? 1 : 0;

    if (targetStage !== 0 && targetStage > (piece.damageStage ?? 0)) {
      piece.damageStage = targetStage;
      this.applyDamageStageVisuals(piece, targetStage);

      // Subtle spall puff when cracking deeper
      this.events.emit('vfx:debrisBreak', {
        position: hitPoint,
        halfExtents: {
          x: Math.min(0.45, piece.halfExtents.x),
          y: Math.min(0.45, piece.halfExtents.y),
          z: Math.min(0.45, piece.halfExtents.z),
        },
        material: piece.material,
        count: targetStage === 2 ? 4 : 2,
      });
    }

    return false;
  }

  damageInRadius(
    center: Vec3,
    radius: number,
    maxDamage: number,
    attackerId: string | null = null,
    attackerName = '爆破手',
    impulseMagnitude = 420
  ): number {
    if (radius <= 0 || maxDamage <= 0) return 0;

    let brokenCount = 0;
    const glassRadius = radius * 1.48;

    // Collect candidates first so cascade mutations don't interfere mid-pass
    const candidates: Array<{ piece: DestructiblePiece; dist: number; effectiveRadius: number }> = [];

    for (const piece of this.pieces.values()) {
      if (piece.destroyed) continue;
      const effectiveRadius = piece.material === 'glass' ? glassRadius : radius;
      const dist = this.distanceToPieceAABB(center, piece);
      if (dist <= effectiveRadius) {
        candidates.push({ piece, dist, effectiveRadius });
      }
    }

    // Apply blast damage closest-first
    candidates.sort((a, b) => a.dist - b.dist);

    for (const { piece, dist, effectiveRadius } of candidates) {
      if (piece.destroyed) continue;

      const falloff = Math.max(0, 1 - dist / effectiveRadius);
      // Core blast deals massive structural damage; outer edge falls off quadratically
      let dmg = maxDamage * (0.2 + 0.8 * falloff * falloff);
      if (piece.material === 'glass') {
        dmg *= 3.2;
      }

      const dx = piece.worldCenter.x - center.x;
      const dy = piece.worldCenter.y - center.y;
      const dz = piece.worldCenter.z - center.z;
      const len = Math.hypot(dx, dy, dz) || 1;

      const push = (impulseMagnitude * (0.35 + 0.65 * falloff)) / 48;
      const impulse: Vec3 = {
        x: (dx / len) * push,
        y: Math.max(1.2, (dy / len) * push + 2.4 * falloff),
        z: (dz / len) * push,
      };

      const broken = this.damagePiece(piece.id, dmg, center, attackerId, attackerName, impulse);
      if (broken) brokenCount++;
    }

    // Also blast any already-existing dynamic rubble chunks inside the shockwave
    this.physics.applyRadialExplosionImpulse(center, radius * 1.2, impulseMagnitude);

    return brokenCount;
  }

  private distanceToPieceAABB(point: Vec3, piece: DestructiblePiece): number {
    const cx = piece.worldCenter.x;
    const cy = piece.worldCenter.y;
    const cz = piece.worldCenter.z;
    const hx = piece.halfExtents.x;
    const hy = piece.halfExtents.y;
    const hz = piece.halfExtents.z;

    const dx = Math.max(cx - hx - point.x, 0, point.x - (cx + hx));
    const dy = Math.max(cy - hy - point.y, 0, point.y - (cy + hy));
    const dz = Math.max(cz - hz - point.z, 0, point.z - (cz + hz));
    return Math.hypot(dx, dy, dz);
  }

  private applyDamageStageVisuals(piece: DestructiblePiece, stage: 1 | 2): void {
    const mat = piece.material;

    if (mat === 'glass') {
      const cacheKey = `glass:${stage}`;
      let cracked = this.crackedMaterialCache.get(cacheKey);
      if (!cracked) {
        cracked = new THREE.MeshStandardMaterial({
          color: stage === 2 ? 0xd9eef7 : 0xaad2e5,
          roughness: stage === 2 ? 0.42 : 0.25,
          metalness: 0.12,
          transparent: true,
          opacity: stage === 2 ? 0.72 : 0.56,
        });
        this.crackedMaterialCache.set(cacheKey, cracked);
      }
      piece.mesh.material = cracked;
      return;
    }

    const repX = Math.max(1, Math.round(Math.max(piece.halfExtents.x, piece.halfExtents.z) * 1.1));
    const repY = Math.max(1, Math.round(piece.halfExtents.y * 1.1));
    const cacheKey = `${mat}:${stage}:${repX}x${repY}`;

    let cracked = this.crackedMaterialCache.get(cacheKey);
    if (!cracked) {
      const tint =
        mat === 'brick' || mat === 'concrete'
          ? stage === 2
            ? 0xb5aba0
            : 0xded8cf
          : stage === 2
            ? 0x8f877e
            : 0xc4bdb4;

      cracked = this.textures.createMaterial(mat, {
        damageStage: stage,
        repeatX: repX,
        repeatY: repY,
        tint,
        bumpScale: stage === 2 ? 0.08 : 0.055,
      });
      this.crackedMaterialCache.set(cacheKey, cracked);
    }

    piece.mesh.material = cracked;
  }

  private destroyPiece(
    piece: DestructiblePiece,
    hitPoint: Vec3,
    attackerId: string | null,
    attackerName: string,
    impulse?: Vec3
  ): void {
    if (piece.destroyed) return;
    piece.destroyed = true;
    piece.hp = 0;
    this.destroyedCount++;

    // Remove static collider & hide visual mesh immediately
    this.physics.removeCollider(piece.colliderHandle, true);
    if (piece.bodyHandle !== null) {
      this.physics.removeBody(piece.bodyHandle);
    }
    piece.mesh.visible = false;

    const matCfg = MATERIALS[piece.material];
    const volume =
      piece.halfExtents.x * 2 * (piece.halfExtents.y * 2) * (piece.halfExtents.z * 2);

    // Determine realistic debris chunk count scaled by piece size & material
    const baseCount = matCfg.debrisCount;
    const sizeBoost = volume > 3.5 ? 2 : volume > 1.2 ? 1 : 0;
    const chunkCount = Math.max(2, Math.min(8, baseCount + sizeBoost));

    // Spawn fractured dynamic 3D chunks
    this.spawnDebrisBurst(
      piece.worldCenter,
      piece.halfExtents,
      piece.material,
      chunkCount,
      attackerId,
      attackerName,
      impulse ?? this.computeOutwardImpulse(hitPoint, piece.worldCenter, piece.material)
    );

    // Emit VFX & Audio events
    if (piece.material === 'glass') {
      const nx = piece.halfExtents.x < piece.halfExtents.z ? 1 : 0;
      const nz = nx === 0 ? 1 : 0;
      this.events.emit('vfx:glassShatter', {
        position: piece.worldCenter,
        normal: { x: nx, y: 0, z: nz },
        size: Math.max(piece.halfExtents.x, piece.halfExtents.y, piece.halfExtents.z) * 2,
      });
    } else {
      this.events.emit('vfx:debrisBreak', {
        position: piece.worldCenter,
        halfExtents: piece.halfExtents,
        material: piece.material,
        count: chunkCount,
      });
    }

    this.events.emit('audio:impact', {
      material: piece.material,
      position: piece.worldCenter,
      intensity: piece.isLoadBearing ? 1.0 : 0.72,
    });

    if (piece.isLoadBearing || volume > 2.2) {
      this.events.emit('vfx:screenShake', {
        intensity: piece.isLoadBearing ? 0.16 : 0.08,
        duration: piece.isLoadBearing ? 0.28 : 0.16,
      });
    }

    this.events.emit('world:pieceDestroyed', {
      pieceId: piece.id,
      buildingId: piece.buildingId,
      position: piece.worldCenter,
      material: piece.material,
      attackerId,
      isLoadBearing: piece.isLoadBearing,
    });

    // Propagate structural collapse to unsupported upper/dependent pieces
    this.scheduleStructuralCascade(piece, attackerId, attackerName);
  }

  private computeOutwardImpulse(hitPoint: Vec3, center: Vec3, material: MaterialType): Vec3 {
    const dx = center.x - hitPoint.x;
    const dy = center.y - hitPoint.y;
    const dz = center.z - hitPoint.z;
    const len = Math.hypot(dx, dy, dz);

    if (len < 0.05) {
      return {
        x: (Math.random() - 0.5) * 3.5,
        y: material === 'glass' ? 1.0 : 1.8,
        z: (Math.random() - 0.5) * 3.5,
      };
    }

    const speed = material === 'glass' ? 3.8 : 4.6;
    return {
      x: (dx / len) * speed,
      y: Math.max(0.8, (dy / len) * speed + 1.2),
      z: (dz / len) * speed,
    };
  }

  private scheduleStructuralCascade(
    brokenPiece: DestructiblePiece,
    attackerId: string | null,
    attackerName: string
  ): void {
    const dependentIds = new Set<string>(brokenPiece.supportIds);
    const reverse = this.reverseDependents.get(brokenPiece.id);
    if (reverse) {
      for (const id of reverse) dependentIds.add(id);
    }

    for (const depId of dependentIds) {
      if (this.pendingSet.has(depId)) continue;
      const dep = this.pieces.get(depId);
      if (!dep || dep.destroyed) continue;

      // Check whether any surviving support remains for `dep`
      let hasSurvivingSupport = false;
      for (const supId of dep.supportedByIds) {
        const sup = this.pieces.get(supId);
        if (sup && !sup.destroyed) {
          hasSurvivingSupport = true;
          break;
        }
      }

      // If all supports are gone (or this piece was its sole load-bearing pillar), schedule collapse!
      if (!hasSurvivingSupport) {
        // Weighty cinematic stagger: 80–220ms delay, slightly longer for higher pieces
        const heightDelta = Math.max(0, dep.worldCenter.y - brokenPiece.worldCenter.y);
        const delay = 0.08 + Math.min(0.08, heightDelta * 0.015) + Math.random() * 0.08;
        this.pendingSet.add(depId);
        this.pendingCollapses.push({
          pieceId: depId,
          triggerAt: this.elapsedTime + Math.min(0.22, delay),
          attackerId,
          attackerName,
          origin: brokenPiece.worldCenter,
        });
      }
    }
  }

  // ==========================================================================
  // IRREGULAR JAGGED 3D DEBRIS CHUNK SPAWNING & BUDGET MANAGEMENT
  // ==========================================================================

  spawnDebrisBurst(
    center: Vec3,
    halfExtents: Vec3,
    material: MaterialType,
    count: number,
    attackerId: string | null = null,
    attackerName = '建筑坍塌',
    impulse?: Vec3
  ): void {
    const matCfg = MATERIALS[material];
    const totalW = Math.max(0.25, halfExtents.x * 2);
    const totalH = Math.max(0.25, halfExtents.y * 2);
    const totalD = Math.max(0.25, halfExtents.z * 2);

    // Choose grid subdivision along the two largest dimensions of the fractured piece
    const dims: Array<{ axis: 'x' | 'y' | 'z'; size: number }> = [
      { axis: 'x', size: totalW },
      { axis: 'y', size: totalH },
      { axis: 'z', size: totalD },
    ];
    dims.sort((a, b) => b.size - a.size);

    const cols = Math.max(1, Math.min(4, Math.ceil(Math.sqrt(count))));
    const rows = Math.max(1, Math.ceil(count / cols));

    const matInstance =
      this.debrisMaterialCache.get(material) ?? this.debrisMaterialCache.get('concrete')!;

    let spawned = 0;

    for (let r = 0; r < rows && spawned < count; r++) {
      for (let c = 0; c < cols && spawned < count; c++) {
        spawned++;

        // Normalized grid cell center in [-0.5, +0.5] along primary & secondary axes
        const u = (c + 0.5) / cols - 0.5 + (Math.random() - 0.5) * (0.28 / cols);
        const v = (r + 0.5) / rows - 0.5 + (Math.random() - 0.5) * (0.28 / rows);

        // Compute irregular chunk dimensions clamped to realistic physical rubble sizes
        const sizeScale = 0.68 + Math.random() * 0.28;
        let sx = totalW;
        let sy = totalH;
        let sz = totalD;

        const setAxisSize = (axis: 'x' | 'y' | 'z', val: number) => {
          if (axis === 'x') sx = val;
          else if (axis === 'y') sy = val;
          else sz = val;
        };

        setAxisSize(dims[0].axis, (dims[0].size / cols) * sizeScale);
        setAxisSize(dims[1].axis, (dims[1].size / rows) * sizeScale);
        setAxisSize(dims[2].axis, dims[2].size * (0.85 + Math.random() * 0.15));

        if (material === 'glass') {
          sx = Math.min(0.65, Math.max(0.22, sx));
          sy = Math.min(0.65, Math.max(0.22, sy));
          sz = Math.min(0.12, Math.max(0.05, sz));
        } else {
          sx = Math.min(1.15, Math.max(0.24, sx));
          sy = Math.min(1.05, Math.max(0.22, sy));
          sz = Math.min(1.15, Math.max(0.22, sz));
        }

        // World spawn position inside the fractured piece's original footprint
        const offset: Vec3 = { x: 0, y: 0, z: 0 };
        const addAxisOffset = (axis: 'x' | 'y' | 'z', val: number) => {
          if (axis === 'x') offset.x = val;
          else if (axis === 'y') offset.y = val;
          else offset.z = val;
        };
        addAxisOffset(dims[0].axis, u * dims[0].size * 0.86);
        addAxisOffset(dims[1].axis, v * dims[1].size * 0.86);
        addAxisOffset(dims[2].axis, (Math.random() - 0.5) * dims[2].size * 0.25);

        const spawnPos: Vec3 = {
          x: center.x + offset.x,
          y: Math.max(0.25, center.y + offset.y),
          z: center.z + offset.z,
        };

        // Derive realistic physical mass from volume * density
        const chunkVol = sx * sy * sz;
        let mass = chunkVol * matCfg.density;
        if (matCfg.crushesEntities) {
          // Architectural rubble chunks: 40kg – 450kg (wood props: 20kg – 140kg)
          if (material === 'wood') {
            mass = Math.max(20, Math.min(140, mass));
          } else {
            mass = Math.max(40, Math.min(450, mass));
          }
        } else {
          mass = Math.max(1.5, Math.min(12, mass));
        }

        // Initial outward + tumble velocity
        const radialLen = Math.hypot(offset.x, offset.y, offset.z) || 1;
        const spreadVel = material === 'glass' ? 2.4 : 1.9;
        const baseVx = (impulse?.x ?? 0) * (0.7 + Math.random() * 0.6);
        const baseVy = (impulse?.y ?? 1.2) * (0.65 + Math.random() * 0.7);
        const baseVz = (impulse?.z ?? 0) * (0.7 + Math.random() * 0.6);

        const linvel: Vec3 = {
          x: baseVx + (offset.x / radialLen) * spreadVel + (Math.random() - 0.5) * 2.2,
          y: baseVy + Math.random() * 1.6,
          z: baseVz + (offset.z / radialLen) * spreadVel + (Math.random() - 0.5) * 2.2,
        };

        const angvel: Vec3 = {
          x: (Math.random() - 0.5) * 8.5,
          y: (Math.random() - 0.5) * 8.5,
          z: (Math.random() - 0.5) * 8.5,
        };

        this.tmpEuler.set(
          Math.random() * Math.PI * 2,
          Math.random() * Math.PI * 2,
          Math.random() * Math.PI * 2
        );
        this.tmpQuat.setFromEuler(this.tmpEuler);
        const rot: Quat = {
          x: this.tmpQuat.x,
          y: this.tmpQuat.y,
          z: this.tmpQuat.z,
          w: this.tmpQuat.w,
        };

        const id = `debris_${++this.debrisIdCounter}`;
        const bodyRes = this.physics.addDynamicBox(
          spawnPos,
          { x: sx * 0.46, y: sy * 0.46, z: sz * 0.46 },
          {
            kind: 'debris',
            id,
            material,
            attackerId,
            attackerName,
            mass,
          },
          {
            rotation: rot,
            mass,
            linvel,
            angvel,
            ccd: true,
            activeEvents: matCfg.crushesEntities,
            collisionGroups: COLLISION_PRESETS.DEBRIS,
            linearDamping: 0.14,
            angularDamping: 0.28,
          }
        );

        const geo = this.pickDebrisGeometry(material);
        const mesh = new THREE.Mesh(geo, matInstance);
        mesh.scale.set(sx, sy, sz);
        mesh.position.set(spawnPos.x, spawnPos.y, spawnPos.z);
        mesh.quaternion.set(rot.x, rot.y, rot.z, rot.w);
        mesh.castShadow = material !== 'glass';
        mesh.receiveShadow = true;
        this.debrisGroup.add(mesh);

        const managed: ManagedDebris = {
          id,
          mesh,
          body: bodyRes.body,
          collider: bodyRes.collider,
          mass,
          material,
          createdAt: this.elapsedTime,
          attackerId,
          attackerName,
          lastDamageTime: -10,
          active: true,
          baseScale: new THREE.Vector3(sx, sy, sz),
          fadingOut: false,
          fadeStartTime: 0,
          external: false,
        };

        this.activeDebris.push(managed);
        this.debrisByCollider.set(bodyRes.colliderHandle, managed);

        if (this.activeDebris.length > DEBRIS_CONFIG.MAX_ACTIVE_DEBRIS + 8) {
          this.enforceDebrisBudget();
        }
      }
    }

    this.enforceDebrisBudget();
  }

  private pickDebrisGeometry(material: MaterialType): THREE.BufferGeometry {
    if (material === 'glass') {
      return this.glassGeometries[Math.floor(Math.random() * this.glassGeometries.length)];
    }
    if (material === 'wood') {
      return this.woodGeometries[Math.floor(Math.random() * this.woodGeometries.length)];
    }
    return this.chunkGeometries[Math.floor(Math.random() * this.chunkGeometries.length)];
  }

  private enforceDebrisBudget(): void {
    const maxChunks = DEBRIS_CONFIG.MAX_ACTIVE_DEBRIS;
    const hardCap = maxChunks + 8;

    // 1. Hard cap: immediately evict oldest fading/settled/smallest non-external chunks
    // so massive multi-wall blasts never spike hundreds of dynamic bodies in a single frame.
    while (this.activeDebris.length > hardCap) {
      let evictIdx = -1;
      let evictScore = -Infinity;

      for (let i = 0; i < this.activeDebris.length; i++) {
        const d = this.activeDebris[i];
        if (d.external) continue;

        const age = this.elapsedTime - d.createdAt;
        const fadingBonus = d.fadingOut ? 120 : 0;
        let settledBonus = 0;
        if (d.body.isValid()) {
          const lv = d.body.linvel();
          const speed = Math.hypot(lv.x, lv.y, lv.z);
          if (d.body.isSleeping() || speed < DEBRIS_CONFIG.SETTLE_SLEEP_SPEED) {
            settledBonus = 45;
          }
        }
        const smallBonus = Math.max(0, 20 - d.mass * 0.08);
        // Slightly prefer earlier indices when ages are tied within the same blast frame
        const orderBonus = (this.activeDebris.length - i) * 0.05;
        const score = fadingBonus + age * 6 + settledBonus + smallBonus + orderBonus;
        if (score > evictScore) {
          evictScore = score;
          evictIdx = i;
        }
      }

      if (evictIdx === -1) break;
      this.removeDebrisAt(evictIdx);
    }

    // 2. Soft cap: smoothly fade out oldest settled/smallest chunks above MAX_ACTIVE_DEBRIS
    let nonFadingCount = 0;
    for (let i = 0; i < this.activeDebris.length; i++) {
      const d = this.activeDebris[i];
      if (!d.fadingOut && !d.external) nonFadingCount++;
    }

    while (nonFadingCount > maxChunks) {
      let bestIdx = -1;
      let bestScore = -Infinity;

      for (let i = 0; i < this.activeDebris.length; i++) {
        const d = this.activeDebris[i];
        if (d.fadingOut || d.external) continue;

        const age = this.elapsedTime - d.createdAt;
        let settledBonus = 0;
        if (d.body.isValid()) {
          const lv = d.body.linvel();
          const speed = Math.hypot(lv.x, lv.y, lv.z);
          if (d.body.isSleeping() || speed < DEBRIS_CONFIG.SETTLE_SLEEP_SPEED) {
            settledBonus = 40;
          }
        }
        const smallBonus = Math.max(0, 20 - d.mass * 0.08);
        const score = age * 4 + settledBonus + smallBonus;
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }

      if (bestIdx === -1) break;
      const victim = this.activeDebris[bestIdx];
      victim.fadingOut = true;
      victim.fadeStartTime = this.elapsedTime;
      nonFadingCount--;
    }
  }

  // ==========================================================================
  // FALLING / FLYING DEBRIS KINETIC CRUSH DAMAGE TO PLAYERS & BOTS
  // ==========================================================================

  private handleDebrisImpact(event: DebrisImpactEvent): void {
    if (event.impactSpeed <= DEBRIS_CONFIG.MIN_CRUSH_SPEED) return;

    const entity = this.entityLookup?.(event.entityId);
    if (!entity || !entity.alive) return;

    const debris = this.debrisByCollider.get(event.debrisColliderHandle);
    const attackerId = debris?.attackerId ?? event.debrisMeta.attackerId ?? null;
    const attackerName = debris?.attackerName ?? event.debrisMeta.attackerName ?? '建筑碎块';
    const mass = Math.max(event.mass, debris?.mass ?? 0);

    // Realistic kinetic damage scaled 14–85 HP by mass & impact speed
    const kinetic = Math.sqrt(Math.max(18, mass) / 50) * event.impactSpeed * 7.8;
    const damage = Math.round(Math.min(85, Math.max(14, kinetic)));

    // Compute physical knockback impulse in Newton-seconds matching weapon/bomb scale
    const knockback: Vec3 = {
      x: Math.max(-360, Math.min(360, event.impulse.x * 1.65)),
      y: Math.max(-120, Math.min(120, event.impulse.y * 1.2)),
      z: Math.max(-360, Math.min(360, event.impulse.z * 1.65)),
    };

    if (debris) {
      debris.lastDamageTime = this.elapsedTime;
    }

    entity.applyDamage({
      amount: damage,
      source: 'debris',
      attackerId,
      attackerName,
      hitPoint: event.impactPoint,
      impulse: knockback,
    });
    entity.applyImpulse(knockback);

    this.events.emit('combat:debrisDamage', {
      victimId: entity.id,
      victimName: entity.name,
      attackerId,
      attackerName,
      amount: damage,
      impactSpeed: event.impactSpeed,
      mass,
      position: event.impactPoint,
    });

    this.events.emit('audio:debrisCrush', {
      position: event.impactPoint,
      intensity: Math.min(1, 0.35 + damage / 90),
    });

    this.events.emit('vfx:screenShake', {
      intensity: entity.isPlayer
        ? Math.min(0.45, 0.14 + damage * 0.004)
        : Math.min(0.16, 0.04 + damage * 0.0015),
      duration: entity.isPlayer ? 0.36 : 0.18,
    });
  }

  // ==========================================================================
  // PER-FRAME UPDATE, RESET & CLEANUP
  // ==========================================================================

  update(dt: number): void {
    this.elapsedTime += dt;

    // 1. Trigger staggered structural collapses
    for (let i = this.pendingCollapses.length - 1; i >= 0; i--) {
      const item = this.pendingCollapses[i];
      if (this.elapsedTime >= item.triggerAt) {
        this.pendingCollapses.splice(i, 1);
        this.pendingSet.delete(item.pieceId);
        const piece = this.pieces.get(item.pieceId);
        if (piece && !piece.destroyed) {
          // Gravity-driven collapse with subtle outward spill
          const collapseImpulse: Vec3 = {
            x: (Math.random() - 0.5) * 2.4,
            y: -1.4,
            z: (Math.random() - 0.5) * 2.4,
          };
          this.destroyPiece(
            piece,
            item.origin,
            item.attackerId,
            item.attackerName,
            collapseImpulse
          );
        }
      }
    }

    // 2. Sync active dynamic debris visuals & smoothly prune expired/faded chunks
    for (let i = this.activeDebris.length - 1; i >= 0; i--) {
      const d = this.activeDebris[i];

      if (!d.body.isValid()) {
        this.removeDebrisAt(i);
        continue;
      }

      if (!d.external) {
        const t = d.body.translation();
        const r = d.body.rotation();
        d.mesh.position.set(t.x, t.y, t.z);
        d.mesh.quaternion.set(r.x, r.y, r.z, r.w);

        // Immediately discard chunks that fell beneath the world
        if (t.y < -12) {
          this.removeDebrisAt(i);
          continue;
        }

        const age = this.elapsedTime - d.createdAt;
        if (!d.fadingOut && age >= DEBRIS_CONFIG.DEBRIS_LIFETIME) {
          d.fadingOut = true;
          d.fadeStartTime = this.elapsedTime;
        }

        if (d.fadingOut) {
          const progress = (this.elapsedTime - d.fadeStartTime) / DEBRIS_FADE_DURATION;
          if (progress >= 1) {
            this.removeDebrisAt(i);
            continue;
          }
          const s = Math.max(0.01, 1 - progress);
          d.mesh.scale.set(
            d.baseScale.x * s,
            d.baseScale.y * s,
            d.baseScale.z * s
          );
        }
      }
    }
  }

  private removeDebrisAt(index: number): void {
    const d = this.activeDebris[index];
    d.active = false;
    this.debrisByCollider.delete(d.collider.handle);
    if (!d.external) {
      this.physics.removeBody(d.body.handle);
      this.debrisGroup.remove(d.mesh);
    }
    this.activeDebris.splice(index, 1);
  }

  reset(): void {
    // Remove all active dynamic debris bodies and meshes
    for (let i = this.activeDebris.length - 1; i >= 0; i--) {
      const d = this.activeDebris[i];
      if (!d.external) {
        this.physics.removeBody(d.body.handle);
        this.debrisGroup.remove(d.mesh);
      }
    }
    this.activeDebris.length = 0;
    this.debrisByCollider.clear();

    // Remove static colliders of registered pieces if still valid
    for (const piece of this.pieces.values()) {
      if (!piece.destroyed) {
        this.physics.removeCollider(piece.colliderHandle, false);
        if (piece.bodyHandle !== null) {
          this.physics.removeBody(piece.bodyHandle);
        }
      }
    }

    this.pieces.clear();
    this.reverseDependents.clear();
    this.pendingCollapses.length = 0;
    this.pendingSet.clear();
    this.elapsedTime = 0;
    this.destroyedCount = 0;
  }

  dispose(): void {
    this.reset();
    if (this.unsubscribeDebris) {
      this.unsubscribeDebris();
      this.unsubscribeDebris = null;
    }
    for (const g of this.chunkGeometries) g.dispose();
    for (const g of this.glassGeometries) g.dispose();
    for (const g of this.woodGeometries) g.dispose();
    this.chunkGeometries.length = 0;
    this.glassGeometries.length = 0;
    this.woodGeometries.length = 0;

    for (const m of this.crackedMaterialCache.values()) m.dispose();
    this.crackedMaterialCache.clear();

    for (const mat of this.debrisMaterialCache.values()) {
      if (Array.isArray(mat)) mat.forEach((m) => m.dispose());
      else mat.dispose();
    }
    this.debrisMaterialCache.clear();
  }
}
