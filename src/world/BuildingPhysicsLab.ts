import * as THREE from 'three';
import {
  COLLISION_PRESETS,
  FLOOR_HEIGHT,
  INTERIOR_WALL_THICKNESS,
  MATERIALS,
  PARAPET_HEIGHT,
  SLAB_THICKNESS,
  USTC_COLORS,
  WALL_THICKNESS,
  WINDOW_HEIGHT,
  WINDOW_SILL_HEIGHT,
} from '../core/constants';
import type { PhysicsWorld } from '../core/PhysicsWorld';
import type { TextureFactory } from '../core/TextureFactory';
import type {
  DestructiblePiece,
  DestructiblePieceKind,
  IDestructionSystem,
  MaterialType,
} from '../core/types';
import type { BuiltBuildingResult } from './BuildingFirstTeach';

// Physics Lab Building (物理实验楼) exact world coordinates — South side of Guo Moruo Plaza
export const PHYSICS_LAB_BOUNDS = {
  id: 'physics_lab',
  minX: -12.0,
  maxX: 12.0,
  coreMinX: -3.6,
  coreMaxX: 3.6,
  balconyMinX: -10.0,
  balconyMaxX: 10.0,
  balconyMinZ: 14.4,
  minZ: 17.0,
  midZ: 24.4,
  maxZ: 31.0,
  floors: 2,
  roofY: FLOOR_HEIGHT * 2, // 7.6m
} as const;

interface LabPieceParams {
  id: string;
  x: number;
  y: number;
  z: number;
  w: number;
  h: number;
  d: number;
  material: MaterialType;
  matInstance: THREE.Material | THREE.Material[];
  hp?: number;
  isLoadBearing?: boolean;
  supportedByIds?: string[];
  floor?: number;
  kind?: DestructiblePieceKind;
  castShadow?: boolean;
  isProp?: boolean;
}

/**
 * Builds the modern 2-story enterable USTC 物理实验楼 (Physics Lab Building)
 * on the south side of Guo Moruo Plaza (x ∈ [-12, +12], z ∈ [+17, +31]), facing North
 * across a crisp 35m sightline toward 第一教学楼!
 *
 * Features:
 * - Warm concrete structural frame + USTC Blue (#004A99) architectural accents
 * - Huge shatterable North glass curtain-wall bays facing Guo Moruo Plaza
 * - Cantilevered 2F exterior plaza-facing balcony (prime grapple & sniper perch!)
 * - Permanent smooth ramp double-flight concrete stairwell (1F -> 2F -> Rooftop Terrace)
 * - Destructible optical lab benches, server racks, interior walls, wing slabs & parapets!
 */
export function buildPhysicsLabBuilding(
  physics: PhysicsWorld,
  textures: TextureFactory,
  destruction: IDestructionSystem
): BuiltBuildingResult {
  const group = new THREE.Group();
  group.name = 'Building_PhysicsLab';
  const staticColliderHandles: number[] = [];
  let destructibleCount = 0;

  const {
    id: buildingId,
    minX,
    maxX,
    coreMinX,
    coreMaxX,
    balconyMinX,
    balconyMaxX,
    balconyMinZ,
    minZ,
    midZ,
    maxZ,
    roofY,
  } = PHYSICS_LAB_BOUNDS;

  // ==========================================================================
  // SHARED ARCHITECTURAL MATERIALS (Modern Concrete + USTC Blue + Curtain Glass)
  // ==========================================================================
  const concreteMat = textures.createMaterial('concrete', {
    repeatX: 1.8,
    repeatY: 1.5,
    tint: 0xe6e2d9,
  });
  const ustcBlueMat = textures.createMaterial('metal', {
    textureKey: 'concrete',
    repeatX: 2,
    repeatY: 1,
    tint: USTC_COLORS.USTC_BLUE,
  });
  const ustcBlueTrimMat = new THREE.MeshStandardMaterial({
    color: USTC_COLORS.USTC_BLUE,
    roughness: 0.36,
    metalness: 0.42,
  });
  const terrazzoMat = textures.createMaterial('concrete', {
    textureKey: 'terrazzo',
    repeatX: 3,
    repeatY: 3,
    tint: 0xd9dde2,
  });
  const roofMat = textures.createMaterial('concrete', {
    textureKey: 'roof',
    repeatX: 4,
    repeatY: 3,
  });
  const interiorWallMat = textures.createMaterial('concrete', {
    repeatX: 2,
    repeatY: 1.5,
    tint: 0xf4f7fb,
  });
  interiorWallMat.emissive.setHex(0xe8eef5);
  interiorWallMat.emissiveIntensity = 0.15;

  // Clean bright plastered ceiling material for modern USTC Physics Labs
  const ceilingPlasterMat = new THREE.MeshStandardMaterial({
    color: 0xf6f8fc,
    emissive: 0xe7eef6,
    emissiveIntensity: 0.38,
    roughness: 0.88,
    metalness: 0.0,
  });
  const ceilingFixtureHousingMat = new THREE.MeshStandardMaterial({
    color: 0xd6dde6,
    roughness: 0.42,
    metalness: 0.38,
  });
  const ceilingLightMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    emissive: 0xfff8e8,
    emissiveIntensity: 1.55,
    roughness: 0.2,
    metalness: 0.0,
  });
  // Multi-face slab material arrays: +Y (index 2) = floor/roof surface, -Y (index 3) = clean plastered ceiling
  const floorSlabMats: THREE.Material[] = [
    concreteMat,
    concreteMat,
    terrazzoMat,
    ceilingPlasterMat,
    concreteMat,
    concreteMat,
  ];
  const roofSlabMats: THREE.Material[] = [
    concreteMat,
    concreteMat,
    roofMat,
    ceilingPlasterMat,
    concreteMat,
    concreteMat,
  ];
  const curtainGlassMat = textures.createMaterial('glass', {
    tint: 0x6baed6,
    opacity: 0.44,
    doubleSide: true,
  });
  const mullionMat = new THREE.MeshStandardMaterial({
    color: 0x263442,
    roughness: 0.4,
    metalness: 0.65,
  });
  const benchTopMat = textures.createMaterial('stone', {
    textureKey: 'granite_plaza',
    tint: 0x3b4048,
  });
  const serverRackMat = textures.createMaterial('metal', {
    repeatX: 1,
    repeatY: 2,
    tint: 0x323b46,
  });
  const hvacMat = textures.createMaterial('metal', { repeatX: 1, repeatY: 1 });
  const chalkboardMat = new THREE.MeshStandardMaterial({
    map: textures.getTextureSet('chalkboard').map,
    roughness: 0.75,
    metalness: 0.02,
  });
  const laserGlowMat = new THREE.MeshStandardMaterial({
    color: 0x38d6ff,
    emissive: 0x1cb4ff,
    emissiveIntensity: 1.3,
  });

  // ==========================================================================
  // LOCAL BUILDER HELPERS
  // ==========================================================================
  const addStaticBox = (
    id: string,
    x: number,
    y: number,
    z: number,
    w: number,
    h: number,
    d: number,
    material: MaterialType,
    matInstance: THREE.Material | THREE.Material[],
    castShadow = true
  ) => {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), matInstance);
    mesh.position.set(x, y, z);
    mesh.castShadow = castShadow;
    mesh.receiveShadow = true;
    group.add(mesh);

    const col = physics.addStaticBox(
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

  /**
   * Adds a sleek recessed LED/fluorescent ceiling light strip (visual only, zero collider).
   */
  const addCeilingLightStrip = (
    x: number,
    ceilingY: number,
    z: number,
    length: number,
    alongX: boolean
  ) => {
    const w = alongX ? length : 0.24;
    const d = alongX ? 0.24 : length;
    addVisualBox(x, ceilingY - 0.025, z, w + 0.06, 0.05, d + 0.06, ceilingFixtureHousingMat, false);
    addVisualBox(x, ceilingY - 0.055, z, w, 0.03, d, ceilingLightMat, false);
  };

  const addDestructible = (p: LabPieceParams): string => {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(p.w, p.h, p.d), p.matInstance);
    mesh.position.set(p.x, p.y, p.z);
    mesh.castShadow = p.castShadow ?? p.material !== 'glass';
    mesh.receiveShadow = true;
    group.add(mesh);

    const matCfg = MATERIALS[p.material];
    const area = Math.max(p.w * p.h, p.w * p.d, p.h * p.d);
    const maxHp = p.hp ?? Math.max(20, Math.round(area * matCfg.hpPerSqM * 0.62));

    const col = physics.addStaticBox(
      { x: p.x, y: p.y, z: p.z },
      { x: p.w * 0.5, y: p.h * 0.5, z: p.d * 0.5 },
      {
        kind: 'destructible',
        id: p.id,
        destructibleId: p.id,
        material: p.material,
      },
      {
        collisionGroups: p.isProp
          ? COLLISION_PRESETS.PROP
          : COLLISION_PRESETS.STATIC_WORLD,
      }
    );

    const piece: DestructiblePiece = {
      id: p.id,
      buildingId,
      material: p.material,
      hp: maxHp,
      maxHp,
      isLoadBearing: p.isLoadBearing ?? false,
      supportIds: [],
      supportedByIds: p.supportedByIds ? [...p.supportedByIds] : [],
      destroyed: false,
      worldCenter: { x: p.x, y: p.y, z: p.z },
      halfExtents: { x: p.w * 0.5, y: p.h * 0.5, z: p.d * 0.5 },
      mesh,
      colliderHandle: col.handle,
      bodyHandle: null,
      floor: p.floor,
      kind: p.kind,
      damageStage: 0,
    };

    destruction.registerPiece(piece);
    destructibleCount++;
    return p.id;
  };

  /**
   * Tall modern glass curtain-wall bay (low USTC-Blue spandrel + huge shatterable glass panel).
   */
  const addCurtainBayX = (
    prefix: string,
    x0: number,
    x1: number,
    z: number,
    floor: number,
    supports: string[]
  ) => {
    const baseY = floor * FLOOR_HEIGHT;
    const clearH = FLOOR_HEIGHT - SLAB_THICKNESS;
    const w = x1 - x0 - 0.36;
    if (w <= 0.4) return;
    const cx = (x0 + x1) * 0.5;
    const sillH = 0.62;
    const glassH = clearH - sillH - 0.36; // Tall 2.5m panoramic curtain glass!

    const sillId = addDestructible({
      id: `${prefix}_sill`,
      x: cx,
      y: baseY + sillH * 0.5,
      z,
      w,
      h: sillH,
      d: WALL_THICKNESS,
      material: 'concrete',
      matInstance: ustcBlueMat,
      hp: 185,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });

    addDestructible({
      id: `${prefix}_glass`,
      x: cx,
      y: baseY + sillH + glassH * 0.5,
      z,
      w: w - 0.06,
      h: glassH - 0.06,
      d: 0.08,
      material: 'glass',
      matInstance: curtainGlassMat,
      hp: 22,
      supportedByIds: [sillId],
      floor: floor + 1,
      kind: 'window',
      castShadow: false,
    });

    // Sleek dark aluminum curtain-wall mullions
    addVisualBox(cx, baseY + sillH + glassH * 0.5, z, 0.07, glassH, 0.14, mullionMat);
    addVisualBox(cx, baseY + sillH + glassH * 0.55, z, w, 0.06, 0.14, mullionMat);

    // Top header band
    const hdrH = clearH - sillH - glassH;
    addDestructible({
      id: `${prefix}_hdr`,
      x: cx,
      y: baseY + sillH + glassH + hdrH * 0.5,
      z,
      w,
      h: hdrH,
      d: WALL_THICKNESS,
      material: 'concrete',
      matInstance: concreteMat,
      hp: 165,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });
  };

  /**
   * Standard modern window bay along a Z-aligned facade wall (West or East).
   */
  const addSideBayZ = (
    prefix: string,
    x: number,
    z0: number,
    z1: number,
    floor: number,
    supports: string[]
  ) => {
    const baseY = floor * FLOOR_HEIGHT;
    const clearH = FLOOR_HEIGHT - SLAB_THICKNESS;
    const d = z1 - z0 - 0.36;
    if (d <= 0.4) return;
    const cz = (z0 + z1) * 0.5;

    const sillId = addDestructible({
      id: `${prefix}_sill`,
      x,
      y: baseY + WINDOW_SILL_HEIGHT * 0.5,
      z: cz,
      w: WALL_THICKNESS,
      h: WINDOW_SILL_HEIGHT,
      d,
      material: 'concrete',
      matInstance: concreteMat,
      hp: 205,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });

    addDestructible({
      id: `${prefix}_glass`,
      x,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT * 0.5,
      z: cz,
      w: 0.08,
      h: WINDOW_HEIGHT - 0.06,
      d: d - 0.06,
      material: 'glass',
      matInstance: curtainGlassMat,
      hp: 22,
      supportedByIds: [sillId],
      floor: floor + 1,
      kind: 'window',
      castShadow: false,
    });

    const hdrH = clearH - WINDOW_SILL_HEIGHT - WINDOW_HEIGHT;
    addDestructible({
      id: `${prefix}_hdr`,
      x,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT + hdrH * 0.5,
      z: cz,
      w: WALL_THICKNESS,
      h: hdrH,
      d,
      material: 'concrete',
      matInstance: ustcBlueMat,
      hp: 175,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });
  };

  // ==========================================================================
  // 1. 1F TERRAZZO FLOOR FINISH (flush at y = 0.01)
  // ==========================================================================
  addVisualBox(
    0,
    0.01,
    (minZ + maxZ) * 0.5,
    maxX - minX - 0.1,
    0.02,
    maxZ - minZ - 0.1,
    terrazzoMat,
    false
  );

  // ==========================================================================
  // 2. STRUCTURAL GRID, CURTAIN WALLS, FLOOR SLABS & LAB INTERIORS (1F & 2F)
  // ==========================================================================
  // Column X lines: West outer (-12), West mid (-7.8), Core W (-3.6), Core E (+3.6), East mid (+7.8), East outer (+12)
  const colXs = [-12.0, -7.8, -3.6, 3.6, 7.8, 12.0];
  const colZs = [minZ, midZ, maxZ]; // +17.0, +24.4, +31.0
  const colKey = (xi: number, zi: number, f: number) => `pl_col_${xi}_${zi}_f${f}`;
  const clearH = FLOOR_HEIGHT - SLAB_THICKNESS; // 3.48m

  for (let f = 0; f < 2; f++) {
    const baseY = f * FLOOR_HEIGHT;
    const floorNum = f + 1;

    // 2a. Structural Columns
    for (let xi = 0; xi < colXs.length; xi++) {
      for (let zi = 0; zi < colZs.length; zi++) {
        const cx = colXs[xi];
        const cz = colZs[zi];
        const isCoreRear = (xi === 2 || xi === 3) && zi >= 1;

        if (isCoreRear) {
          addStaticBox(
            colKey(xi, zi, f),
            cx,
            baseY + clearH * 0.5,
            cz,
            0.42,
            clearH,
            0.42,
            'concrete',
            concreteMat
          );
        } else {
          addDestructible({
            id: colKey(xi, zi, f),
            x: cx,
            y: baseY + clearH * 0.5,
            z: cz,
            w: 0.42,
            h: clearH,
            d: 0.42,
            material: 'concrete',
            matInstance: concreteMat,
            hp: 400,
            isLoadBearing: true,
            supportedByIds: f > 0 ? [colKey(xi, zi, f - 1)] : [],
            floor: floorNum,
            kind: 'column',
          });
        }
      }
    }

    // 2b. USTC Blue Architectural Horizontal Accent Bands
    const bandY = baseY + FLOOR_HEIGHT - SLAB_THICKNESS * 0.5;
    addVisualBox(0, bandY, minZ - 0.06, maxX - minX + 0.3, SLAB_THICKNESS + 0.06, 0.14, ustcBlueTrimMat);
    addVisualBox(0, bandY, maxZ + 0.06, maxX - minX + 0.3, SLAB_THICKNESS + 0.06, 0.14, ustcBlueTrimMat);
    addVisualBox(minX - 0.06, bandY, (minZ + maxZ) * 0.5, 0.14, SLAB_THICKNESS + 0.06, maxZ - minZ + 0.3, ustcBlueTrimMat);
    addVisualBox(maxX + 0.06, bandY, (minZ + maxZ) * 0.5, 0.14, SLAB_THICKNESS + 0.06, maxZ - minZ + 0.3, ustcBlueTrimMat);

    // 2c. North Facade facing Guo Moruo Plaza (z = +17.0)
    if (f === 0) {
      // 1F: Wide glass curtain-wall bays in West & East wings!
      for (const bi of [0, 1, 3, 4]) {
        addCurtainBayX(
          `pl_n_b${bi}_f0`,
          colXs[bi],
          colXs[bi + 1],
          minZ,
          0,
          [colKey(bi, 0, 0), colKey(bi + 1, 0, 0)]
        );
      }

      // 1F Central Main Entrance Portal: x ∈ [-1.7, +1.7] open (3.4m wide x 2.8m tall!)
      addDestructible({
        id: 'pl_n_core_w_f0',
        x: -2.65,
        y: baseY + clearH * 0.5,
        z: minZ,
        w: 1.55,
        h: clearH,
        d: WALL_THICKNESS,
        material: 'glass',
        matInstance: curtainGlassMat,
        hp: 26,
        floor: 1,
        kind: 'window',
      });
      addDestructible({
        id: 'pl_n_core_e_f0',
        x: 2.65,
        y: baseY + clearH * 0.5,
        z: minZ,
        w: 1.55,
        h: clearH,
        d: WALL_THICKNESS,
        material: 'glass',
        matInstance: curtainGlassMat,
        hp: 26,
        floor: 1,
        kind: 'window',
      });
      addStaticBox(
        'pl_n_core_lintel_f0',
        0,
        baseY + 2.8 + (clearH - 2.8) * 0.5,
        minZ,
        3.6,
        clearH - 2.8,
        WALL_THICKNESS,
        'concrete',
        ustcBlueTrimMat
      );
    } else {
      // 2F North Facade: Outer bays (0 & 4) are tall curtain-wall glass;
      // Inner bays (1 & 3) have wide 2.4m open Balcony Access Doorways onto the cantilevered balcony!
      addCurtainBayX('pl_n_b0_f1', colXs[0], colXs[1], minZ, 1, [colKey(0, 0, 1), colKey(1, 0, 1)]);
      addCurtainBayX('pl_n_b4_f1', colXs[4], colXs[5], minZ, 1, [colKey(4, 0, 1), colKey(5, 0, 1)]);

      // Wide open balcony doors at x ∈ [-6.9, -4.5] (West) and x ∈ [+4.5, +6.9] (East)
      for (const side of ['w', 'e'] as const) {
        const sign = side === 'w' ? -1 : 1;
        addDestructible({
          id: `pl_2f_balcdoor_hdr_${side}`,
          x: sign * 5.7,
          y: baseY + 2.5 + (clearH - 2.5) * 0.5,
          z: minZ,
          w: 3.8,
          h: clearH - 2.5,
          d: WALL_THICKNESS,
          material: 'concrete',
          matInstance: ustcBlueMat,
          hp: 150,
          floor: 2,
          kind: 'wall',
        });
        addDestructible({
          id: `pl_2f_balcdoor_side_${side}`,
          x: sign * 7.25,
          y: baseY + clearH * 0.5,
          z: minZ,
          w: 0.72,
          h: clearH,
          d: WALL_THICKNESS,
          material: 'concrete',
          matInstance: concreteMat,
          hp: 140,
          floor: 2,
          kind: 'wall',
        });
      }

      // 2F Central Lobby panoramic glass overlooking Plaza
      addCurtainBayX('pl_n_core_f1', coreMinX, coreMaxX, minZ, 1, [colKey(2, 0, 1), colKey(3, 0, 1)]);
    }

    // 2d. South Facade (z = +31.0)
    for (const bi of [0, 1, 3, 4]) {
      addCurtainBayX(
        `pl_s_b${bi}_f${f}`,
        colXs[bi],
        colXs[bi + 1],
        maxZ,
        f,
        [colKey(bi, 2, f), colKey(bi + 1, 2, f)]
      );
    }
    // Permanent Stair Core South Wall
    addStaticBox(
      `pl_s_stairwall_f${f}`,
      0,
      baseY + clearH * 0.5,
      maxZ,
      coreMaxX - coreMinX - 0.36,
      clearH,
      WALL_THICKNESS,
      'concrete',
      concreteMat
    );

    // 2e. West & East Exterior Side Walls (x = -12.0, +12.0)
    const zBays: Array<[number, number]> = [
      [17.0, 20.7],
      [20.7, 24.4],
      [24.4, 27.7],
      [27.7, 31.0],
    ];
    for (const side of ['w', 'e'] as const) {
      const sx = side === 'w' ? minX : maxX;
      const colXi = side === 'w' ? 0 : 5;
      for (let zb = 0; zb < zBays.length; zb++) {
        const [z0, z1] = zBays[zb];
        const supZi = zb < 2 ? 0 : 2;
        const supList = [colKey(colXi, 1, f), colKey(colXi, supZi, f)];

        // 1F Bay 1 (z ∈ [20.7, 24.4]) gets wide 2.2m Side Exit Door (z ∈ [21.4, 23.6])!
        if (f === 0 && zb === 1) {
          addDestructible({
            id: `pl_${side}_door_n_f0`,
            x: sx,
            y: baseY + clearH * 0.5,
            z: 21.05,
            w: WALL_THICKNESS,
            h: clearH,
            d: 0.65,
            material: 'concrete',
            matInstance: concreteMat,
            hp: 145,
            floor: 1,
            kind: 'wall',
          });
          addDestructible({
            id: `pl_${side}_door_s_f0`,
            x: sx,
            y: baseY + clearH * 0.5,
            z: 24.0,
            w: WALL_THICKNESS,
            h: clearH,
            d: 0.72,
            material: 'concrete',
            matInstance: concreteMat,
            hp: 145,
            floor: 1,
            kind: 'wall',
          });
          addStaticBox(
            `pl_${side}_door_lintel_f0`,
            sx,
            baseY + 2.5 + (clearH - 2.5) * 0.5,
            22.5,
            WALL_THICKNESS,
            clearH - 2.5,
            2.3,
            'concrete',
            ustcBlueTrimMat
          );
        } else {
          addSideBayZ(`pl_${side}_zb${zb}_f${f}`, sx, z0, z1, f, supList);
        }
      }
    }

    // 2f. Central Core Side Walls (x = -3.6, +3.6)
    // North half [17.0, 24.4]: wide 2.4m Lab Doorway at z ∈ [19.8, 22.2]!
    // South half [24.4, 31.0]: permanent stair shaft walls
    for (const side of ['w', 'e'] as const) {
      const ix = side === 'w' ? coreMinX : coreMaxX;
      const colXi = side === 'w' ? 2 : 3;

      addStaticBox(
        `pl_stairshaft_${side}_f${f}`,
        ix,
        baseY + clearH * 0.5,
        (midZ + maxZ) * 0.5,
        INTERIOR_WALL_THICKNESS,
        clearH,
        maxZ - midZ - 0.36,
        'concrete',
        interiorWallMat
      );

      addDestructible({
        id: `pl_corewall_${side}_n_f${f}`,
        x: ix,
        y: baseY + clearH * 0.5,
        z: 18.4,
        w: INTERIOR_WALL_THICKNESS,
        h: clearH,
        d: 2.5,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 165,
        supportedByIds: [colKey(colXi, 0, f)],
        floor: floorNum,
        kind: 'wall',
      });
      addDestructible({
        id: `pl_corewall_${side}_s_f${f}`,
        x: ix,
        y: baseY + clearH * 0.5,
        z: 23.3,
        w: INTERIOR_WALL_THICKNESS,
        h: clearH,
        d: 2.1,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 165,
        supportedByIds: [colKey(colXi, 1, f)],
        floor: floorNum,
        kind: 'wall',
      });
      addDestructible({
        id: `pl_corewall_${side}_hdr_f${f}`,
        x: ix,
        y: baseY + 2.5 + (clearH - 2.5) * 0.5,
        z: 21.0,
        w: INTERIOR_WALL_THICKNESS,
        h: clearH - 2.5,
        d: 2.4,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 100,
        floor: floorNum,
        kind: 'wall',
      });

      // Lab Room Door Plaque (104/103, 203/204)
      const roomNum = f === 0 ? (side === 'w' ? '104' : '103') : side === 'w' ? '203' : '204';
      const subtitle =
        f === 0
          ? side === 'w'
            ? '光学实验室'
            : '电磁实验室'
          : side === 'w'
            ? '量子物理实验'
            : '计算物理实验室';
      const roomSignMat = new THREE.MeshStandardMaterial({
        map: textures.getRoomSignTexture(roomNum, subtitle),
        roughness: 0.4,
        metalness: 0.2,
      });
      const plaque = new THREE.Mesh(new THREE.PlaneGeometry(0.68, 0.34), roomSignMat);
      plaque.position.set(ix + (side === 'w' ? 0.11 : -0.11), baseY + 1.92, 19.0);
      plaque.rotation.y = side === 'w' ? Math.PI * 0.5 : -Math.PI * 0.5;
      group.add(plaque);
    }

    // 2g. Floor Slab ABOVE this floor (2F slab at y = 3.8, Roof Terrace at y = 7.6)
    const slabTopY = (f + 1) * FLOOR_HEIGHT;
    const slabCenterY = slabTopY - SLAB_THICKNESS * 0.5;
    const ceilingY = slabTopY - SLAB_THICKNESS;
    const isRoof = f === 1;
    const slabMat = isRoof ? roofSlabMats : floorSlabMats;

    // Permanent Central Core North Lobby slab (z ∈ [17.0, 24.6])
    addStaticBox(
      `pl_coreslab_f${f + 1}`,
      0,
      slabCenterY,
      20.8,
      coreMaxX - coreMinX,
      SLAB_THICKNESS,
      7.6,
      'concrete',
      slabMat
    );

    // Sleek emissive fluorescent ceiling light strips across lobby & West/East physics labs
    addCeilingLightStrip(-1.5, ceilingY, 20.6, 3.4, false);
    addCeilingLightStrip(1.5, ceilingY, 20.6, 3.4, false);
    for (const sideSign of [-1, 1]) {
      addCeilingLightStrip(sideSign * 7.8, ceilingY, 20.4, 3.2, true);
      addCeilingLightStrip(sideSign * 7.8, ceilingY, 25.6, 3.2, true);
      addCeilingLightStrip(sideSign * 7.8, ceilingY, 28.8, 2.6, true);
    }

    // Modular Destructible Wing Floor Slabs (2x2 per wing -> 8 modular slabs per level!)
    const wingBayIndices = [0, 1, 3, 4];
    const zSpans: Array<{ z0: number; z1: number; ziA: number; ziB: number }> = [
      { z0: minZ, z1: midZ, ziA: 0, ziB: 1 },
      { z0: midZ, z1: maxZ, ziA: 1, ziB: 2 },
    ];
    for (const bi of wingBayIndices) {
      const sx0 = colXs[bi];
      const sx1 = colXs[bi + 1];
      for (let zs = 0; zs < zSpans.length; zs++) {
        const span = zSpans[zs];
        addDestructible({
          id: `pl_slab_b${bi}_z${zs}_f${f + 1}`,
          x: (sx0 + sx1) * 0.5,
          y: slabCenterY,
          z: (span.z0 + span.z1) * 0.5,
          w: sx1 - sx0 - 0.04,
          h: SLAB_THICKNESS,
          d: span.z1 - span.z0 - 0.04,
          material: 'concrete',
          matInstance: slabMat,
          hp: isRoof ? 350 : 300,
          supportedByIds: [
            colKey(bi, span.ziA, f),
            colKey(bi + 1, span.ziA, f),
            colKey(bi, span.ziB, f),
            colKey(bi + 1, span.ziB, f),
          ],
          floor: floorNum + 1,
          kind: isRoof ? 'roof' : 'slab',
        });
      }
    }

    // 2h. Interior Lab Furnishings (Optical Lab Benches, Server Racks & Chalkboards!)
    for (const side of ['w', 'e'] as const) {
      const sign = side === 'w' ? -1 : 1;

      // Chalkboard / whiteboard on South interior wall
      const board = new THREE.Mesh(new THREE.BoxGeometry(3.6, 1.4, 0.08), chalkboardMat);
      board.position.set(sign * 7.8, baseY + 1.68, maxZ - 0.22);
      group.add(board);

      // 2 Destructible Optical Lab Benches (solid granite/steel tactical crouch cover)
      for (let bi = 0; bi < 2; bi++) {
        const bz = 20.4 + bi * 5.2;
        addDestructible({
          id: `pl_bench_${side}_${bi}_f${f}`,
          x: sign * 7.8,
          y: baseY + 0.44,
          z: bz,
          w: 2.6,
          h: 0.88,
          d: 1.05,
          material: 'stone',
          matInstance: benchTopMat,
          hp: 135,
          floor: floorNum,
          kind: 'prop',
          isProp: true,
        });
        // Optical rail / laser emitter accent visual
        addVisualBox(sign * 7.8, baseY + 0.96, bz, 1.4, 0.14, 0.22, mullionMat);
        addVisualBox(sign * 7.1, baseY + 1.02, bz, 0.14, 0.12, 0.12, laserGlowMat);
      }

      // Tall Destructible Server Rack against rear corner wall
      addDestructible({
        id: `pl_server_${side}_f${f}`,
        x: sign * 10.6,
        y: baseY + 1.05,
        z: 29.5,
        w: 1.1,
        h: 2.1,
        d: 0.95,
        material: 'metal',
        matInstance: serverRackMat,
        hp: 185,
        floor: floorNum,
        kind: 'prop',
        isProp: true,
      });
      addVisualBox(sign * 10.6, baseY + 1.65, 29.0, 0.72, 0.08, 0.04, laserGlowMat);
    }
  }

  // 1F Lobby Lab Directory Kiosk (waist-high cover right inside North lobby)
  addDestructible({
    id: 'pl_1f_kiosk',
    x: 0,
    y: 0.62,
    z: 21.6,
    w: 2.2,
    h: 1.24,
    d: 0.65,
    material: 'metal',
    matInstance: ustcBlueMat,
    hp: 150,
    floor: 1,
    kind: 'prop',
    isProp: true,
  });

  // ==========================================================================
  // 3. CANTILEVERED 2F PLAZA-FACING EXTERIOR BALCONY (y = 3.8m, z ∈ [14.4, 17.0])
  //    Prime grapple & sniper perch directly facing Guo Moruo Plaza & 第一教学楼!
  // ==========================================================================
  const balcDepth = minZ - balconyMinZ; // 2.6m
  const balcCenterZ = (balconyMinZ + minZ) * 0.5;

  // 4 sleek concrete colonnade columns supporting the 2F balcony (wide central entrance stays clear!)
  const balcColXs = [-9.6, -4.1, 4.1, 9.6];
  const balcColIds: string[] = [];
  for (let i = 0; i < balcColXs.length; i++) {
    const cid = addDestructible({
      id: `pl_balc_col_${i}`,
      x: balcColXs[i],
      y: 1.74,
      z: balconyMinZ + 0.25,
      w: 0.42,
      h: 3.48,
      d: 0.42,
      material: 'concrete',
      matInstance: concreteMat,
      hp: 360,
      isLoadBearing: true,
      floor: 1,
      kind: 'column',
    });
    balcColIds.push(cid);
  }

  // Walkable 2F Balcony Deck (permanent so grappling onto balcony stays dependable!)
  addStaticBox(
    'pl_2f_balcony_deck',
    0,
    FLOOR_HEIGHT - SLAB_THICKNESS * 0.5,
    balcCenterZ,
    balconyMaxX - balconyMinX,
    SLAB_THICKNESS,
    balcDepth,
    'concrete',
    terrazzoMat
  );

  // Destructible Balcony Parapet / Glass Railing along North edge (z = +14.5)
  const railH = 1.05;
  for (let i = 0; i < 5; i++) {
    const rx0 = balconyMinX + i * 4.0;
    const rx1 = rx0 + 4.0;
    const rx = (rx0 + rx1) * 0.5;

    // Lower USTC Blue concrete kickplate (supported by underlying colonnade columns)
    const nearCol = balcColIds[Math.min(balcColIds.length - 1, Math.floor((i * balcColIds.length) / 5))];
    addDestructible({
      id: `pl_balc_rail_base_${i}`,
      x: rx,
      y: FLOOR_HEIGHT + 0.28,
      z: balconyMinZ + 0.12,
      w: 3.92,
      h: 0.56,
      d: 0.2,
      material: 'concrete',
      matInstance: ustcBlueMat,
      hp: 155,
      supportedByIds: [nearCol],
      floor: 2,
      kind: 'parapet',
    });
    // Upper shatterable safety glass panel
    addDestructible({
      id: `pl_balc_rail_glass_${i}`,
      x: rx,
      y: FLOOR_HEIGHT + 0.8,
      z: balconyMinZ + 0.12,
      w: 3.88,
      h: 0.48,
      d: 0.06,
      material: 'glass',
      matInstance: curtainGlassMat,
      hp: 18,
      floor: 2,
      kind: 'window',
      castShadow: false,
    });
  }
  // Balcony West & East side railings
  for (const side of ['w', 'e'] as const) {
    const bx = side === 'w' ? balconyMinX + 0.12 : balconyMaxX - 0.12;
    addDestructible({
      id: `pl_balc_rail_${side}`,
      x: bx,
      y: FLOOR_HEIGHT + railH * 0.5,
      z: balcCenterZ,
      w: 0.2,
      h: railH,
      d: balcDepth - 0.1,
      material: 'concrete',
      matInstance: ustcBlueMat,
      hp: 140,
      floor: 2,
      kind: 'parapet',
    });
  }

  // ==========================================================================
  // 4. PERMANENT DOUBLE-FLIGHT SMOOTH STAIRWELL (1F -> 2F -> ROOFTOP TERRACE)
  // ==========================================================================
  const stairWidth = 2.6;
  const flightZStart = 24.6;
  const flightZEnd = 28.6; // 4.0m run for 1.9m rise -> smooth 25.4° slope!

  for (let f = 0; f < 2; f++) {
    const baseY = f * FLOOR_HEIGHT;
    const midY = baseY + FLOOR_HEIGHT * 0.5;
    const topY = baseY + FLOOR_HEIGHT;

    // Flight A (West lane x = -1.8): rises SOUTH from baseY to midY
    const rampA = physics.addStaticStairRamp(
      { x: -1.8, y: baseY, z: flightZStart - 0.08 },
      { x: -1.8, y: midY, z: flightZEnd + 0.08 },
      stairWidth,
      0.26,
      { kind: 'static', id: `pl_stair_a_f${f}`, material: 'concrete' }
    );
    staticColliderHandles.push(rampA.handle);

    const steps = 10;
    const stepRise = (midY - baseY) / steps;
    const stepRun = (flightZEnd - flightZStart) / steps;
    for (let s = 0; s < steps; s++) {
      addVisualBox(
        -1.8,
        baseY + (s + 0.5) * stepRise,
        flightZStart + (s + 0.5) * stepRun,
        stairWidth,
        stepRise + 0.08,
        stepRun + 0.04,
        concreteMat,
        true
      );
    }

    // Mid-Landing (x ∈ [-3.4, +3.4], z ∈ [28.6, 30.8], top at midY)
    addStaticBox(
      `pl_stair_mid_f${f}`,
      0,
      midY - 0.14,
      29.7,
      6.8,
      0.28,
      2.2,
      'concrete',
      floorSlabMats
    );
    // Stairwell fluorescent ceiling strip flush under next mid-landing or penthouse ceiling
    const landingCeilingY = f < 1 ? topY + 1.62 : roofY + 2.85;
    addCeilingLightStrip(0, landingCeilingY, 29.7, 3.0, true);

    // Flight B (East lane x = +1.8): rises NORTH from midY to topY
    const rampB = physics.addStaticStairRamp(
      { x: 1.8, y: midY, z: flightZEnd + 0.08 },
      { x: 1.8, y: topY, z: flightZStart - 0.08 },
      stairWidth,
      0.26,
      { kind: 'static', id: `pl_stair_b_f${f}`, material: 'concrete' }
    );
    staticColliderHandles.push(rampB.handle);

    for (let s = 0; s < steps; s++) {
      addVisualBox(
        1.8,
        midY + (s + 0.5) * stepRise,
        flightZEnd - (s + 0.5) * stepRun,
        stairWidth,
        stepRise + 0.08,
        stepRun + 0.04,
        concreteMat,
        true
      );
    }

    // Center divider wall
    addStaticBox(
      `pl_stair_spine_f${f}`,
      0,
      baseY + FLOOR_HEIGHT * 0.5,
      (flightZStart + flightZEnd) * 0.5,
      0.24,
      FLOOR_HEIGHT,
      flightZEnd - flightZStart + 0.2,
      'concrete',
      ustcBlueMat
    );
  }

  // ==========================================================================
  // 5. ROOFTOP TERRACE PENTHOUSE, SIGNAGE, PARAPETS & SOLAR/HVAC COVER (y = 7.6m)
  // ==========================================================================
  const pentH = 2.85;
  const pentZFront = 22.8;
  const pentDepth = maxZ - pentZFront; // 8.2m
  const pentCenterZ = (pentZFront + maxZ) * 0.5;

  addStaticBox(
    'pl_pent_w',
    coreMinX,
    roofY + pentH * 0.5,
    pentCenterZ,
    WALL_THICKNESS,
    pentH,
    pentDepth,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'pl_pent_e',
    coreMaxX,
    roofY + pentH * 0.5,
    pentCenterZ,
    WALL_THICKNESS,
    pentH,
    pentDepth,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'pl_pent_s',
    0,
    roofY + pentH * 0.5,
    maxZ,
    coreMaxX - coreMinX,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );
  // Penthouse North face with wide 3.0m open doorway (x ∈ [-1.5, +1.5]) onto Rooftop Terrace!
  addStaticBox(
    'pl_pent_nw',
    -2.55,
    roofY + pentH * 0.5,
    pentZFront,
    2.1,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'pl_pent_ne',
    2.55,
    roofY + pentH * 0.5,
    pentZFront,
    2.1,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'pl_pent_hdr',
    0,
    roofY + 2.6,
    pentZFront,
    3.0,
    0.5,
    WALL_THICKNESS,
    'concrete',
    ustcBlueTrimMat
  );
  addStaticBox(
    'pl_pent_roof',
    0,
    roofY + pentH + 0.16,
    pentCenterZ,
    coreMaxX - coreMinX + 0.5,
    0.32,
    pentDepth + 0.5,
    'concrete',
    roofSlabMats
  );
  addCeilingLightStrip(0, roofY + pentH, 25.0, 2.8, true);

  // Iconic "物理实验楼" Architectural Signs (North Rooftop Fascia + Entrance Header)
  const labSignMat = new THREE.MeshStandardMaterial({
    map: textures.getSignTexture('physics_lab'),
    roughness: 0.34,
    metalness: 0.28,
  });
  const roofSign = new THREE.Mesh(new THREE.BoxGeometry(6.2, 1.45, 0.16), labSignMat);
  roofSign.position.set(0, roofY + 1.55, minZ - 0.14);
  roofSign.rotation.y = Math.PI; // Faces North (-Z) toward Guo Moruo Plaza!
  roofSign.castShadow = true;
  group.add(roofSign);

  const entrySign = new THREE.Mesh(new THREE.BoxGeometry(3.8, 0.9, 0.12), labSignMat);
  entrySign.position.set(0, 4.35, balconyMinZ - 0.12);
  entrySign.rotation.y = Math.PI;
  group.add(entrySign);

  // Destructible Concrete / USTC-Blue Rooftop Parapet Walls (1.1m tall)
  const paraY = roofY + PARAPET_HEIGHT * 0.5;
  // North parapet (6 segments)
  for (let i = 0; i < 6; i++) {
    const px0 = minX + i * 4.0;
    const px1 = px0 + 4.0;
    const ci = Math.min(5, i);
    addDestructible({
      id: `pl_para_n_${i}`,
      x: (px0 + px1) * 0.5,
      y: paraY,
      z: minZ,
      w: 3.96,
      h: PARAPET_HEIGHT,
      d: WALL_THICKNESS,
      material: 'concrete',
      matInstance: i === 2 || i === 3 ? ustcBlueMat : concreteMat,
      hp: 195,
      supportedByIds: [colKey(ci, 0, 1)],
      floor: 3,
      kind: 'parapet',
    });
  }
  // South parapet (flanking penthouse)
  for (const [idx, x0, x1, ci] of [
    [0, -12.0, -7.8, 0],
    [1, -7.8, -3.6, 1],
    [2, 3.6, 7.8, 4],
    [3, 7.8, 12.0, 5],
  ] as const) {
    addDestructible({
      id: `pl_para_s_${idx}`,
      x: (x0 + x1) * 0.5,
      y: paraY,
      z: maxZ,
      w: x1 - x0 - 0.04,
      h: PARAPET_HEIGHT,
      d: WALL_THICKNESS,
      material: 'concrete',
      matInstance: concreteMat,
      hp: 195,
      supportedByIds: [colKey(ci, 2, 1)],
      floor: 3,
      kind: 'parapet',
    });
  }
  // West & East parapets (4 segments each)
  for (const side of ['w', 'e'] as const) {
    const sx = side === 'w' ? minX : maxX;
    const ci = side === 'w' ? 0 : 5;
    for (let i = 0; i < 4; i++) {
      const pz0 = minZ + i * 3.5;
      const pz1 = pz0 + 3.5;
      addDestructible({
        id: `pl_para_${side}_${i}`,
        x: sx,
        y: paraY,
        z: (pz0 + pz1) * 0.5,
        w: WALL_THICKNESS,
        h: PARAPET_HEIGHT,
        d: 3.46,
        material: 'concrete',
        matInstance: concreteMat,
        hp: 195,
        supportedByIds: [colKey(ci, i < 2 ? 0 : 2, 1)],
        floor: 3,
        kind: 'parapet',
      });
    }
  }

  // Rooftop Tactical Cover: Metal HVAC Unit + Physics Roof Sensor Array / Dish
  addDestructible({
    id: 'pl_roof_hvac_w',
    x: -7.8,
    y: roofY + 0.8,
    z: 27.2,
    w: 2.4,
    h: 1.6,
    d: 1.8,
    material: 'metal',
    matInstance: hvacMat,
    hp: 250,
    floor: 3,
    kind: 'prop',
    isProp: true,
  });
  addDestructible({
    id: 'pl_roof_hvac_e',
    x: 7.8,
    y: roofY + 0.8,
    z: 27.2,
    w: 2.4,
    h: 1.6,
    d: 1.8,
    material: 'metal',
    matInstance: hvacMat,
    hp: 250,
    floor: 3,
    kind: 'prop',
    isProp: true,
  });

  // Stylized scientific radar / satellite dish atop the penthouse
  const dishPedestal = new THREE.Mesh(
    new THREE.CylinderGeometry(0.18, 0.28, 1.4, 8),
    mullionMat
  );
  dishPedestal.position.set(-1.8, roofY + pentH + 1.0, 28.0);
  group.add(dishPedestal);

  const dishBowl = new THREE.Mesh(
    new THREE.SphereGeometry(1.15, 14, 10, 0, Math.PI * 2, 0, Math.PI * 0.42),
    new THREE.MeshStandardMaterial({
      color: 0xe8edf3,
      roughness: 0.35,
      metalness: 0.35,
      side: THREE.DoubleSide,
    })
  );
  dishBowl.position.set(-1.8, roofY + pentH + 2.0, 28.0);
  dishBowl.rotation.x = -0.75;
  dishBowl.rotation.z = 0.25;
  dishBowl.castShadow = true;
  group.add(dishBowl);

  return {
    group,
    staticColliderHandles,
    destructibleCount,
  };
}
