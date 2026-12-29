import * as THREE from 'three';
import {
  CAMPUS_BOUNDS,
  COLLISION_PRESETS,
  MATERIALS,
  USTC_COLORS,
} from '../core/constants';
import type { EventBus } from '../core/events';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type { TextureFactory } from '../core/TextureFactory';
import type {
  CampusWorld,
  DestructiblePiece,
  IWorldBuilder,
  MaterialType,
  NavNode,
  SpawnPoint,
  Vec3,
  WorldBounds,
} from '../core/types';
import {
  buildFirstTeachingBuilding,
  FIRST_TEACH_BOUNDS,
} from './BuildingFirstTeach';
import {
  buildPhysicsLabBuilding,
  PHYSICS_LAB_BOUNDS,
} from './BuildingPhysicsLab';
import { DestructionSystem, type EntityLookupFn } from './DestructionSystem';
import { buildCampusNavNodes, buildCampusSpawnPoints } from './NavData';
import { TreeSystem } from './TreeSystem';

/**
 * Returns an authentic Chinese USTC East Campus tactical callout for any 3D world position.
 */
export function getLocationName(pos: Vec3): string {
  // First Teaching Building (第一教学楼)
  if (
    pos.x >= FIRST_TEACH_BOUNDS.minX - 0.8 &&
    pos.x <= FIRST_TEACH_BOUNDS.maxX + 0.8 &&
    pos.z >= FIRST_TEACH_BOUNDS.minZ - 0.8 &&
    pos.z <= FIRST_TEACH_BOUNDS.maxZ + 0.8
  ) {
    if (pos.y >= 11.0) return '第一教学楼 天台';
    if (pos.y >= 7.2) return '第一教学楼 3F';
    if (pos.y >= 3.4) return '第一教学楼 2F';
    return '第一教学楼 1F';
  }

  // Physics Lab Building (物理实验楼 + 2F Balcony)
  if (
    pos.x >= PHYSICS_LAB_BOUNDS.minX - 0.8 &&
    pos.x <= PHYSICS_LAB_BOUNDS.maxX + 0.8 &&
    pos.z >= PHYSICS_LAB_BOUNDS.balconyMinZ - 0.6 &&
    pos.z <= PHYSICS_LAB_BOUNDS.maxZ + 0.8
  ) {
    if (pos.y >= 7.2) return '物理实验楼 天台';
    if (pos.y >= 3.4 && pos.z < PHYSICS_LAB_BOUNDS.minZ + 0.2) {
      return '物理实验楼 2F 阳台';
    }
    if (pos.y >= 3.4) return '物理实验楼 2F';
    return '物理实验楼 1F';
  }

  // East Campus Gate (东区校门)
  if (pos.x >= 37.5 && Math.abs(pos.z) <= 13.0) {
    return '东区校门';
  }

  // Cherry Blossom Avenue (樱花大道)
  if (pos.x <= -19.5 && pos.x >= -35.5) {
    return '樱花大道';
  }

  // Covered Bicycle Shed (共享单车棚)
  if (pos.x >= 24.0 && pos.x <= 38.0 && pos.z >= -24.5 && pos.z <= -13.0) {
    return '共享单车棚';
  }

  // Renovation Scaffold (东侧脚手架)
  if (pos.x >= 16.5 && pos.x <= 20.5 && pos.z >= -23.5 && pos.z <= -12.0) {
    return pos.y >= 3.0 ? '一教东侧脚手架' : '第一教学楼 东侧';
  }

  // Guo Moruo Plaza (郭沫若广场)
  if (Math.abs(pos.x) <= 20.0 && Math.abs(pos.z) <= 15.5) {
    return '郭沫若广场';
  }

  return '中科大东区校园';
}

export interface ExtendedCampusWorld extends CampusWorld {
  setEntityLookup(fn: EntityLookupFn): void;
  getLocationName(pos: Vec3): string;
}

/**
 * Compact (~98m x 90m) USTC East Campus Slice World Builder (implements IWorldBuilder).
 * Constructs:
 * - Ground terrain, granite Guo Moruo Plaza, asphalt Cherry Blossom Avenue & East Boulevard
 * - Central Plaza USTC Monument ("孺子牛" Bronze Sculpture & Atomic Orbit Pedestal)
 * - USTC East Campus Gate Arch (`中国科学技术大学`) & perimeter wrought-iron campus fence
 * - Enterable 3-story 第一教学楼 & 2-story 物理实验楼
 * - 14 destructible Cherry Blossom / Sycamore / Ginkgo trees
 * - Tactical campus props: Covered Bicycle Shed, Bulletin Boards, Benches, Streetlamps,
 *   Bollards, Wooden Crates, and a walkable/grappleable Renovation Scaffold!
 */
export class CampusBuilder implements IWorldBuilder {
  private entityLookup: EntityLookupFn | undefined;

  constructor(
    private readonly physics: PhysicsWorld,
    private readonly events: EventBus,
    private readonly textures: TextureFactory,
    entityLookup?: EntityLookupFn
  ) {
    this.entityLookup = entityLookup;
  }

  setEntityLookup(fn: EntityLookupFn): void {
    this.entityLookup = fn;
  }

  build(): ExtendedCampusWorld {
    const rootGroup = new THREE.Group();
    rootGroup.name = 'USTC_EastCampusWorld';

    const staticGroup = new THREE.Group();
    staticGroup.name = 'CampusStaticAndArchitecture';
    rootGroup.add(staticGroup);

    const destructionSystem = new DestructionSystem(
      this.physics,
      this.events,
      this.textures,
      rootGroup,
      this.entityLookup
    );

    const treeSystem = new TreeSystem(
      this.physics,
      this.events,
      this.textures,
      rootGroup,
      destructionSystem
    );

    const navNodes: NavNode[] = buildCampusNavNodes();
    const spawnPoints: SpawnPoint[] = buildCampusSpawnPoints();

    let trackedStaticColliders: number[] = [];

    const populateCampus = () => {
      trackedStaticColliders = [];

      // 1. Ground, Plaza, Roads, Curbs, Monument, East Gate, Perimeter Fence & Campus Props
      const outdoor = this.buildCampusGroundsAndProps(destructionSystem);
      staticGroup.add(outdoor.group);
      trackedStaticColliders.push(...outdoor.staticColliderHandles);

      // 2. USTC 第一教学楼 (North side of Guo Moruo Plaza)
      const firstTeach = buildFirstTeachingBuilding(
        this.physics,
        this.textures,
        destructionSystem
      );
      staticGroup.add(firstTeach.group);
      trackedStaticColliders.push(...firstTeach.staticColliderHandles);

      // 3. USTC 物理实验楼 (South side of Guo Moruo Plaza)
      const physicsLab = buildPhysicsLabBuilding(
        this.physics,
        this.textures,
        destructionSystem
      );
      staticGroup.add(physicsLab.group);
      trackedStaticColliders.push(...physicsLab.staticColliderHandles);
    };

    const clearStaticGroup = () => {
      for (const handle of trackedStaticColliders) {
        this.physics.removeCollider(handle, false);
      }
      trackedStaticColliders = [];

      while (staticGroup.children.length > 0) {
        const child = staticGroup.children[0];
        staticGroup.remove(child);
        child.traverse((obj) => {
          if (obj instanceof THREE.Mesh) {
            obj.geometry.dispose();
          }
        });
      }
    };

    populateCampus();

    const bounds: WorldBounds = { ...CAMPUS_BOUNDS };

    const world: ExtendedCampusWorld = {
      group: rootGroup,
      navNodes,
      spawnPoints,
      destructionSystem,
      treeSystem,
      bounds,
      setEntityLookup: (fn: EntityLookupFn) => {
        this.entityLookup = fn;
        destructionSystem.setEntityLookup(fn);
      },
      getLocationName,
      update: (dt: number) => {
        destructionSystem.update(dt);
        treeSystem.update(dt);
      },
      reset: () => {
        clearStaticGroup();
        destructionSystem.reset();
        treeSystem.reset();
        populateCampus();
      },
      dispose: () => {
        clearStaticGroup();
        destructionSystem.dispose();
        treeSystem.dispose();
      },
    };

    return world;
  }

  // ==========================================================================
  // OUTDOOR GROUNDS, MONUMENT, EAST GATE, PERIMETER FENCE & TACTICAL PROPS
  // ==========================================================================

  private buildCampusGroundsAndProps(destruction: DestructionSystem): {
    group: THREE.Group;
    staticColliderHandles: number[];
  } {
    const group = new THREE.Group();
    group.name = 'CampusGroundsAndProps';
    const staticColliderHandles: number[] = [];

    // Shared Outdoor Materials
    const lawnMat = this.textures.createMaterial('ground', {
      textureKey: 'lawn',
      repeatX: 28,
      repeatY: 28,
    });
    const granitePlazaMat = this.textures.createMaterial('stone', {
      textureKey: 'granite_plaza',
      repeatX: 12,
      repeatY: 10,
    });
    const graniteAccentMat = this.textures.createMaterial('stone', {
      textureKey: 'granite_plaza',
      repeatX: 4,
      repeatY: 4,
      tint: USTC_COLORS.GRANITE_LIGHT,
    });
    const curbMat = this.textures.createMaterial('stone', {
      textureKey: 'concrete',
      repeatX: 6,
      repeatY: 1,
      tint: USTC_COLORS.CURB_STONE,
    });
    const asphaltMarkedMat = this.textures.createMaterial('ground', {
      textureKey: 'asphalt_marked',
      repeatX: 1,
      repeatY: 11,
    });
    const asphaltEastMat = this.textures.createMaterial('ground', {
      textureKey: 'asphalt_marked',
      repeatX: 1,
      repeatY: 4,
    });
    const brickFenceMat = this.textures.createMaterial('brick', {
      repeatX: 3,
      repeatY: 1,
    });
    const concreteMat = this.textures.createMaterial('concrete', {
      repeatX: 1.5,
      repeatY: 1.5,
    });
    const limestoneMat = this.textures.createMaterial('stone', {
      textureKey: 'concrete',
      repeatX: 2,
      repeatY: 2,
      tint: USTC_COLORS.LIMESTONE_TRIM,
    });
    const ustcBlueMat = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.USTC_BLUE,
      roughness: 0.38,
      metalness: 0.35,
    });
    const ironMat = new THREE.MeshStandardMaterial({
      color: 0x262d35,
      roughness: 0.42,
      metalness: 0.78,
    });
    const bronzeMat = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.BRONZE_STATUE,
      roughness: 0.34,
      metalness: 0.72,
    });
    const goldMat = new THREE.MeshStandardMaterial({
      color: USTC_COLORS.GOLD_ACCENT,
      roughness: 0.28,
      metalness: 0.85,
    });
    const woodCrateMat = this.textures.createMaterial('wood', {
      repeatX: 1,
      repeatY: 1,
    });
    const scaffoldPlankMat = this.textures.createMaterial('wood', {
      repeatX: 2,
      repeatY: 1,
      tint: 0xc29967,
    });
    const roofMetalMat = this.textures.createMaterial('metal', {
      repeatX: 3,
      repeatY: 1.5,
      tint: 0x4b749f,
    });
    const glassMat = this.textures.createMaterial('glass', {
      opacity: 0.45,
      doubleSide: true,
    });
    const lampGlowMat = new THREE.MeshStandardMaterial({
      color: 0xfff5db,
      emissive: 0xffd999,
      emissiveIntensity: 1.35,
      roughness: 0.2,
    });

    const addStaticBox = (
      id: string,
      x: number,
      y: number,
      z: number,
      w: number,
      h: number,
      d: number,
      material: MaterialType,
      matInstance: THREE.Material,
      castShadow = true
    ) => {
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), matInstance);
      mesh.position.set(x, y, z);
      mesh.castShadow = castShadow;
      mesh.receiveShadow = true;
      group.add(mesh);

      const col = this.physics.addStaticBox(
        { x, y, z },
        { x: w * 0.5, y: h * 0.5, z: d * 0.5 },
        { kind: 'static', id, material },
        { collisionGroups: COLLISION_PRESETS.STATIC_WORLD }
      );
      staticColliderHandles.push(col.handle);
      return mesh;
    };

    const addVisualBox = (
      x: number,
      y: number,
      z: number,
      w: number,
      h: number,
      d: number,
      matInstance: THREE.Material,
      castShadow = false
    ) => {
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), matInstance);
      mesh.position.set(x, y, z);
      mesh.castShadow = castShadow;
      mesh.receiveShadow = true;
      group.add(mesh);
      return mesh;
    };

    const addDestructibleProp = (
      id: string,
      x: number,
      y: number,
      z: number,
      w: number,
      h: number,
      d: number,
      material: MaterialType,
      matInstance: THREE.Material,
      hp?: number,
      supportedByIds?: string[]
    ): string => {
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), matInstance);
      mesh.position.set(x, y, z);
      mesh.castShadow = material !== 'glass';
      mesh.receiveShadow = true;
      group.add(mesh);

      const matCfg = MATERIALS[material];
      const maxHp = hp ?? Math.max(25, Math.round(w * h * matCfg.hpPerSqM * 0.6));
      const col = this.physics.addStaticBox(
        { x, y, z },
        { x: w * 0.5, y: h * 0.5, z: d * 0.5 },
        {
          kind: 'destructible',
          id,
          destructibleId: id,
          material,
        },
        { collisionGroups: COLLISION_PRESETS.PROP }
      );

      const piece: DestructiblePiece = {
        id,
        buildingId: 'campus_grounds',
        material,
        hp: maxHp,
        maxHp,
        isLoadBearing: false,
        supportIds: [],
        supportedByIds: supportedByIds ? [...supportedByIds] : [],
        destroyed: false,
        worldCenter: { x, y, z },
        halfExtents: { x: w * 0.5, y: h * 0.5, z: d * 0.5 },
        mesh,
        colliderHandle: col.handle,
        bodyHandle: null,
        floor: 0,
        kind: 'prop',
        damageStage: 0,
      };
      destruction.registerPiece(piece);
      return id;
    };

    // ========================================================================
    // 1. CAMPUS GROUND SLAB, LAWN, GUO MORUO PLAZA & ASPHALT AVENUES
    // ========================================================================
    // Main campus terrain base collider (top exactly at y = 0.0)
    const groundCol = this.physics.addStaticBox(
      { x: 0, y: -0.5, z: 0 },
      { x: 66, y: 0.5, z: 66 },
      { kind: 'static', id: 'campus_ground', material: 'ground' }
    );
    staticColliderHandles.push(groundCol.handle);

    const lawnPlane = new THREE.Mesh(new THREE.PlaneGeometry(132, 132), lawnMat);
    lawnPlane.rotation.x = -Math.PI * 0.5;
    lawnPlane.position.y = -0.015;
    lawnPlane.receiveShadow = true;
    group.add(lawnPlane);

    // Guo Moruo Plaza (郭沫若广场: x ∈ [-18, +18], z ∈ [-14.5, +14.5])
    const plazaPlane = new THREE.Mesh(new THREE.PlaneGeometry(36, 29), granitePlazaMat);
    plazaPlane.rotation.x = -Math.PI * 0.5;
    plazaPlane.position.y = 0.004;
    plazaPlane.receiveShadow = true;
    group.add(plazaPlane);

    // Architectural cross-walkway granite inlays & central medallion ring
    addVisualBox(0, 0.008, 0, 5.4, 0.012, 29.0, graniteAccentMat, false);
    addVisualBox(0, 0.008, 0, 36.0, 0.012, 5.4, graniteAccentMat, false);
    const ringMesh = new THREE.Mesh(
      new THREE.RingGeometry(4.8, 5.7, 32),
      graniteAccentMat
    );
    ringMesh.rotation.x = -Math.PI * 0.5;
    ringMesh.position.y = 0.014;
    ringMesh.receiveShadow = true;
    group.add(ringMesh);

    // Cherry Blossom Avenue (樱花大道: North-South asphalt road at x = -27, width 8m, z ∈ [-44, +44])
    const cherryRoad = new THREE.Mesh(new THREE.PlaneGeometry(8.0, 88.0), asphaltMarkedMat);
    cherryRoad.rotation.x = -Math.PI * 0.5;
    cherryRoad.position.set(-27.0, 0.006, 0);
    cherryRoad.receiveShadow = true;
    group.add(cherryRoad);

    // Flanking granite sidewalks along Cherry Blossom Avenue
    addVisualBox(-22.2, 0.01, 0, 1.6, 0.02, 88.0, graniteAccentMat, false);
    addVisualBox(-31.8, 0.01, 0, 1.6, 0.02, 88.0, graniteAccentMat, false);

    // East Entrance Avenue (connecting Plaza East edge x=+18 straight to East Gate x=+48)
    const eastRoad = new THREE.Mesh(new THREE.PlaneGeometry(8.0, 31.0), asphaltEastMat);
    eastRoad.rotation.x = -Math.PI * 0.5;
    eastRoad.rotation.z = Math.PI * 0.5;
    eastRoad.position.set(33.5, 0.006, 0);
    eastRoad.receiveShadow = true;
    group.add(eastRoad);

    addVisualBox(33.5, 0.01, -4.8, 31.0, 0.02, 1.6, graniteAccentMat, false);
    addVisualBox(33.5, 0.01, 4.8, 31.0, 0.02, 1.6, graniteAccentMat, false);

    // Pedestrian granite connector paths from Plaza & Avenue to side entrances
    addVisualBox(-20.0, 0.008, -24.0, 7.0, 0.012, 3.2, graniteAccentMat, false);
    addVisualBox(22.0, 0.008, -24.0, 11.0, 0.012, 3.2, graniteAccentMat, false);
    addVisualBox(-18.0, 0.008, 22.5, 11.0, 0.012, 3.2, graniteAccentMat, false);
    addVisualBox(16.0, 0.008, 22.5, 8.0, 0.012, 3.2, graniteAccentMat, false);
    addVisualBox(31.0, 0.008, -19.0, 11.2, 0.012, 6.2, granitePlazaMat, false);

    // Low decorative granite lawn curbs bordering Plaza North-West/East lawn islands
    addVisualBox(-18.1, 0.08, -8.8, 0.25, 0.16, 11.5, curbMat, false);
    addVisualBox(-18.1, 0.08, 8.8, 0.25, 0.16, 11.5, curbMat, false);
    addVisualBox(18.1, 0.08, -9.2, 0.25, 0.16, 10.6, curbMat, false);
    addVisualBox(18.1, 0.08, 9.2, 0.25, 0.16, 10.6, curbMat, false);

    // ========================================================================
    // 2. CENTRAL PLAZA LANDMARK — USTC MONUMENT ("孺子牛" + Atomic Sculpture)
    // ========================================================================
    addStaticBox('monument_step1', 0, 0.16, 0, 4.8, 0.32, 4.8, 'stone', graniteAccentMat);
    addStaticBox('monument_step2', 0, 0.48, 0, 3.6, 0.32, 3.6, 'stone', limestoneMat);
    addStaticBox('monument_pedestal', 0, 1.48, 0, 2.1, 1.68, 2.1, 'stone', limestoneMat);

    // Gold engraved collar trim around pedestal
    addVisualBox(0, 2.24, 0, 2.26, 0.14, 2.26, goldMat, true);

    // Stylized Bronze "孺子牛" Kinetic Arc + USTC Atomic Science Orbital Rings atop pedestal!
    const bullBody = new THREE.Mesh(
      new THREE.TorusGeometry(0.95, 0.24, 12, 24, Math.PI * 1.15),
      bronzeMat
    );
    bullBody.position.set(0, 2.85, 0);
    bullBody.rotation.z = -0.15;
    bullBody.castShadow = true;
    group.add(bullBody);

    const bullCrest = new THREE.Mesh(new THREE.ConeGeometry(0.32, 1.05, 8), bronzeMat);
    bullCrest.position.set(0.75, 3.55, 0);
    bullCrest.rotation.z = -0.78;
    bullCrest.castShadow = true;
    group.add(bullCrest);

    // Atomic orbital nucleus & 3 golden orbital rings symbolizing USTC
    const nucleus = new THREE.Mesh(new THREE.SphereGeometry(0.34, 16, 12), goldMat);
    nucleus.position.set(0, 3.55, 0);
    nucleus.castShadow = true;
    group.add(nucleus);

    const orbitAngles: Array<[number, number, number]> = [
      [0.95, 0.3, 0],
      [0.95, 2.4, 0.4],
      [-0.85, 1.3, -0.35],
    ];
    for (const [rx, ry, rz] of orbitAngles) {
      const orbit = new THREE.Mesh(new THREE.TorusGeometry(1.22, 0.045, 8, 32), goldMat);
      orbit.position.set(0, 3.55, 0);
      orbit.rotation.set(rx, ry, rz);
      orbit.castShadow = true;
      group.add(orbit);
    }

    // ========================================================================
    // 3. USTC EAST CAMPUS GATE ARCH ("中国科学技术大学", x = +48, z = 0)
    // ========================================================================
    const gateX = 48.0;
    // 2 grand central gate piers + 2 outer pedestrian piers
    addStaticBox('gate_pier_cn', gateX, 3.1, -4.4, 1.5, 6.2, 1.5, 'stone', limestoneMat);
    addStaticBox('gate_pier_cs', gateX, 3.1, 4.4, 1.5, 6.2, 1.5, 'stone', limestoneMat);
    addStaticBox('gate_pier_on', gateX, 2.5, -8.8, 1.2, 5.0, 1.2, 'stone', limestoneMat);
    addStaticBox('gate_pier_os', gateX, 2.5, 8.8, 1.2, 5.0, 1.2, 'stone', limestoneMat);

    // Terracotta pier plinth trims
    addVisualBox(gateX, 0.55, -4.4, 1.65, 1.1, 1.65, brickFenceMat, true);
    addVisualBox(gateX, 0.55, 4.4, 1.65, 1.1, 1.65, brickFenceMat, true);

    // Monumental horizontal lintel beam + USTC Blue cornice
    addStaticBox('gate_lintel', gateX, 6.3, 0, 1.6, 1.65, 18.8, 'concrete', limestoneMat);
    addVisualBox(gateX, 7.25, 0, 1.9, 0.34, 19.4, ustcBlueMat, true);

    // Iconic "中国科学技术大学" Gate Plaque facing West into campus!
    const gateSignMat = new THREE.MeshStandardMaterial({
      map: this.textures.getSignTexture('ustc_gate'),
      roughness: 0.34,
      metalness: 0.25,
    });
    const gateSign = new THREE.Mesh(new THREE.BoxGeometry(0.14, 1.45, 9.6), gateSignMat);
    gateSign.position.set(gateX - 0.86, 6.32, 0);
    group.add(gateSign);

    // Wrought-iron closed security gate backing behind the arch (clean playable boundary)
    addStaticBox('gate_backing', gateX + 0.75, 1.8, 0, 0.16, 3.6, 17.6, 'metal', ironMat);

    // ========================================================================
    // 4. CAMPUS PERIMETER BRICK-PILLAR WROUGHT-IRON FENCE (x = ±49, z = ±45)
    // ========================================================================
    const boundX = 49.0;
    const boundZ = 45.0;

    const buildFenceRunX = (z: number, idPrefix: string) => {
      // Low terracotta dwarf wall
      addStaticBox(`${idPrefix}_wall`, 0, 0.55, z, boundX * 2, 1.1, 0.38, 'brick', brickFenceMat);
      // Tall outer containment collider so players/grapples never leave the playable arena
      const barrier = this.physics.addStaticBox(
        { x: 0, y: 5.5, z: z + (z > 0 ? 0.25 : -0.25) },
        { x: boundX, y: 5.5, z: 0.2 },
        { kind: 'static', id: `${idPrefix}_barrier`, material: 'metal' }
      );
      staticColliderHandles.push(barrier.handle);

      // Horizontal wrought-iron rails
      addVisualBox(0, 1.4, z, boundX * 2, 0.07, 0.08, ironMat);
      addVisualBox(0, 2.75, z, boundX * 2, 0.08, 0.08, ironMat);

      // Brick pillars every 7m + iron pickets
      for (let x = -boundX; x <= boundX; x += 7) {
        addVisualBox(x, 1.5, z, 0.6, 3.0, 0.6, brickFenceMat, true);
        addVisualBox(x, 3.06, z, 0.72, 0.14, 0.72, limestoneMat, false);
      }
      for (let x = -boundX + 1; x < boundX; x += 1.4) {
        if (Math.abs(x % 7) < 0.5) continue;
        addVisualBox(x, 1.95, z, 0.04, 1.7, 0.04, ironMat);
      }
    };

    const buildFenceRunZ = (x: number, zMin: number, zMax: number, idPrefix: string) => {
      const len = zMax - zMin;
      const cz = (zMin + zMax) * 0.5;
      addStaticBox(`${idPrefix}_wall`, x, 0.55, cz, 0.38, 1.1, len, 'brick', brickFenceMat);
      const barrier = this.physics.addStaticBox(
        { x: x + (x > 0 ? 0.25 : -0.25), y: 5.5, z: cz },
        { x: 0.2, y: 5.5, z: len * 0.5 },
        { kind: 'static', id: `${idPrefix}_barrier`, material: 'metal' }
      );
      staticColliderHandles.push(barrier.handle);

      addVisualBox(x, 1.4, cz, 0.08, 0.07, len, ironMat);
      addVisualBox(x, 2.75, cz, 0.08, 0.08, len, ironMat);

      for (let z = zMin; z <= zMax + 0.1; z += 7) {
        addVisualBox(x, 1.5, z, 0.6, 3.0, 0.6, brickFenceMat, true);
        addVisualBox(x, 3.06, z, 0.72, 0.14, 0.72, limestoneMat, false);
      }
    };

    buildFenceRunX(-boundZ, 'fence_n');
    buildFenceRunX(boundZ, 'fence_s');
    buildFenceRunZ(-boundX, -boundZ, boundZ, 'fence_w');
    // East fence splits cleanly around the East Campus Gate (z ∈ [-9.2, +9.2])
    buildFenceRunZ(boundX, -boundZ, -9.2, 'fence_en');
    buildFenceRunZ(boundX, 9.2, boundZ, 'fence_es');
    // Upper invisible barrier above East Gate arch
    const gateBarrier = this.physics.addStaticBox(
      { x: boundX + 0.25, y: 6.5, z: 0 },
      { x: 0.2, y: 6.5, z: 9.5 },
      { kind: 'static', id: 'gate_upper_barrier', material: 'metal' }
    );
    staticColliderHandles.push(gateBarrier.handle);

    // ========================================================================
    // 5. COVERED BICYCLE SHED (共享单车棚, x = +31, z = -19)
    // ========================================================================
    const shedX = 31.0;
    const shedZ = -19.0;
    const shedPostIds: string[] = [];
    for (const [pi, px, pz] of [
      [0, shedX - 4.6, shedZ - 2.0],
      [1, shedX, shedZ - 2.0],
      [2, shedX + 4.6, shedZ - 2.0],
      [3, shedX - 4.6, shedZ + 2.0],
      [4, shedX + 4.6, shedZ + 2.0],
    ] as const) {
      const pid = addDestructibleProp(
        `bikeshed_post_${pi}`,
        px,
        1.35,
        pz,
        0.18,
        2.7,
        0.18,
        'metal',
        ironMat,
        110
      );
      shedPostIds.push(pid);
    }

    // Destructible metal corrugated canopy roof (drops on anyone hiding inside if posts break!)
    addDestructibleProp(
      'bikeshed_canopy',
      shedX,
      2.78,
      shedZ,
      10.2,
      0.16,
      4.8,
      'metal',
      roofMetalMat,
      165,
      shedPostIds
    );

    // 6 Stylized Campus Shared Bicycles parked neatly under the shed!
    const bikeColors = [0x1ea7fd, 0xf7c927, 0x2ec971, 0x1ea7fd, 0xf7c927, 0x1ea7fd];
    for (let i = 0; i < 6; i++) {
      const bx = shedX - 3.6 + i * 1.44;
      const bikeMat = new THREE.MeshStandardMaterial({
        color: bikeColors[i],
        roughness: 0.38,
        metalness: 0.55,
      });
      // Front & rear wheels
      for (const wz of [-0.52, 0.52]) {
        const wheel = new THREE.Mesh(new THREE.TorusGeometry(0.32, 0.04, 6, 14), ironMat);
        wheel.position.set(bx, 0.34, shedZ + wz);
        wheel.rotation.y = Math.PI * 0.5;
        wheel.castShadow = true;
        group.add(wheel);
      }
      // Frame crossbar & handlebars
      addVisualBox(bx, 0.62, shedZ, 0.06, 0.08, 1.02, bikeMat, true);
      addVisualBox(bx, 0.92, shedZ + 0.45, 0.52, 0.05, 0.05, ironMat);
      addVisualBox(bx, 0.84, shedZ - 0.18, 0.16, 0.07, 0.24, ironMat);
    }

    // Destructible bike rack collider (waist-high cover along the row of bikes)
    addDestructibleProp(
      'bikeshed_rack',
      shedX,
      0.42,
      shedZ,
      8.2,
      0.84,
      1.3,
      'metal',
      ironMat,
      140
    );

    // ========================================================================
    // 6. WALKABLE & GRAPPLEABLE RENOVATION SCAFFOLD (First Teach East Side)
    //    Ramp climbs smoothly from ground (+18.2, 0, -13.4) up to 2F deck (+18.2, 3.8, -19.2)!
    // ========================================================================
    const scafX = 18.2;
    // Steel vertical scaffold poles (rising up to 3F level y = 8.4m)
    for (const [px, pz] of [
      [17.0, -22.2],
      [19.4, -22.2],
      [17.0, -18.4],
      [19.4, -18.4],
    ]) {
      addVisualBox(px, 4.2, pz, 0.1, 8.4, 0.1, ironMat, true);
    }
    // Diagonal X-brace crossbars
    addVisualBox(19.4, 1.9, -20.3, 0.06, 0.08, 3.9, ironMat);
    addVisualBox(19.4, 5.7, -20.3, 0.06, 0.08, 3.9, ironMat);

    // Walkable 2F Scaffold Deck (y = 3.8, x ∈ [16.9, 19.5], z ∈ [-22.3, -18.3])
    addStaticBox('scaffold_deck_2f', scafX, 3.7, -20.3, 2.6, 0.2, 4.0, 'wood', scaffoldPlankMat);
    // Grappleable 3F Scaffold Deck (y = 7.6, flanking 3F East windows!)
    addStaticBox('scaffold_deck_3f', scafX, 7.5, -20.3, 2.6, 0.2, 4.0, 'wood', scaffoldPlankMat);

    // Smooth walkable inclined wooden ramp from ground z = -13.4 -> 2F deck z = -18.3!
    // Run = 4.9m? Let's make run = 6.2m (z = -12.1 -> -18.3) for 3.8m rise -> comfortable 31° ramp!
    const scafRampCol = this.physics.addStaticStairRamp(
      { x: scafX, y: 0.0, z: -12.1 },
      { x: scafX, y: 3.8, z: -18.35 },
      2.2,
      0.22,
      { kind: 'static', id: 'scaffold_ramp', material: 'wood' }
    );
    staticColliderHandles.push(scafRampCol.handle);

    // Visual inclined ramp deck matching exact physics ramp
    const rampLen = Math.hypot(6.25, 3.8);
    const rampAngle = Math.atan2(3.8, 6.25);
    const rampMesh = new THREE.Mesh(
      new THREE.BoxGeometry(2.2, 0.18, rampLen),
      scaffoldPlankMat
    );
    rampMesh.position.set(scafX, 1.82, -15.22);
    rampMesh.rotation.x = rampAngle;
    rampMesh.castShadow = true;
    rampMesh.receiveShadow = true;
    group.add(rampMesh);

    // ========================================================================
    // 7. CAMPUS BULLETIN BOARDS (宣传栏), STONE BENCHES, BOLLARDS & CRATES
    // ========================================================================
    const bulletinCoords: Array<{ x: number; z: number; rotY: number; id: string }> = [
      { id: 'bulletin_nw', x: -15.2, z: -10.8, rotY: 0, },
      { id: 'bulletin_ne', x: 15.2, z: -10.8, rotY: 0, },
      { id: 'bulletin_sw', x: -15.2, z: 10.8, rotY: 0, },
      { id: 'bulletin_east', x: 29.0, z: 7.4, rotY: 0, },
    ];
    for (const b of bulletinCoords) {
      // Base stone plinth + destructible notice display board + glass front
      addDestructibleProp(
        `${b.id}_board`,
        b.x,
        1.2,
        b.z,
        3.2,
        2.1,
        0.24,
        'wood',
        ustcBlueMat,
        115
      );
      addDestructibleProp(
        `${b.id}_glass`,
        b.x,
        1.32,
        b.z + 0.15,
        2.95,
        1.35,
        0.05,
        'glass',
        glassMat,
        18
      );
      addVisualBox(b.x, 2.36, b.z, 3.45, 0.16, 0.55, brickFenceMat, true);
      void b.rotY;
    }

    // 8 Destructible Granite Plaza Benches around Guo Moruo Plaza perimeter
    const benchPositions: Array<[number, number, boolean]> = [
      [-11.0, -5.5, false],
      [11.0, -5.5, false],
      [-11.0, 5.5, false],
      [11.0, 5.5, false],
      [-6.5, -12.8, true],
      [6.5, -12.8, true],
      [-6.5, 12.8, true],
      [6.5, 12.8, true],
    ];
    for (let i = 0; i < benchPositions.length; i++) {
      const [bx, bz, alongX] = benchPositions[i];
      addDestructibleProp(
        `plaza_bench_${i}`,
        bx,
        0.38,
        bz,
        alongX ? 2.4 : 0.72,
        0.76,
        alongX ? 0.72 : 2.4,
        'stone',
        graniteAccentMat,
        165
      );
    }

    // Concrete Tactical Bollards along Plaza/Avenue transition
    for (let i = 0; i < 6; i++) {
      const bz = -10 + i * 4.0;
      addDestructibleProp(`bollard_w_${i}`, -20.5, 0.45, bz, 0.36, 0.9, 0.36, 'concrete', concreteMat, 120);
    }

    // Tactical Wooden Supply Crate Clusters (destructible cover with chunky wood splinters!)
    const crateClusters: Array<[number, number]> = [
      [-15.5, -3.5],
      [15.5, 3.5],
      [-21.2, 16.5],
      [25.0, -7.2],
      [36.5, -6.5],
      [-7.5, -35.8],
    ];
    for (let i = 0; i < crateClusters.length; i++) {
      const [cx, cz] = crateClusters[i];
      addDestructibleProp(`crate_a_${i}`, cx, 0.55, cz, 1.15, 1.1, 1.15, 'wood', woodCrateMat, 65);
      addDestructibleProp(
        `crate_b_${i}`,
        cx + 1.2,
        0.48,
        cz + 0.35,
        0.95,
        0.96,
        0.95,
        'wood',
        woodCrateMat,
        55
      );
    }

    // ========================================================================
    // 8. CLASSIC CAMPUS STREETLAMPS (12 lamps lining avenues & plaza)
    // ========================================================================
    const lampCoords: Array<[number, number]> = [
      [-17.2, -13.5],
      [17.2, -13.5],
      [-17.2, 13.5],
      [17.2, 13.5],
      [-22.2, -28.0],
      [-22.2, -10.0],
      [-22.2, 8.0],
      [-22.2, 26.0],
      [24.0, -5.2],
      [36.0, -5.2],
      [24.0, 5.2],
      [36.0, 5.2],
    ];
    for (let i = 0; i < lampCoords.length; i++) {
      const [lx, lz] = lampCoords[i];
      const pole = new THREE.Mesh(new THREE.CylinderGeometry(0.06, 0.1, 4.6, 7), ironMat);
      pole.position.set(lx, 2.3, lz);
      pole.castShadow = true;
      group.add(pole);

      const globe = new THREE.Mesh(new THREE.SphereGeometry(0.24, 10, 8), lampGlowMat);
      globe.position.set(lx, 4.72, lz);
      group.add(globe);

      const cap = new THREE.Mesh(new THREE.ConeGeometry(0.32, 0.18, 8), ironMat);
      cap.position.set(lx, 4.98, lz);
      group.add(cap);

      const col = this.physics.addStaticCylinder(
        { x: lx, y: 2.3, z: lz },
        2.3,
        0.12,
        { kind: 'static', id: `lamp_${i}`, material: 'metal' },
        { collisionGroups: COLLISION_PRESETS.PROP }
      );
      staticColliderHandles.push(col.handle);
    }

    return { group, staticColliderHandles };
  }
}
