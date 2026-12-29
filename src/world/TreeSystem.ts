import * as THREE from 'three';
import type RAPIER from '@dimforge/rapier3d-compat';
import { COLLISION_PRESETS, USTC_COLORS } from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type { TextureFactory } from '../core/TextureFactory';
import type { ITreeSystem, Vec3 } from '../core/types';
import type { DestructionSystem } from './DestructionSystem';

export type TreeSpecies = 'cherry' | 'sycamore' | 'ginkgo';

export interface TreeSpec {
  id: string;
  x: number;
  z: number;
  height: number; // 7.2m – 10.5m realistic 1:1 scale
  species: TreeSpecies;
  seed: number;
}

interface TreeInstance {
  spec: TreeSpec;
  hp: number;
  maxHp: number;
  fallen: boolean;
  stumpColliderHandle: number;
  lowerTrunkColliderHandle: number;
  upperTrunkColliderHandle: number;
  rootGroup: THREE.Group;
  upperGroup: THREE.Group;
  splinterCap: THREE.Mesh;
  comY: number; // Center-of-mass Y of upper timber rigid body
  upperHalfHeight: number;
  trunkRadius: number;
  mass: number;
  dynamicBody: RAPIER.RigidBody | null;
  dynamicCollider: RAPIER.Collider | null;
}

/**
 * Deterministic PRNG for organic tree branch & foliage silhouettes.
 */
function createTreeRng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * Builds an organic bumpy canopy puff geometry (non-spherical layered foliage volume).
 */
function createCanopyPuffGeometry(seed: number): THREE.BufferGeometry {
  const rng = createTreeRng(seed);
  const geo = new THREE.IcosahedronGeometry(1, 1);
  const pos = geo.attributes.position as THREE.BufferAttribute;
  const vertexMap = new Map<string, [number, number, number]>();

  for (let i = 0; i < pos.count; i++) {
    const ox = pos.getX(i);
    const oy = pos.getY(i);
    const oz = pos.getZ(i);
    const key = `${Math.round(ox * 100)},${Math.round(oy * 100)},${Math.round(oz * 100)}`;

    let displaced = vertexMap.get(key);
    if (!displaced) {
      const radialScale = 0.84 + rng() * 0.32;
      // Slightly flatten vertically like natural broad-crowned campus trees
      displaced = [ox * radialScale * 1.12, oy * radialScale * 0.82, oz * radialScale * 1.12];
      vertexMap.set(key, displaced);
    }
    pos.setXYZ(i, displaced[0], displaced[1], displaced[2]);
  }

  pos.needsUpdate = true;
  geo.computeVertexNormals();
  return geo;
}

/**
 * Default USTC East Campus tree placements (14 trees total):
 * - 10 iconic Cherry Blossom trees lining both sides of Cherry Blossom Avenue (樱花大道)
 * - 4 majestic Sycamore & Ginkgo shade trees framing Guo Moruo Plaza & East Gate road
 */
export const DEFAULT_CAMPUS_TREES: readonly TreeSpec[] = [
  // Cherry Blossom Avenue — East side curb (x = -20.8)
  { id: 'tree_cherry_e1', x: -20.8, z: -34.0, height: 7.8, species: 'cherry', seed: 101 },
  { id: 'tree_cherry_e2', x: -20.8, z: -18.5, height: 8.4, species: 'cherry', seed: 102 },
  { id: 'tree_cherry_e3', x: -20.8, z: -3.0, height: 7.6, species: 'cherry', seed: 103 },
  { id: 'tree_cherry_e4', x: -20.8, z: 12.5, height: 8.6, species: 'cherry', seed: 104 },
  { id: 'tree_cherry_e5', x: -20.8, z: 28.5, height: 7.9, species: 'cherry', seed: 105 },

  // Cherry Blossom Avenue — West side curb (x = -33.2)
  { id: 'tree_cherry_w1', x: -33.2, z: -32.0, height: 8.2, species: 'cherry', seed: 201 },
  { id: 'tree_cherry_w2', x: -33.2, z: -16.5, height: 7.5, species: 'cherry', seed: 202 },
  { id: 'tree_cherry_w3', x: -33.2, z: -1.0, height: 8.7, species: 'cherry', seed: 203 },
  { id: 'tree_cherry_w4', x: -33.2, z: 14.5, height: 7.8, species: 'cherry', seed: 204 },
  { id: 'tree_cherry_w5', x: -33.2, z: 30.5, height: 8.3, species: 'cherry', seed: 205 },

  // Sycamore & Ginkgo trees framing Plaza corners, Physics Lab & East Gate approach
  { id: 'tree_sycamore_se', x: 22.0, z: 14.5, height: 10.2, species: 'sycamore', seed: 301 },
  { id: 'tree_ginkgo_east1', x: 35.5, z: 11.5, height: 9.4, species: 'ginkgo', seed: 302 },
  { id: 'tree_sycamore_east2', x: 38.5, z: -11.5, height: 10.4, species: 'sycamore', seed: 303 },
  { id: 'tree_ginkgo_sw', x: 21.5, z: 31.0, height: 9.2, species: 'ginkgo', seed: 304 },
];

/**
 * USTC East Campus destructible tree system (樱花树 / 法桐 / 银杏).
 * Each tree features segmented wooden trunks and multi-cluster organic canopies.
 * Snapping a trunk converts the upper trunk + crown into a heavy dynamic falling timber
 * rigid body (140–220 kg, tagged as `debris`) capable of physically crushing enemies!
 */
export class TreeSystem implements ITreeSystem {
  private readonly trees = new Map<string, TreeInstance>();
  private readonly treeGroup = new THREE.Group();
  private readonly puffGeometries: THREE.BufferGeometry[] = [];

  private readonly barkMaterial: THREE.MeshStandardMaterial;
  private readonly splinterMaterial: THREE.MeshStandardMaterial;
  private readonly cherryMats: THREE.MeshStandardMaterial[] = [];
  private readonly sycamoreMats: THREE.MeshStandardMaterial[] = [];
  private readonly ginkgoMats: THREE.MeshStandardMaterial[] = [];

  private readonly specs: readonly TreeSpec[];
  private fallenCount = 0;

  constructor(
    private readonly physics: PhysicsWorld,
    private readonly events: EventBus,
    private readonly textures: TextureFactory,
    private readonly worldGroup: THREE.Group,
    private readonly destruction?: DestructionSystem,
    specs: readonly TreeSpec[] = DEFAULT_CAMPUS_TREES
  ) {
    this.specs = specs;
    this.treeGroup.name = 'CampusTreesGroup';
    this.worldGroup.add(this.treeGroup);

    // Pre-build 4 organic canopy puff geometries
    for (let i = 0; i < 4; i++) {
      this.puffGeometries.push(createCanopyPuffGeometry(4001 + i * 179));
    }

    this.barkMaterial = this.textures.createMaterial('wood', {
      textureKey: 'bark',
      repeatX: 1,
      repeatY: 3,
      bumpScale: 0.06,
    });

    this.splinterMaterial = this.textures.createMaterial('wood', {
      textureKey: 'wood',
      tint: 0xd9be99,
    });

    // Layered sakura blossom tones (pale blush to rich cherry pink)
    this.cherryMats = [
      this.textures.createMaterial('foliage', {
        textureKey: 'cherry_blossom',
        tint: 0xffeef4,
      }),
      this.textures.createMaterial('foliage', {
        textureKey: 'cherry_blossom',
        tint: USTC_COLORS.CHERRY_BLOSSOM,
      }),
      this.textures.createMaterial('foliage', {
        textureKey: 'cherry_blossom',
        tint: 0xf09db8,
      }),
    ];

    // Lush sycamore green foliage tones
    this.sycamoreMats = [
      this.textures.createMaterial('foliage', {
        textureKey: 'foliage',
        tint: 0xbfe0a4,
      }),
      this.textures.createMaterial('foliage', {
        textureKey: 'foliage',
        tint: 0x97c47a,
      }),
    ];

    // Golden-green autumn ginkgo tones
    this.ginkgoMats = [
      this.textures.createMaterial('foliage', {
        textureKey: 'foliage',
        tint: 0xf4cf58,
      }),
      this.textures.createMaterial('foliage', {
        textureKey: 'foliage',
        tint: 0xdcb03a,
      }),
    ];

    this.buildAllTrees();
  }

  private buildAllTrees(): void {
    for (const spec of this.specs) {
      this.buildTree(spec);
    }
  }

  private buildTree(spec: TreeSpec): void {
    const rng = createTreeRng(spec.seed);
    const rootGroup = new THREE.Group();
    rootGroup.name = `Tree_${spec.id}`;
    rootGroup.position.set(spec.x, 0, spec.z);
    this.treeGroup.add(rootGroup);

    const isCherry = spec.species === 'cherry';
    const trunkRadius = isCherry ? 0.22 + rng() * 0.04 : 0.27 + rng() * 0.05;
    const stumpH = 0.7;
    const lowerTrunkH = 2.0; // Snap zone: y = 0.7 .. 2.7
    const upperTrunkH = spec.height * 0.52 - lowerTrunkH * 0.35;
    const canopyBaseY = stumpH + lowerTrunkH + upperTrunkH * 0.55;

    // 1. Permanent tree stump + subtle soil root collar
    const stumpGeo = new THREE.CylinderGeometry(
      trunkRadius * 0.96,
      trunkRadius * 1.24,
      stumpH,
      9
    );
    const stumpMesh = new THREE.Mesh(stumpGeo, this.barkMaterial);
    stumpMesh.position.y = stumpH * 0.5;
    stumpMesh.castShadow = true;
    stumpMesh.receiveShadow = true;
    rootGroup.add(stumpMesh);

    // Jagged splinter cap hidden until the tree snaps!
    const splinterGeo = new THREE.ConeGeometry(trunkRadius * 0.92, 0.34, 7);
    const splinterCap = new THREE.Mesh(splinterGeo, this.splinterMaterial);
    splinterCap.position.y = stumpH + 0.14;
    splinterCap.visible = false;
    splinterCap.castShadow = true;
    rootGroup.add(splinterCap);

    const stumpCol = this.physics.addStaticCylinder(
      { x: spec.x, y: stumpH * 0.5, z: spec.z },
      stumpH * 0.5,
      trunkRadius * 1.05,
      { kind: 'static', id: `${spec.id}_stump`, material: 'wood' },
      { collisionGroups: COLLISION_PRESETS.TREE }
    );

    // 2. Upper falling timber group (lower trunk + upper trunk + branches + canopy clusters)
    // Center of mass placed roughly halfway up the upper structure so rotation feels authentic.
    const topY = spec.height;
    const comY = stumpH + (topY - stumpH) * 0.42;
    const upperHalfHeight = Math.max(2.2, (topY - stumpH) * 0.44);

    const upperGroup = new THREE.Group();
    upperGroup.position.set(spec.x, comY, spec.z);
    this.treeGroup.add(upperGroup);

    // Lower destructible trunk section (attached to upperGroup so whole felled timber falls as one piece)
    const lowerGeo = new THREE.CylinderGeometry(
      trunkRadius * 0.86,
      trunkRadius * 0.96,
      lowerTrunkH,
      9
    );
    const lowerMesh = new THREE.Mesh(lowerGeo, this.barkMaterial);
    lowerMesh.position.y = stumpH + lowerTrunkH * 0.5 - comY;
    lowerMesh.castShadow = true;
    lowerMesh.receiveShadow = true;
    upperGroup.add(lowerMesh);

    // Upper main trunk continuation
    const upperGeo = new THREE.CylinderGeometry(
      trunkRadius * 0.42,
      trunkRadius * 0.86,
      upperTrunkH,
      8
    );
    const upperMesh = new THREE.Mesh(upperGeo, this.barkMaterial);
    upperMesh.position.y = stumpH + lowerTrunkH + upperTrunkH * 0.5 - comY;
    upperMesh.castShadow = true;
    upperMesh.receiveShadow = true;
    upperGroup.add(upperMesh);

    // 4 Spreading woody boughs supporting the canopy puffs
    const branchCount = 4;
    const branchOriginY = canopyBaseY - 0.5 - comY;
    const canopySpread = isCherry ? 2.15 : 2.65;

    for (let b = 0; b < branchCount; b++) {
      const angle = (b / branchCount) * Math.PI * 2 + rng() * 0.55;
      const bLen = (isCherry ? 1.85 : 2.35) + rng() * 0.5;
      const bGeo = new THREE.CylinderGeometry(
        trunkRadius * 0.2,
        trunkRadius * 0.42,
        bLen,
        6
      );
      const bMesh = new THREE.Mesh(bGeo, this.barkMaterial);
      const tilt = 0.52 + rng() * 0.25;
      bMesh.position.set(
        Math.cos(angle) * Math.sin(tilt) * bLen * 0.48,
        branchOriginY + Math.cos(tilt) * bLen * 0.48,
        Math.sin(angle) * Math.sin(tilt) * bLen * 0.48
      );
      bMesh.rotation.order = 'YXZ';
      bMesh.rotation.y = -angle + Math.PI * 0.5;
      bMesh.rotation.x = tilt;
      bMesh.castShadow = true;
      upperGroup.add(bMesh);
    }

    // Layered multi-cluster canopy crown (6–7 organic foliage puffs)
    const palette =
      spec.species === 'cherry'
        ? this.cherryMats
        : spec.species === 'ginkgo'
          ? this.ginkgoMats
          : this.sycamoreMats;

    const clusterCount = isCherry ? 7 : 6;
    const crownCenterY = spec.height - (isCherry ? 1.65 : 2.1) - comY;

    // Top central crown cluster
    const topPuff = new THREE.Mesh(
      this.puffGeometries[spec.seed % this.puffGeometries.length],
      palette[0]
    );
    const topRadius = isCherry ? 1.85 : 2.25;
    topPuff.scale.set(topRadius, topRadius * 0.88, topRadius);
    topPuff.position.set(0, crownCenterY + 0.72, 0);
    topPuff.castShadow = true;
    topPuff.receiveShadow = true;
    upperGroup.add(topPuff);

    for (let c = 0; c < clusterCount; c++) {
      const ang = (c / clusterCount) * Math.PI * 2 + rng() * 0.4;
      const dist = canopySpread * (0.58 + rng() * 0.42);
      const rad = (isCherry ? 1.3 : 1.55) + rng() * 0.55;
      const yJitter = (rng() - 0.45) * 1.1;

      const puff = new THREE.Mesh(
        this.puffGeometries[(spec.seed + c + 1) % this.puffGeometries.length],
        palette[c % palette.length]
      );
      puff.scale.set(rad, rad * (0.78 + rng() * 0.25), rad);
      puff.position.set(
        Math.cos(ang) * dist,
        crownCenterY + yJitter,
        Math.sin(ang) * dist
      );
      puff.rotation.set(rng() * 0.6, rng() * Math.PI * 2, rng() * 0.6);
      puff.castShadow = true;
      puff.receiveShadow = true;
      upperGroup.add(puff);
    }

    // Static destructible colliders for lower & upper trunk segments
    const lowerCol = this.physics.addStaticCylinder(
      { x: spec.x, y: stumpH + lowerTrunkH * 0.5, z: spec.z },
      lowerTrunkH * 0.5,
      trunkRadius * 1.08,
      {
        kind: 'tree',
        id: `${spec.id}_lower`,
        treeId: spec.id,
        material: 'wood',
      },
      { collisionGroups: COLLISION_PRESETS.TREE }
    );

    const upperCol = this.physics.addStaticCylinder(
      { x: spec.x, y: stumpH + lowerTrunkH + upperTrunkH * 0.5, z: spec.z },
      upperTrunkH * 0.5,
      trunkRadius * 0.85,
      {
        kind: 'tree',
        id: `${spec.id}_upper`,
        treeId: spec.id,
        material: 'wood',
      },
      { collisionGroups: COLLISION_PRESETS.TREE }
    );

    const maxHp = isCherry ? 105 : 155;
    const mass = isCherry ? 150 + Math.round(rng() * 30) : 185 + Math.round(rng() * 35);

    this.trees.set(spec.id, {
      spec,
      hp: maxHp,
      maxHp,
      fallen: false,
      stumpColliderHandle: stumpCol.handle,
      lowerTrunkColliderHandle: lowerCol.handle,
      upperTrunkColliderHandle: upperCol.handle,
      rootGroup,
      upperGroup,
      splinterCap,
      comY,
      upperHalfHeight,
      trunkRadius,
      mass,
      dynamicBody: null,
      dynamicCollider: null,
    });
  }

  // ==========================================================================
  // TREE DAMAGE & FALLING TIMBER RIGID-BODY CONVERSION
  // ==========================================================================

  damageTree(
    treeId: string,
    amount: number,
    hitPoint: Vec3,
    attackerId: string | null = null,
    attackerName = '伐木战士',
    impulseDir?: Vec3
  ): boolean {
    const tree = this.trees.get(treeId);
    if (!tree || tree.fallen || amount <= 0) return false;

    tree.hp = Math.max(0, tree.hp - amount);

    if (tree.hp > 0) {
      // Wood splinter chip feedback
      this.events.emit('vfx:debrisBreak', {
        position: hitPoint,
        halfExtents: { x: 0.22, y: 0.35, z: 0.22 },
        material: 'wood',
        count: 3,
      });
      return false;
    }

    // Snap the trunk!
    this.fellTree(tree, hitPoint, attackerId, attackerName, impulseDir);
    return true;
  }

  damageInRadius(
    center: Vec3,
    radius: number,
    maxDamage: number,
    attackerId: string | null = null,
    attackerName = '爆破手'
  ): number {
    if (radius <= 0 || maxDamage <= 0) return 0;

    let felled = 0;
    for (const tree of this.trees.values()) {
      if (tree.fallen) continue;
      const dx = tree.spec.x - center.x;
      const dz = tree.spec.z - center.z;
      const dy = Math.max(0, center.y - tree.spec.height);
      const dist = Math.hypot(dx, dy, dz);
      if (dist > radius) continue;

      const falloff = Math.max(0.15, 1 - dist / radius);
      const len = Math.hypot(dx, dz) || 1;
      const didFall = this.damageTree(
        tree.spec.id,
        maxDamage * falloff,
        center,
        attackerId,
        attackerName,
        { x: dx / len, y: 0, z: dz / len }
      );
      if (didFall) felled++;
    }
    return felled;
  }

  private fellTree(
    tree: TreeInstance,
    hitPoint: Vec3,
    attackerId: string | null,
    attackerName: string,
    impulseDir?: Vec3
  ): void {
    tree.fallen = true;
    this.fallenCount++;
    tree.splinterCap.visible = true;

    // Remove static trunk colliders
    this.physics.removeCollider(tree.lowerTrunkColliderHandle, true);
    this.physics.removeCollider(tree.upperTrunkColliderHandle, true);

    // Compute horizontal fall direction away from bullet / explosion
    let dirX = impulseDir?.x ?? tree.spec.x - hitPoint.x;
    let dirZ = impulseDir?.z ?? tree.spec.z - hitPoint.z;
    const horizLen = Math.hypot(dirX, dirZ);
    if (horizLen < 0.05) {
      const ang = (tree.spec.seed * 1.618) % (Math.PI * 2);
      dirX = Math.cos(ang);
      dirZ = Math.sin(ang);
    } else {
      dirX /= horizLen;
      dirZ /= horizLen;
    }

    // Angular velocity axis perpendicular to fall direction (rotates top of tree toward dirX, dirZ)
    // Right-hand rule: +Z fall requires +X angular velocity; +X fall requires -Z angular velocity
    const tiltSpeed = 1.65;
    const angvel: Vec3 = {
      x: dirZ * tiltSpeed,
      y: (Math.random() - 0.5) * 0.4,
      z: -dirX * tiltSpeed,
    };

    const linvel: Vec3 = {
      x: dirX * 2.2,
      y: 0.65,
      z: dirZ * 2.2,
    };

    // Convert upper trunk + canopy into a heavy dynamic falling timber body tagged as `debris`
    // so falling trees physically crush players & bots and credit the attacker!
    const dynRes = this.physics.addDynamicBox(
      { x: tree.spec.x, y: tree.comY + 0.12, z: tree.spec.z },
      {
        x: Math.max(0.32, tree.trunkRadius * 1.45),
        y: tree.upperHalfHeight,
        z: Math.max(0.32, tree.trunkRadius * 1.45),
      },
      {
        kind: 'debris',
        id: `fallen_${tree.spec.id}`,
        treeId: tree.spec.id,
        material: 'wood',
        attackerId,
        attackerName,
        mass: tree.mass,
      },
      {
        mass: tree.mass,
        linvel,
        angvel,
        ccd: true,
        activeEvents: true,
        collisionGroups: COLLISION_PRESETS.DEBRIS,
        linearDamping: 0.18,
        angularDamping: 0.35,
        friction: 0.75,
        restitution: 0.08,
      }
    );

    tree.dynamicBody = dynRes.body;
    tree.dynamicCollider = dynRes.collider;

    // Register with DestructionSystem so attribution & debris count remain unified
    if (this.destruction) {
      this.destruction.registerExternalDebris({
        id: `fallen_${tree.spec.id}`,
        mesh: tree.splinterCap, // External entry isn't moved/faded by DestructionSystem
        body: dynRes.body,
        collider: dynRes.collider,
        mass: tree.mass,
        material: 'wood',
        createdAt: 0,
        attackerId,
        attackerName,
        lastDamageTime: -10,
        active: true,
      });
    }

    // Emit tree fall VFX (blossom petals / leaves + wood splinters) & audio
    this.events.emit('vfx:treeFall', {
      position: { x: tree.spec.x, y: tree.comY, z: tree.spec.z },
      direction: { x: dirX, y: 0, z: dirZ },
      isCherryBlossom: tree.spec.species === 'cherry',
    });

    this.events.emit('vfx:debrisBreak', {
      position: { x: tree.spec.x, y: 1.0, z: tree.spec.z },
      halfExtents: { x: 0.4, y: 0.6, z: 0.4 },
      material: 'wood',
      count: 5,
    });

    this.events.emit('audio:impact', {
      material: 'wood',
      position: { x: tree.spec.x, y: 1.4, z: tree.spec.z },
      intensity: 0.95,
    });

    this.events.emit('vfx:screenShake', {
      intensity: 0.14,
      duration: 0.26,
    });
  }

  getTreeCount(): number {
    return this.trees.size;
  }

  getFallenTreeCount(): number {
    return this.fallenCount;
  }

  update(_dt: number): void {
    for (const tree of this.trees.values()) {
      if (!tree.fallen || !tree.dynamicBody || !tree.dynamicBody.isValid()) continue;
      const pos = tree.dynamicBody.translation();
      const rot = tree.dynamicBody.rotation();
      tree.upperGroup.position.set(pos.x, pos.y, pos.z);
      tree.upperGroup.quaternion.set(rot.x, rot.y, rot.z, rot.w);
    }
  }

  reset(): void {
    this.clearTrees();
    this.buildAllTrees();
  }

  private clearTrees(): void {
    for (const tree of this.trees.values()) {
      this.physics.removeCollider(tree.stumpColliderHandle, false);
      if (!tree.fallen) {
        this.physics.removeCollider(tree.lowerTrunkColliderHandle, false);
        this.physics.removeCollider(tree.upperTrunkColliderHandle, false);
      }
      if (tree.dynamicBody && tree.dynamicBody.isValid()) {
        this.physics.removeBody(tree.dynamicBody.handle);
      }

      // Dispose unique cylinder/cone geometries belonging to this tree (preserve shared puff geometries)
      const disposeOwnGeos = (grp: THREE.Group) => {
        grp.traverse((obj) => {
          if (obj instanceof THREE.Mesh) {
            if (!this.puffGeometries.includes(obj.geometry)) {
              obj.geometry.dispose();
            }
          }
        });
      };
      disposeOwnGeos(tree.rootGroup);
      disposeOwnGeos(tree.upperGroup);

      this.treeGroup.remove(tree.rootGroup);
      this.treeGroup.remove(tree.upperGroup);
    }
    this.trees.clear();
    this.fallenCount = 0;
  }

  dispose(): void {
    this.clearTrees();
    for (const g of this.puffGeometries) g.dispose();
    this.puffGeometries.length = 0;
    this.barkMaterial.dispose();
    this.splinterMaterial.dispose();
    for (const m of this.cherryMats) m.dispose();
    for (const m of this.sycamoreMats) m.dispose();
    for (const m of this.ginkgoMats) m.dispose();
  }
}
