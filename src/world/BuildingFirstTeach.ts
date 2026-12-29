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

export interface BuiltBuildingResult {
  group: THREE.Group;
  staticColliderHandles: number[];
  destructibleCount: number;
}

// First Teaching Building (第一教学楼) exact world coordinates
export const FIRST_TEACH_BOUNDS = {
  id: 'first_teach',
  minX: -16.5,
  maxX: 16.5,
  coreMinX: -4.5,
  coreMaxX: 4.5,
  minZ: -34.0,
  midZ: -26.0,
  maxZ: -18.0,
  porticoMaxZ: -14.2,
  floors: 3,
  roofY: FLOOR_HEIGHT * 3, // 11.4m
} as const;

interface PieceParams {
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
 * Builds the iconic 3-story enterable USTC 第一教学楼 (First Teaching Building)
 * on the north side of Guo Moruo Plaza (x ∈ [-16.5, +16.5], z ∈ [-34, -18]).
 *
 * Features:
 * - Warm terracotta brick modular panels, precast concrete floor bands & grand portico
 * - Iconic `第一教学楼` plaques & `红专并进 理实交融` 1F lobby motto wall
 * - 100% enterable via wide south portico + east/west side exits + classroom doorways
 * - Permanent central double-flight smooth ramp stairwell (1F -> 2F -> 3F -> Rooftop)
 * - Destructible exterior facades, shatterable windows, interior partitions, wing floor slabs,
 *   desks, chalkboards, and rooftop parapets with cascading load-bearing collapses!
 */
export function buildFirstTeachingBuilding(
  physics: PhysicsWorld,
  textures: TextureFactory,
  destruction: IDestructionSystem
): BuiltBuildingResult {
  const group = new THREE.Group();
  group.name = 'Building_FirstTeach';
  const staticColliderHandles: number[] = [];
  let destructibleCount = 0;

  const {
    id: buildingId,
    minX,
    maxX,
    coreMinX,
    coreMaxX,
    minZ,
    midZ,
    maxZ,
    porticoMaxZ,
    roofY,
  } = FIRST_TEACH_BOUNDS;

  // ==========================================================================
  // SHARED ARCHITECTURAL MATERIALS (cached via TextureFactory)
  // ==========================================================================
  const brickMat = textures.createMaterial('brick', { repeatX: 2, repeatY: 1.4 });
  const brickSillMat = textures.createMaterial('brick', { repeatX: 2, repeatY: 0.65 });
  const brickParapetMat = textures.createMaterial('brick', { repeatX: 2.2, repeatY: 0.75 });
  const concreteMat = textures.createMaterial('concrete', { repeatX: 1.5, repeatY: 1.5 });
  const concreteBandMat = textures.createMaterial('concrete', {
    repeatX: 6,
    repeatY: 0.4,
    tint: USTC_COLORS.LIMESTONE_TRIM,
  });
  const concreteSlabMat = textures.createMaterial('concrete', {
    textureKey: 'terrazzo',
    repeatX: 3,
    repeatY: 3,
  });
  const roofMembraneMat = textures.createMaterial('concrete', {
    textureKey: 'roof',
    repeatX: 4,
    repeatY: 3,
  });
  const interiorWallMat = textures.createMaterial('concrete', {
    repeatX: 2,
    repeatY: 1.5,
    tint: 0xf4f1ea,
  });
  interiorWallMat.emissive.setHex(0xede8dc);
  interiorWallMat.emissiveIntensity = 0.14;

  // Clean light plastered ceiling material (prevents brown/dark undersides in shadowed rooms!)
  const ceilingPlasterMat = new THREE.MeshStandardMaterial({
    color: 0xf7f5ef,
    emissive: 0xeeeae0,
    emissiveIntensity: 0.36,
    roughness: 0.9,
    metalness: 0.0,
  });
  // Sleek USTC classroom/corridor fluorescent ceiling light strips
  const ceilingFixtureHousingMat = new THREE.MeshStandardMaterial({
    color: 0xd9dde2,
    roughness: 0.45,
    metalness: 0.35,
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
    concreteSlabMat,
    ceilingPlasterMat,
    concreteMat,
    concreteMat,
  ];
  const roofSlabMats: THREE.Material[] = [
    concreteMat,
    concreteMat,
    roofMembraneMat,
    ceilingPlasterMat,
    concreteMat,
    concreteMat,
  ];
  const windowGlassMat = textures.createMaterial('glass', {
    opacity: 0.4,
    doubleSide: true,
  });
  const frameMat = new THREE.MeshStandardMaterial({
    color: USTC_COLORS.WINDOW_FRAME,
    roughness: 0.48,
    metalness: 0.55,
  });
  const stairSteelMat = new THREE.MeshStandardMaterial({
    color: 0x3b444f,
    roughness: 0.4,
    metalness: 0.72,
  });
  const deskWoodMat = textures.createMaterial('wood', {
    repeatX: 1,
    repeatY: 1,
    tint: 0xc29568,
  });
  const lecternWoodMat = textures.createMaterial('wood', {
    repeatX: 1,
    repeatY: 1,
    tint: 0x8f5b34,
  });
  const metalHvacMat = textures.createMaterial('metal', { repeatX: 1, repeatY: 1 });
  const mottoStoneMat = textures.createMaterial('stone', {
    textureKey: 'granite_plaza',
    tint: 0x7c2525,
  });
  const chalkboardMat = new THREE.MeshStandardMaterial({
    map: textures.getTextureSet('chalkboard').map,
    roughness: 0.75,
    metalness: 0.02,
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
   * Adds a sleek recessed fluorescent ceiling light strip (visual only, zero physics collider).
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

  const addDestructible = (p: PieceParams): string => {
    const mesh = new THREE.Mesh(new THREE.BoxGeometry(p.w, p.h, p.d), p.matInstance);
    mesh.position.set(p.x, p.y, p.z);
    mesh.castShadow = p.castShadow ?? p.material !== 'glass';
    mesh.receiveShadow = true;
    group.add(mesh);

    const matCfg = MATERIALS[p.material];
    const area = Math.max(p.w * p.h, p.w * p.d, p.h * p.d);
    const maxHp = p.hp ?? Math.max(20, Math.round(area * matCfg.hpPerSqM * 0.65));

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
   * Builds a modular framed window bay (terracotta lower sill + shatterable glass + upper header)
   * along an X-aligned facade wall (North or South).
   */
  const addWindowBayX = (
    prefix: string,
    x0: number,
    x1: number,
    z: number,
    floor: number,
    supports: string[]
  ) => {
    const baseY = floor * FLOOR_HEIGHT;
    const clearH = FLOOR_HEIGHT - SLAB_THICKNESS; // 3.48m
    const w = x1 - x0 - 0.36; // Leave space for flanking 0.42m columns
    if (w <= 0.4) return;
    const cx = (x0 + x1) * 0.5;

    // Lower terracotta sill wall (0 -> 0.95m)
    const sillId = addDestructible({
      id: `${prefix}_sill`,
      x: cx,
      y: baseY + WINDOW_SILL_HEIGHT * 0.5,
      z,
      w,
      h: WINDOW_SILL_HEIGHT,
      d: WALL_THICKNESS,
      material: 'brick',
      matInstance: brickSillMat,
      hp: 195,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });

    // Shatterable glass window pane (0.95m -> 2.60m)
    addDestructible({
      id: `${prefix}_glass`,
      x: cx,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT * 0.5,
      z,
      w: w - 0.08,
      h: WINDOW_HEIGHT - 0.08,
      d: 0.07,
      material: 'glass',
      matInstance: windowGlassMat,
      hp: 20,
      supportedByIds: [sillId],
      floor: floor + 1,
      kind: 'window',
      castShadow: false,
    });

    // Crisp dark architectural window frame mullions (visual only, slim)
    addVisualBox(cx, baseY + WINDOW_SILL_HEIGHT + 0.03, z, w, 0.06, 0.14, frameMat);
    addVisualBox(
      cx,
      baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT - 0.03,
      z,
      w,
      0.06,
      0.14,
      frameMat
    );
    addVisualBox(
      cx,
      baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT * 0.5,
      z,
      0.06,
      WINDOW_HEIGHT,
      0.12,
      frameMat
    );

    // Upper terracotta brick spandrel header (2.60m -> 3.48m)
    const headerH = clearH - (WINDOW_SILL_HEIGHT + WINDOW_HEIGHT);
    addDestructible({
      id: `${prefix}_hdr`,
      x: cx,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT + headerH * 0.5,
      z,
      w,
      h: headerH,
      d: WALL_THICKNESS,
      material: 'brick',
      matInstance: brickSillMat,
      hp: 180,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });
  };

  /**
   * Builds a modular window bay along a Z-aligned facade wall (West or East).
   */
  const addWindowBayZ = (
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
      material: 'brick',
      matInstance: brickSillMat,
      hp: 195,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });

    addDestructible({
      id: `${prefix}_glass`,
      x,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT * 0.5,
      z: cz,
      w: 0.07,
      h: WINDOW_HEIGHT - 0.08,
      d: d - 0.08,
      material: 'glass',
      matInstance: windowGlassMat,
      hp: 20,
      supportedByIds: [sillId],
      floor: floor + 1,
      kind: 'window',
      castShadow: false,
    });

    addVisualBox(x, baseY + WINDOW_SILL_HEIGHT + 0.03, cz, 0.14, 0.06, d, frameMat);
    addVisualBox(
      x,
      baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT - 0.03,
      cz,
      0.14,
      0.06,
      d,
      frameMat
    );

    const headerH = clearH - (WINDOW_SILL_HEIGHT + WINDOW_HEIGHT);
    addDestructible({
      id: `${prefix}_hdr`,
      x,
      y: baseY + WINDOW_SILL_HEIGHT + WINDOW_HEIGHT + headerH * 0.5,
      z: cz,
      w: WALL_THICKNESS,
      h: headerH,
      d,
      material: 'brick',
      matInstance: brickSillMat,
      hp: 180,
      supportedByIds: supports,
      floor: floor + 1,
      kind: 'wall',
    });
  };

  // ==========================================================================
  // 1. GROUND FLOOR TERRAZZO FINISH (flush at y = 0.01, zero step lip!)
  // ==========================================================================
  addVisualBox(
    0,
    0.01,
    (minZ + maxZ) * 0.5,
    maxX - minX - 0.1,
    0.02,
    maxZ - minZ - 0.1,
    concreteSlabMat,
    false
  );

  // ==========================================================================
  // 2. GRAND SOUTH ENTRANCE PORTICO + USTC SIGNAGE & 1F MOTTO WALL
  // ==========================================================================
  const porticoDepth = porticoMaxZ - maxZ; // 3.8m
  const porticoCenterZ = (maxZ + porticoMaxZ) * 0.5;

  // Low granite portico apron visual flanking the wide entrance
  addVisualBox(0, 0.015, porticoCenterZ, 10.6, 0.03, porticoDepth, concreteBandMat, false);

  // 4 stately portico columns (wide 4.4m clear lane in the center!)
  const porticoColXs = [-4.6, -2.5, 2.5, 4.6];
  const porticoColIds: string[] = [];
  for (let i = 0; i < porticoColXs.length; i++) {
    const px = porticoColXs[i];
    const cid = addDestructible({
      id: `ft_portico_col_${i}`,
      x: px,
      y: 1.75,
      z: porticoMaxZ - 0.35,
      w: 0.48,
      h: 3.5,
      d: 0.48,
      material: 'concrete',
      matInstance: concreteBandMat,
      hp: 360,
      isLoadBearing: true,
      floor: 1,
      kind: 'column',
    });
    porticoColIds.push(cid);
  }

  // Portico overhead concrete canopy slab (y = 3.50..3.92)
  addDestructible({
    id: 'ft_portico_canopy',
    x: 0,
    y: 3.72,
    z: porticoCenterZ,
    w: 10.6,
    h: 0.42,
    d: porticoDepth + 0.2,
    material: 'concrete',
    matInstance: concreteBandMat,
    hp: 460,
    supportedByIds: porticoColIds,
    floor: 1,
    kind: 'roof',
  });

  // Iconic "第一教学楼" plaque mounted prominently on the portico fascia
  const porticoSignMat = new THREE.MeshStandardMaterial({
    map: textures.getSignTexture('first_teaching'),
    roughness: 0.36,
    metalness: 0.25,
  });
  const porticoSign = new THREE.Mesh(new THREE.BoxGeometry(5.6, 1.35, 0.12), porticoSignMat);
  porticoSign.position.set(0, 4.48, porticoMaxZ + 0.08);
  porticoSign.castShadow = true;
  group.add(porticoSign);

  // USTC Motto Screen Wall ("红专并进 理实交融") inside 1F Grand Lobby!
  // Positioned at x ∈ [-1.7, +1.7], z = -22.2 -> leaves 2.8m clear corridors on BOTH sides!
  const mottoWallId = addDestructible({
    id: 'ft_1f_motto_wall',
    x: 0,
    y: 1.2,
    z: -22.2,
    w: 3.4,
    h: 2.4,
    d: 0.26,
    material: 'stone',
    matInstance: mottoStoneMat,
    hp: 340,
    floor: 1,
    kind: 'wall',
  });
  const mottoMat = new THREE.MeshStandardMaterial({
    map: textures.getSignTexture('motto'),
    roughness: 0.35,
    metalness: 0.22,
  });
  const mottoPlaque = new THREE.Mesh(new THREE.PlaneGeometry(3.1, 1.05), mottoMat);
  mottoPlaque.position.set(0, 1.48, -22.05);
  group.add(mottoPlaque);
  void mottoWallId;

  // ==========================================================================
  // 3. STRUCTURAL COLUMNS, FACADE BAYS, FLOOR SLABS & INTERIORS (1F, 2F, 3F)
  // ==========================================================================
  // Column X positions across West Wing, Core, and East Wing
  const colXs = [-16.5, -12.5, -8.5, -4.5, 4.5, 8.5, 12.5, 16.5];
  const colZs = [maxZ, midZ, minZ]; // -18, -26, -34
  const colKey = (xi: number, zi: number, f: number) => `ft_col_${xi}_${zi}_f${f}`;

  const clearH = FLOOR_HEIGHT - SLAB_THICKNESS; // 3.48m

  for (let f = 0; f < 3; f++) {
    const baseY = f * FLOOR_HEIGHT;
    const floorNum = f + 1;

    // 3a. Structural Columns (Load-bearing vertical grid)
    for (let xi = 0; xi < colXs.length; xi++) {
      for (let zi = 0; zi < colZs.length; zi++) {
        const cx = colXs[xi];
        const cz = colZs[zi];
        const isCoreRear = (xi === 3 || xi === 4) && zi >= 1; // Stairwell shaft corners permanent

        if (isCoreRear) {
          addStaticBox(
            colKey(xi, zi, f),
            cx,
            baseY + clearH * 0.5,
            cz,
            0.44,
            clearH,
            0.44,
            'concrete',
            concreteMat
          );
        } else {
          const supportedBy = f > 0 ? [colKey(xi, zi, f - 1)] : [];
          addDestructible({
            id: colKey(xi, zi, f),
            x: cx,
            y: baseY + clearH * 0.5,
            z: cz,
            w: 0.44,
            h: clearH,
            d: 0.44,
            material: 'concrete',
            matInstance: concreteMat,
            hp: 420,
            isLoadBearing: true,
            supportedByIds: supportedBy,
            floor: floorNum,
            kind: 'column',
          });
        }
      }
    }

    // 3b. Precast Warm-Concrete Horizontal Floor Facade Trim Bands
    const bandY = baseY + FLOOR_HEIGHT - SLAB_THICKNESS * 0.5;
    addVisualBox(0, bandY, maxZ + 0.05, maxX - minX + 0.3, SLAB_THICKNESS + 0.04, 0.14, concreteBandMat);
    addVisualBox(0, bandY, minZ - 0.05, maxX - minX + 0.3, SLAB_THICKNESS + 0.04, 0.14, concreteBandMat);
    addVisualBox(minX - 0.05, bandY, (minZ + maxZ) * 0.5, 0.14, SLAB_THICKNESS + 0.04, maxZ - minZ + 0.3, concreteBandMat);
    addVisualBox(maxX + 0.05, bandY, (minZ + maxZ) * 0.5, 0.14, SLAB_THICKNESS + 0.04, maxZ - minZ + 0.3, concreteBandMat);

    // 3c. South Facade (z = -18.0) — West Wing bays (0..2), Central Core, East Wing bays (4..6)
    for (const bi of [0, 1, 2, 4, 5, 6]) {
      addWindowBayX(
        `ft_s_b${bi}_f${f}`,
        colXs[bi],
        colXs[bi + 1],
        maxZ,
        f,
        [colKey(bi, 0, f), colKey(bi + 1, 0, f)]
      );
    }

    // South Facade Central Core (x ∈ [-4.5, +4.5])
    if (f === 0) {
      // 1F Grand Main Entrance Portal: x ∈ [-2.0, +2.0] open (4.0m wide x 2.8m tall!)
      addDestructible({
        id: 'ft_s_core_w_f0',
        x: -3.25,
        y: baseY + clearH * 0.5,
        z: maxZ,
        w: 2.15,
        h: clearH,
        d: WALL_THICKNESS,
        material: 'brick',
        matInstance: brickMat,
        hp: 260,
        supportedByIds: [colKey(3, 0, 0)],
        floor: 1,
        kind: 'wall',
      });
      addDestructible({
        id: 'ft_s_core_e_f0',
        x: 3.25,
        y: baseY + clearH * 0.5,
        z: maxZ,
        w: 2.15,
        h: clearH,
        d: WALL_THICKNESS,
        material: 'brick',
        matInstance: brickMat,
        hp: 260,
        supportedByIds: [colKey(4, 0, 0)],
        floor: 1,
        kind: 'wall',
      });
      // Door header lintel above 2.8m entrance
      const lintelH = clearH - 2.8;
      addStaticBox(
        'ft_s_core_lintel_f0',
        0,
        baseY + 2.8 + lintelH * 0.5,
        maxZ,
        4.2,
        lintelH,
        WALL_THICKNESS,
        'concrete',
        concreteBandMat
      );
    } else {
      // 2F & 3F Central Lobby Plaza-Overlook Twin Windows + matching concrete center pier
      const centerPierId = addDestructible({
        id: `ft_s_core_pier_f${f}`,
        x: 0,
        y: baseY + clearH * 0.5,
        z: maxZ,
        w: 0.44,
        h: clearH,
        d: 0.44,
        material: 'concrete',
        matInstance: concreteMat,
        hp: 340,
        isLoadBearing: true,
        supportedByIds: f > 1 ? [`ft_s_core_pier_f${f - 1}`] : [],
        floor: floorNum,
        kind: 'column',
      });
      addWindowBayX(`ft_s_core_w_f${f}`, coreMinX, 0, maxZ, f, [colKey(3, 0, f), centerPierId]);
      addWindowBayX(`ft_s_core_e_f${f}`, 0, coreMaxX, maxZ, f, [centerPierId, colKey(4, 0, f)]);
    }

    // 3d. North Facade (z = -34.0) — West Wing bays (0..2), Permanent Stair Core, East Wing bays (4..6)
    for (const bi of [0, 1, 2, 4, 5, 6]) {
      addWindowBayX(
        `ft_n_b${bi}_f${f}`,
        colXs[bi],
        colXs[bi + 1],
        minZ,
        f,
        [colKey(bi, 2, f), colKey(bi + 1, 2, f)]
      );
    }
    // Permanent Stair Core North Wall (with recessed bright glass window visual)
    addStaticBox(
      `ft_n_stairwall_f${f}`,
      0,
      baseY + clearH * 0.5,
      minZ,
      coreMaxX - coreMinX - 0.36,
      clearH,
      WALL_THICKNESS,
      'brick',
      brickMat
    );

    // 3e. West & East Exterior Side Walls (x = -16.5 and x = +16.5)
    // Z spans: [-34, -30], [-30, -26], [-26, -22], [-22, -18]
    const sideZBays: Array<[number, number]> = [
      [-34.0, -30.0],
      [-30.0, -26.0],
      [-26.0, -22.0],
      [-22.0, -18.0],
    ];

    for (const side of ['w', 'e'] as const) {
      const sx = side === 'w' ? minX : maxX;
      const colXi = side === 'w' ? 0 : 7;

      for (let zb = 0; zb < sideZBays.length; zb++) {
        const [z0, z1] = sideZBays[zb];
        const supZi = zb < 2 ? 2 : 0;
        const supList = [colKey(colXi, 1, f), colKey(colXi, supZi, f)];

        // 1F Bay 2 (z ∈ [-26, -22]) gets wide 2.4m Side Exit Door (z ∈ [-25.2, -22.8])!
        if (f === 0 && zb === 2) {
          addDestructible({
            id: `ft_${side}_door_s_f0`,
            x: sx,
            y: baseY + clearH * 0.5,
            z: -22.4,
            w: WALL_THICKNESS,
            h: clearH,
            d: 0.72,
            material: 'brick',
            matInstance: brickMat,
            hp: 150,
            floor: 1,
            kind: 'wall',
          });
          addDestructible({
            id: `ft_${side}_door_n_f0`,
            x: sx,
            y: baseY + clearH * 0.5,
            z: -25.6,
            w: WALL_THICKNESS,
            h: clearH,
            d: 0.72,
            material: 'brick',
            matInstance: brickMat,
            hp: 150,
            floor: 1,
            kind: 'wall',
          });
          const lintelH = clearH - 2.55;
          addStaticBox(
            `ft_${side}_door_lintel_f0`,
            sx,
            baseY + 2.55 + lintelH * 0.5,
            -24.0,
            WALL_THICKNESS,
            lintelH,
            2.4,
            'concrete',
            concreteBandMat
          );
        } else {
          addWindowBayZ(`ft_${side}_zb${zb}_f${f}`, sx, z0, z1, f, supList);
        }
      }
    }

    // 3f. Central Core Interior Side Walls (x = -4.5 and x = +4.5)
    // South half [-26, -18]: Classroom doorways at z ∈ [-23.2, -20.8] (2.4m wide x 2.5m tall!)
    // North half [-34, -26]: Permanent concrete stairwell shaft walls
    for (const side of ['w', 'e'] as const) {
      const ix = side === 'w' ? coreMinX : coreMaxX;
      const colXi = side === 'w' ? 3 : 4;

      // Permanent stair shaft side wall
      addStaticBox(
        `ft_stairshaft_${side}_f${f}`,
        ix,
        baseY + clearH * 0.5,
        (minZ + midZ) * 0.5,
        INTERIOR_WALL_THICKNESS,
        clearH,
        midZ - minZ - 0.36,
        'concrete',
        interiorWallMat
      );

      // Lobby-to-Classroom South panel (z ∈ [-20.8, -18.2])
      addDestructible({
        id: `ft_corewall_${side}_s_f${f}`,
        x: ix,
        y: baseY + clearH * 0.5,
        z: -19.5,
        w: INTERIOR_WALL_THICKNESS,
        h: clearH,
        d: 2.5,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 175,
        supportedByIds: [colKey(colXi, 0, f)],
        floor: floorNum,
        kind: 'wall',
      });

      // Lobby-to-Classroom North panel (z ∈ [-25.8, -23.2])
      addDestructible({
        id: `ft_corewall_${side}_n_f${f}`,
        x: ix,
        y: baseY + clearH * 0.5,
        z: -24.5,
        w: INTERIOR_WALL_THICKNESS,
        h: clearH,
        d: 2.5,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 175,
        supportedByIds: [colKey(colXi, 1, f)],
        floor: floorNum,
        kind: 'wall',
      });

      // Doorway header above z ∈ [-23.2, -20.8]
      const doorHeaderH = clearH - 2.5;
      addDestructible({
        id: `ft_corewall_${side}_hdr_f${f}`,
        x: ix,
        y: baseY + 2.5 + doorHeaderH * 0.5,
        z: -22.0,
        w: INTERIOR_WALL_THICKNESS,
        h: doorHeaderH,
        d: 2.4,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 110,
        floor: floorNum,
        kind: 'wall',
      });

      // Authentic USTC Classroom Door Sign (101/102, 201/202, 301/302) facing into Lobby
      const roomNum = `${floorNum}0${side === 'w' ? '1' : '2'}`;
      const signMat = new THREE.MeshStandardMaterial({
        map: textures.getRoomSignTexture(roomNum),
        roughness: 0.4,
        metalness: 0.2,
      });
      const roomPlaque = new THREE.Mesh(new THREE.PlaneGeometry(0.68, 0.34), signMat);
      roomPlaque.position.set(
        ix + (side === 'w' ? 0.11 : -0.11),
        baseY + 1.92,
        -20.1
      );
      roomPlaque.rotation.y = side === 'w' ? Math.PI * 0.5 : -Math.PI * 0.5;
      group.add(roomPlaque);
    }

    // 3g. Destructible Wing Partition Walls along z = -26.0 (separating Front Classroom & Rear Study Bay)
    // Wide 2.4m doorway centered at x = -10.5 (West) and x = +10.5 (East)!
    for (const side of ['w', 'e'] as const) {
      const sign = side === 'w' ? -1 : 1;
      addDestructible({
        id: `ft_part_${side}_outer_f${f}`,
        x: sign * 14.1,
        y: baseY + clearH * 0.5,
        z: midZ,
        w: 4.4,
        h: clearH,
        d: INTERIOR_WALL_THICKNESS,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 155,
        floor: floorNum,
        kind: 'wall',
      });
      addDestructible({
        id: `ft_part_${side}_inner_f${f}`,
        x: sign * 6.9,
        y: baseY + clearH * 0.5,
        z: midZ,
        w: 4.4,
        h: clearH,
        d: INTERIOR_WALL_THICKNESS,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 155,
        floor: floorNum,
        kind: 'wall',
      });
      const pHdrH = clearH - 2.45;
      addDestructible({
        id: `ft_part_${side}_hdr_f${f}`,
        x: sign * 10.5,
        y: baseY + 2.45 + pHdrH * 0.5,
        z: midZ,
        w: 2.4,
        h: pHdrH,
        d: INTERIOR_WALL_THICKNESS,
        material: 'concrete',
        matInstance: interiorWallMat,
        hp: 95,
        floor: floorNum,
        kind: 'wall',
      });
    }

    // 3h. Floor Slab ABOVE this floor (2F slab at y=3.8, 3F slab at y=7.6, Roof slab at y=11.4)
    const slabTopY = (f + 1) * FLOOR_HEIGHT;
    const slabCenterY = slabTopY - SLAB_THICKNESS * 0.5;
    const ceilingY = slabTopY - SLAB_THICKNESS;
    const isRoof = f === 2;
    const slabMat = isRoof ? roofSlabMats : floorSlabMats;

    // Permanent Central Core South Lobby slab (z ∈ [-26.2, -18.0]) so stairs always connect safely!
    addStaticBox(
      `ft_coreslab_f${f + 1}`,
      0,
      slabCenterY,
      -22.1,
      coreMaxX - coreMinX,
      SLAB_THICKNESS,
      8.2,
      'concrete',
      slabMat
    );

    // Sleek emissive white fluorescent ceiling light strips across lobby, classrooms & study bays
    addCeilingLightStrip(-2.1, ceilingY, -21.8, 3.6, false);
    addCeilingLightStrip(2.1, ceilingY, -21.8, 3.6, false);
    for (const sideSign of [-1, 1]) {
      // Main classroom (101/102, 201/202, 301/302) twin rows of fluorescent light banks
      addCeilingLightStrip(sideSign * 8.4, ceilingY, -20.4, 2.4, true);
      addCeilingLightStrip(sideSign * 8.4, ceilingY, -23.6, 2.4, true);
      addCeilingLightStrip(sideSign * 13.0, ceilingY, -20.4, 2.4, true);
      addCeilingLightStrip(sideSign * 13.0, ceilingY, -23.6, 2.4, true);
      // Rear study bay light strips
      addCeilingLightStrip(sideSign * 10.5, ceilingY, -29.8, 3.2, true);
    }

    // Modular Destructible Wing Floor Slabs (West & East wings: 3x2 grid per wing!)
    // Blasting floor slabs or supporting columns opens dramatic vertical holes between floors!
    const wingBayIndices = [0, 1, 2, 4, 5, 6];
    const zSpans: Array<{ z0: number; z1: number; ziA: number; ziB: number }> = [
      { z0: midZ, z1: maxZ, ziA: 0, ziB: 1 },
      { z0: minZ, z1: midZ, ziA: 1, ziB: 2 },
    ];

    for (const bi of wingBayIndices) {
      const sx0 = colXs[bi];
      const sx1 = colXs[bi + 1];
      for (let zs = 0; zs < zSpans.length; zs++) {
        const span = zSpans[zs];
        const supports = [
          colKey(bi, span.ziA, f),
          colKey(bi + 1, span.ziA, f),
          colKey(bi, span.ziB, f),
          colKey(bi + 1, span.ziB, f),
        ];

        addDestructible({
          id: `ft_slab_b${bi}_z${zs}_f${f + 1}`,
          x: (sx0 + sx1) * 0.5,
          y: slabCenterY,
          z: (span.z0 + span.z1) * 0.5,
          w: sx1 - sx0 - 0.04,
          h: SLAB_THICKNESS,
          d: span.z1 - span.z0 - 0.04,
          material: 'concrete',
          matInstance: slabMat,
          hp: isRoof ? 360 : 310,
          supportedByIds: supports,
          floor: floorNum + 1,
          kind: isRoof ? 'roof' : 'slab',
        });
      }
    }

    // 3i. Classroom Furnishings (Chalkboards, Lecterns & Destructible Wooden Desks!)
    for (const side of ['w', 'e'] as const) {
      const sign = side === 'w' ? -1 : 1;

      // Chalkboard with Schrödinger & Maxwell equations on the outer classroom wall
      const boardMesh = new THREE.Mesh(new THREE.BoxGeometry(0.08, 1.5, 4.2), chalkboardMat);
      boardMesh.position.set(sign * (maxX - 0.22), baseY + 1.65, -21.8);
      group.add(boardMesh);

      // Wooden Lectern / Podium
      addDestructible({
        id: `ft_lectern_${side}_f${f}`,
        x: sign * 14.5,
        y: baseY + 0.52,
        z: -21.8,
        w: 0.72,
        h: 1.04,
        d: 1.4,
        material: 'wood',
        matInstance: lecternWoodMat,
        hp: 75,
        floor: floorNum,
        kind: 'prop',
        isProp: true,
      });

      // 4 Destructible Student Desks arranged cleanly with wide 1.6m+ tactical aisles
      const deskCoords: Array<[number, number]> = [
        [sign * 11.4, -20.2],
        [sign * 11.4, -23.5],
        [sign * 8.2, -20.2],
        [sign * 8.2, -23.5],
      ];
      for (let di = 0; di < deskCoords.length; di++) {
        const [dx, dz] = deskCoords[di];
        addDestructible({
          id: `ft_desk_${side}_${di}_f${f}`,
          x: dx,
          y: baseY + 0.39,
          z: dz,
          w: 0.65,
          h: 0.78,
          d: 1.45,
          material: 'wood',
          matInstance: deskWoodMat,
          hp: 60,
          floor: floorNum,
          kind: 'prop',
          isProp: true,
        });
      }

      // Rear study bay table
      addDestructible({
        id: `ft_reartable_${side}_f${f}`,
        x: sign * 10.5,
        y: baseY + 0.4,
        z: -30.2,
        w: 2.2,
        h: 0.8,
        d: 0.9,
        material: 'wood',
        matInstance: deskWoodMat,
        hp: 70,
        floor: floorNum,
        kind: 'prop',
        isProp: true,
      });
    }
  }

  // ==========================================================================
  // 4. PERMANENT CENTRAL DOUBLE-FLIGHT CONCRETE STAIRWELL (1F -> 2F -> 3F -> ROOF)
  //    Uses smooth `addStaticStairRamp` colliders + visual steps & handrails!
  // ==========================================================================
  const stairWidth = 2.9;
  const flightZStart = -26.2;
  const flightZEnd = -30.8; // 4.6m horizontal run for 1.9m rise -> gentle 22.4° slope!

  for (let f = 0; f < 3; f++) {
    const baseY = f * FLOOR_HEIGHT;
    const midY = baseY + FLOOR_HEIGHT * 0.5; // +1.9m
    const topY = baseY + FLOOR_HEIGHT;

    // Flight A (West lane x = -2.2): rises NORTH from baseY to midY
    const rampA = physics.addStaticStairRamp(
      { x: -2.2, y: baseY, z: flightZStart + 0.08 },
      { x: -2.2, y: midY, z: flightZEnd - 0.08 },
      stairWidth,
      0.28,
      { kind: 'static', id: `ft_stair_a_f${f}`, material: 'concrete' }
    );
    staticColliderHandles.push(rampA.handle);

    // Visual stair treads for Flight A (10 crisp concrete steps)
    const steps = 10;
    const stepRise = (midY - baseY) / steps;
    const stepRun = Math.abs(flightZEnd - flightZStart) / steps;
    for (let s = 0; s < steps; s++) {
      const sy = baseY + (s + 0.5) * stepRise;
      const sz = flightZStart - (s + 0.5) * stepRun;
      addVisualBox(-2.2, sy, sz, stairWidth, stepRise + 0.08, stepRun + 0.04, concreteMat, true);
    }

    // Mid-Landing Slab (x ∈ [-4.3, +4.3], z ∈ [-33.8, -30.8], top surface at midY)
    addStaticBox(
      `ft_stair_mid_f${f}`,
      0,
      midY - 0.14,
      -32.3,
      8.6,
      0.28,
      3.0,
      'concrete',
      floorSlabMats
    );
    // Stairwell fluorescent ceiling strip flush under next mid-landing or penthouse ceiling
    const landingCeilingY = f < 2 ? topY + 1.62 : roofY + 2.9;
    addCeilingLightStrip(0, landingCeilingY, -32.3, 3.6, true);

    // Flight B (East lane x = +2.2): rises SOUTH from midY to topY
    const rampB = physics.addStaticStairRamp(
      { x: 2.2, y: midY, z: flightZEnd - 0.08 },
      { x: 2.2, y: topY, z: flightZStart + 0.08 },
      stairWidth,
      0.28,
      { kind: 'static', id: `ft_stair_b_f${f}`, material: 'concrete' }
    );
    staticColliderHandles.push(rampB.handle);

    for (let s = 0; s < steps; s++) {
      const sy = midY + (s + 0.5) * stepRise;
      const sz = flightZEnd + (s + 0.5) * stepRun;
      addVisualBox(2.2, sy, sz, stairWidth, stepRise + 0.08, stepRun + 0.04, concreteMat, true);
    }

    // Central stairwell spine divider between Flight A and Flight B
    addStaticBox(
      `ft_stair_spine_f${f}`,
      0,
      baseY + FLOOR_HEIGHT * 0.5,
      (flightZStart + flightZEnd) * 0.5,
      0.26,
      FLOOR_HEIGHT,
      Math.abs(flightZEnd - flightZStart) + 0.2,
      'concrete',
      concreteBandMat
    );

    // Steel handrail posts along inner spine
    addVisualBox(-0.62, midY + 0.85, (flightZStart + flightZEnd) * 0.5, 0.06, 0.06, 4.7, stairSteelMat);
    addVisualBox(0.62, midY + 0.85, (flightZStart + flightZEnd) * 0.5, 0.06, 0.06, 4.7, stairSteelMat);
  }

  // ==========================================================================
  // 5. ROOFTOP STAIR PENTHOUSE, PARAPETS, ROOF SIGNAGE & HVAC COVER (y = 11.4m)
  // ==========================================================================
  const pentH = 2.9;
  const pentZFront = -24.4;
  const pentDepth = pentZFront - minZ; // 9.6m
  const pentCenterZ = (minZ + pentZFront) * 0.5;

  // Penthouse West, East, and North permanent concrete walls
  addStaticBox(
    'ft_pent_w',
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
    'ft_pent_e',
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
    'ft_pent_n',
    0,
    roofY + pentH * 0.5,
    minZ,
    coreMaxX - coreMinX,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );

  // Penthouse South face with wide 3.4m open rooftop exit doorway (x ∈ [-1.7, +1.7])!
  addStaticBox(
    'ft_pent_sw',
    -3.1,
    roofY + pentH * 0.5,
    pentZFront,
    2.8,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'ft_pent_se',
    3.1,
    roofY + pentH * 0.5,
    pentZFront,
    2.8,
    pentH,
    WALL_THICKNESS,
    'concrete',
    concreteMat
  );
  addStaticBox(
    'ft_pent_hdr',
    0,
    roofY + 2.65,
    pentZFront,
    3.4,
    0.5,
    WALL_THICKNESS,
    'concrete',
    concreteBandMat
  );

  // Penthouse Roof Slab
  addStaticBox(
    'ft_pent_roof',
    0,
    roofY + pentH + 0.16,
    pentCenterZ,
    coreMaxX - coreMinX + 0.6,
    0.32,
    pentDepth + 0.6,
    'concrete',
    roofSlabMats
  );
  addCeilingLightStrip(0, roofY + pentH, -26.5, 3.2, true);

  // Prominent Campus-Visible Rooftop "第一教学楼" Sign mounted on Penthouse South crown!
  const roofSign = new THREE.Mesh(new THREE.BoxGeometry(6.8, 1.55, 0.16), porticoSignMat);
  roofSign.position.set(0, roofY + pentH + 1.05, pentZFront + 0.12);
  roofSign.castShadow = true;
  group.add(roofSign);

  // Destructible Terracotta Brick Rooftop Parapet Walls (1.1m tall — tactical sniper cover!)
  const paraY = roofY + PARAPET_HEIGHT * 0.5;
  // South parapet (8 modular 4m segments)
  for (let i = 0; i < 8; i++) {
    const px0 = minX + i * 4.125;
    const px1 = px0 + 4.125;
    const nearCol = Math.min(7, Math.max(0, Math.round((i * 7) / 7)));
    addDestructible({
      id: `ft_para_s_${i}`,
      x: (px0 + px1) * 0.5,
      y: paraY,
      z: maxZ,
      w: 4.08,
      h: PARAPET_HEIGHT,
      d: WALL_THICKNESS,
      material: 'brick',
      matInstance: brickParapetMat,
      hp: 185,
      supportedByIds: [colKey(nearCol, 0, 2)],
      floor: 4,
      kind: 'parapet',
    });
  }
  // North parapet (west & east of penthouse)
  for (const [idx, x0, x1, ci] of [
    [0, -16.5, -12.5, 0],
    [1, -12.5, -8.5, 1],
    [2, -8.5, -4.5, 2],
    [3, 4.5, 8.5, 5],
    [4, 8.5, 12.5, 6],
    [5, 12.5, 16.5, 7],
  ] as const) {
    addDestructible({
      id: `ft_para_n_${idx}`,
      x: (x0 + x1) * 0.5,
      y: paraY,
      z: minZ,
      w: x1 - x0 - 0.04,
      h: PARAPET_HEIGHT,
      d: WALL_THICKNESS,
      material: 'brick',
      matInstance: brickParapetMat,
      hp: 185,
      supportedByIds: [colKey(ci, 2, 2)],
      floor: 4,
      kind: 'parapet',
    });
  }
  // West & East parapets (4 segments each)
  for (const side of ['w', 'e'] as const) {
    const sx = side === 'w' ? minX : maxX;
    const ci = side === 'w' ? 0 : 7;
    for (let i = 0; i < 4; i++) {
      const pz0 = minZ + i * 4.0;
      const pz1 = pz0 + 4.0;
      addDestructible({
        id: `ft_para_${side}_${i}`,
        x: sx,
        y: paraY,
        z: (pz0 + pz1) * 0.5,
        w: WALL_THICKNESS,
        h: PARAPET_HEIGHT,
        d: 3.96,
        material: 'brick',
        matInstance: brickParapetMat,
        hp: 185,
        supportedByIds: [colKey(ci, i < 2 ? 2 : 0, 2)],
        floor: 4,
        kind: 'parapet',
      });
    }
  }

  // Rooftop Tactical Cover: 2 Destructible Metal HVAC Chiller Units + Comms Mast
  addDestructible({
    id: 'ft_roof_hvac_w',
    x: -11.5,
    y: roofY + 0.85,
    z: -29.5,
    w: 2.6,
    h: 1.7,
    d: 1.8,
    material: 'metal',
    matInstance: metalHvacMat,
    hp: 260,
    floor: 4,
    kind: 'prop',
    isProp: true,
  });
  addDestructible({
    id: 'ft_roof_hvac_e',
    x: 11.5,
    y: roofY + 0.85,
    z: -29.5,
    w: 2.6,
    h: 1.7,
    d: 1.8,
    material: 'metal',
    matInstance: metalHvacMat,
    hp: 260,
    floor: 4,
    kind: 'prop',
    isProp: true,
  });

  // Rooftop Communications / Weather Mast atop Penthouse
  const mastMesh = new THREE.Mesh(
    new THREE.CylinderGeometry(0.06, 0.11, 5.2, 8),
    stairSteelMat
  );
  mastMesh.position.set(2.8, roofY + pentH + 2.8, -31.8);
  mastMesh.castShadow = true;
  group.add(mastMesh);
  const beaconMesh = new THREE.Mesh(
    new THREE.SphereGeometry(0.14, 8, 8),
    new THREE.MeshStandardMaterial({
      color: 0xff3a3a,
      emissive: 0xff2222,
      emissiveIntensity: 1.6,
    })
  );
  beaconMesh.position.set(2.8, roofY + pentH + 5.45, -31.8);
  group.add(beaconMesh);

  return {
    group,
    staticColliderHandles,
    destructibleCount,
  };
}
