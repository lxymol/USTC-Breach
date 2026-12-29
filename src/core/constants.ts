import type { MatchConfig, MaterialConfig, MaterialType, WeaponConfig, WeaponId, WorldBounds } from './types';

// ============================================================================
// 1:1 HUMAN-SCALE METRIC CONSTANTS (1 Three.js / Rapier unit = 1.0 meter)
// ============================================================================

export const PLAYER_HEIGHT = 1.75;
export const PLAYER_EYE_HEIGHT = 1.62;
export const PLAYER_CROUCH_HEIGHT = 1.1;
export const PLAYER_CROUCH_EYE = 0.95;
export const PLAYER_RADIUS = 0.35;
export const PLAYER_HEAD_RADIUS = 0.16;

// Architectural dimensions (USTC East Campus buildings)
export const FLOOR_HEIGHT = 3.8;
export const SLAB_THICKNESS = 0.32;
export const WALL_THICKNESS = 0.28;
export const INTERIOR_WALL_THICKNESS = 0.18;
export const DOOR_WIDTH = 1.6;
export const DOOR_HEIGHT = 2.35;
export const WINDOW_SILL_HEIGHT = 0.95;
export const WINDOW_HEIGHT = 1.65;
export const PARAPET_HEIGHT = 1.1;
export const STAIR_WIDTH = 2.4;

// Simulation & physics timing
export const FIXED_TIMESTEP = 1 / 60;
export const MAX_FRAME_DT = 0.05;
export const PHYSICS_GRAVITY = -12.0; // Realistic weighty debris fall
export const PLAYER_GRAVITY = -21.0;  // Crisp FPS jumping & air arcs

// Player / Bot movement & vitality
export const PLAYER_WALK_SPEED = 5.4;
export const PLAYER_SPRINT_SPEED = 8.4;
export const PLAYER_CROUCH_SPEED = 3.0;
export const PLAYER_JUMP_SPEED = 7.6;
export const PLAYER_MAX_HP = 100;
export const BOT_MAX_HP = 100;
export const PLAYER_RESPAWN_TIME = 3.0;
export const BOT_RESPAWN_TIME = 4.0;
export const HEADSHOT_MULTIPLIER = 1.85;
export const FALL_DAMAGE_MIN_SPEED = 11.5;
export const FALL_DAMAGE_SCALE = 7.5;

// Camera defaults
export const CAMERA_FOV = 75;
export const CAMERA_ADS_FOV = 52;
export const CAMERA_NEAR = 0.08;
export const CAMERA_FAR = 420;
export const TPS_CAMERA_OFFSET = { x: 0.58, y: 0.28, z: 3.15 } as const;

// Playable campus arena bounds (compact USTC East Campus slice, 130m x 130m)
export const CAMPUS_BOUNDS: WorldBounds = {
  minX: -65,
  maxX: 65,
  minY: -4,
  maxY: 48,
  minZ: -65,
  maxZ: 65,
};

// ============================================================================
// PHYSICS COLLISION GROUP BITMASKS (Rapier 16-bit membership | 16-bit filter)
// ============================================================================

export const COLLISION_GROUP = {
  WORLD: 1 << 0,      // Static terrain, slabs, buildings, destructible walls
  PLAYER: 1 << 1,     // Player body & head hitboxes
  BOT: 1 << 2,        // AI Bot body & head hitboxes
  DEBRIS: 1 << 3,     // Dynamic falling rubble / broken chunks
  PROJECTILE: 1 << 4, // Demolition bombs & projectiles
  PROP: 1 << 5,       // Desks, chairs, benches, crates
  TREE: 1 << 6,       // Destructible campus trees
  ALL: 0xffff,
} as const;

/**
 * Packs 16-bit membership and 16-bit filter into Rapier's u32 collisionGroups format.
 */
export function makeCollisionGroups(membership: number, filter: number): number {
  return (((membership & 0xffff) << 16) | (filter & 0xffff)) >>> 0;
}

export const COLLISION_PRESETS = {
  STATIC_WORLD: makeCollisionGroups(
    COLLISION_GROUP.WORLD,
    COLLISION_GROUP.ALL
  ),
  PLAYER: makeCollisionGroups(
    COLLISION_GROUP.PLAYER,
    COLLISION_GROUP.WORLD |
      COLLISION_GROUP.BOT |
      COLLISION_GROUP.DEBRIS |
      COLLISION_GROUP.PROJECTILE |
      COLLISION_GROUP.PROP |
      COLLISION_GROUP.TREE
  ),
  BOT: makeCollisionGroups(
    COLLISION_GROUP.BOT,
    COLLISION_GROUP.WORLD |
      COLLISION_GROUP.PLAYER |
      COLLISION_GROUP.BOT |
      COLLISION_GROUP.DEBRIS |
      COLLISION_GROUP.PROJECTILE |
      COLLISION_GROUP.PROP |
      COLLISION_GROUP.TREE
  ),
  DEBRIS: makeCollisionGroups(
    COLLISION_GROUP.DEBRIS,
    COLLISION_GROUP.WORLD |
      COLLISION_GROUP.PLAYER |
      COLLISION_GROUP.BOT |
      COLLISION_GROUP.DEBRIS |
      COLLISION_GROUP.PROP |
      COLLISION_GROUP.TREE
  ),
  PROJECTILE: makeCollisionGroups(
    COLLISION_GROUP.PROJECTILE,
    COLLISION_GROUP.WORLD |
      COLLISION_GROUP.PLAYER |
      COLLISION_GROUP.BOT |
      COLLISION_GROUP.DEBRIS |
      COLLISION_GROUP.PROP |
      COLLISION_GROUP.TREE
  ),
  PROP: makeCollisionGroups(
    COLLISION_GROUP.PROP,
    COLLISION_GROUP.ALL
  ),
  TREE: makeCollisionGroups(
    COLLISION_GROUP.TREE,
    COLLISION_GROUP.ALL
  ),
} as const;

// ============================================================================
// MATERIAL TABLE (Physical density, destruction HP, friction, visuals)
// ============================================================================

export const MATERIALS: Record<MaterialType, MaterialConfig> = {
  concrete: {
    density: 2400,
    hpPerSqM: 110,
    friction: 0.85,
    restitution: 0.06,
    color: 0xd8d1c5,
    debrisCount: 5,
    destructible: true,
    crushesEntities: true,
    roughness: 0.88,
    metalness: 0.04,
  },
  brick: {
    density: 1900,
    hpPerSqM: 85,
    friction: 0.85,
    restitution: 0.08,
    color: 0xa44a38,
    debrisCount: 6,
    destructible: true,
    crushesEntities: true,
    roughness: 0.9,
    metalness: 0.02,
  },
  glass: {
    density: 2500,
    hpPerSqM: 12,
    friction: 0.3,
    restitution: 0.1,
    color: 0x8cc3dc,
    debrisCount: 8,
    destructible: true,
    crushesEntities: false,
    roughness: 0.12,
    metalness: 0.15,
  },
  wood: {
    density: 680,
    hpPerSqM: 45,
    friction: 0.65,
    restitution: 0.14,
    color: 0x8b5e3c,
    debrisCount: 4,
    destructible: true,
    crushesEntities: true,
    roughness: 0.78,
    metalness: 0.02,
  },
  foliage: {
    density: 180,
    hpPerSqM: 18,
    friction: 0.5,
    restitution: 0.1,
    color: 0x4f7f3e,
    debrisCount: 5,
    destructible: true,
    crushesEntities: false,
    roughness: 0.92,
    metalness: 0.0,
  },
  metal: {
    density: 7800,
    hpPerSqM: 240,
    friction: 0.45,
    restitution: 0.18,
    color: 0x6f7b87,
    debrisCount: 3,
    destructible: true,
    crushesEntities: true,
    roughness: 0.38,
    metalness: 0.78,
  },
  stone: {
    density: 2600,
    hpPerSqM: 150,
    friction: 0.9,
    restitution: 0.05,
    color: 0x9b9a94,
    debrisCount: 5,
    destructible: true,
    crushesEntities: true,
    roughness: 0.85,
    metalness: 0.05,
  },
  ground: {
    density: 2200,
    hpPerSqM: 99999,
    friction: 0.95,
    restitution: 0.02,
    color: 0x74736e,
    debrisCount: 0,
    destructible: false,
    crushesEntities: false,
    roughness: 0.95,
    metalness: 0.0,
  },
};

// ============================================================================
// USTC EAST CAMPUS ARCHITECTURAL COLOR PALETTE
// ============================================================================

export const USTC_COLORS = {
  // Primary campus materials
  TERRACOTTA_BRICK: 0xa44a38,
  TERRACOTTA_DARK: 0x7e3426,
  WARM_CONCRETE: 0xdcd5c7,
  AGED_CONCRETE: 0xbcb5a8,
  DARK_CONCRETE: 0x7a7872,
  LIMESTONE_TRIM: 0xebe5d8,

  // Official USTC identity
  USTC_BLUE: 0x004a99,
  USTC_BLUE_DARK: 0x002d62,
  MOTTO_RED: 0x9e2424,
  GOLD_ACCENT: 0xd4a438,

  // Windows, roofs & interiors
  WINDOW_GLASS: 0x7eb4cf,
  WINDOW_FRAME: 0x36404a,
  ROOF_MEMBRANE: 0x5c6066,
  TERRAZZO: 0xcfc9bc,
  CHALKBOARD: 0x1e3c2f,
  WOOD_DESK: 0xa87648,
  WOOD_DARK: 0x5b3b22,
  DOOR_WOOD: 0x754a29,

  // Outdoor grounds & greenery
  GRANITE_PLAZA: 0xbdb9af,
  GRANITE_LIGHT: 0xd4d0c7,
  ASPHALT: 0x3b3e45,
  ROAD_STRIPE: 0xece8d9,
  CURB_STONE: 0xa3a098,
  LAWN_GREEN: 0x568242,
  TREE_BARK: 0x584231,
  FOLIAGE_GREEN: 0x45753b,
  CHERRY_BLOSSOM: 0xf6b8cb,
  CHERRY_BLOSSOM_DEEP: 0xe58ca8,
  BRONZE_STATUE: 0x5b4d3c,

  // Sky & atmosphere (golden afternoon campus sun)
  SKY_ZENITH: 0x2f68b2,
  SKY_HORIZON: 0xdce7f5,
  SUN_GLOW: 0xffe4b3,
  FOG_COLOR: 0xcfddec,

  // Combat team accents
  TEAM_BLUE: 0x2b7fff,
  TEAM_RED: 0xf04848,
  TEAM_FFA: 0xffa63d,
} as const;

// ============================================================================
// WEAPON, GRAPPLE, DEMOLITION BOMB & DEBRIS TUNING
// ============================================================================

export const WEAPONS: Record<WeaponId, WeaponConfig> = {
  rifle: {
    id: 'rifle',
    name: 'QBZ-191 战术步枪',
    shortName: '步枪',
    damage: 24,
    fireRate: 10.2,
    magSize: 30,
    reserveAmmo: 180,
    reloadTime: 1.85,
    spreadHip: 0.018,
    spreadAds: 0.004,
    range: 130,
    pellets: 1,
    structuralDamageMultiplier: 1.2,
    impulse: 145,
    recoilPitch: 0.014,
    recoilYaw: 0.005,
    automatic: true,
  },
  shotgun: {
    id: 'shotgun',
    name: 'M870 破门霰弹枪',
    shortName: '霰弹',
    damage: 14,
    fireRate: 1.35,
    magSize: 8,
    reserveAmmo: 48,
    reloadTime: 2.15,
    spreadHip: 0.068,
    spreadAds: 0.044,
    range: 42,
    pellets: 8,
    structuralDamageMultiplier: 2.5,
    impulse: 320,
    recoilPitch: 0.048,
    recoilYaw: 0.014,
    automatic: false,
  },
};

export const GRAPPLE_CONFIG = {
  MAX_RANGE: 42,               // Meters — reaches 3-story roofs cleanly from plaza
  MIN_ATTACH_DISTANCE: 2.8,
  COOLDOWN: 4.5,               // Seconds
  PULL_SPEED: 24.5,            // m/s slingshot speed
  PULL_ACCELERATION: 70.0,     // m/s^2
  UPWARD_SLINGSHOT_BOOST: 6.4, // Vertical vault pop onto roof ledges
  DETACH_DISTANCE: 2.1,
  MAX_DURATION: 2.6,
  AIR_CONTROL_FACTOR: 0.55,
  ROPE_COLOR: 0x38d6ff,
} as const;

export const BOMB_CONFIG = {
  NAME: '爆破炸弹',
  COOLDOWN: 7.5,          // Seconds per charge
  MAX_CHARGES: 2,
  THROW_SPEED: 36.0,      // m/s snappy straight-line rocket/charge speed
  UPWARD_ARC: 0.0,        // Zero upward lob (straight-line launch)
  GRAVITY: 0.0,           // Zero gravity drop (linear flight)
  FUSE_TIME: 3.0,         // Fallback fuse seconds (~108m max travel)
  DETONATE_ON_IMPACT: true,
  BLAST_RADIUS: 7.5,      // Meters
  STRUCTURAL_DAMAGE: 980, // Demolishes load-bearing walls/slabs in blast core
  ENTITY_MAX_DAMAGE: 115,
  EXPLOSION_IMPULSE: 680,
} as const;

export const DEBRIS_CONFIG = {
  MIN_CRUSH_SPEED: 2.8,       // m/s threshold for kinetic entity damage
  MIN_CRUSH_MASS: 18,         // kg threshold for kinetic entity damage
  DAMAGE_COEFFICIENT: 0.055,  // Scales momentum (mass * speed) to HP damage
  MIN_HIT_DAMAGE: 12,
  MAX_HIT_DAMAGE: 165,
  DAMAGE_COOLDOWN: 0.35,      // Per debris body cooldown (seconds)
  MAX_ACTIVE_DEBRIS: 90,
  DEBRIS_LIFETIME: 18,        // Seconds before settled rubble cleans up
  SETTLE_SLEEP_SPEED: 0.18,
} as const;

export const DEFAULT_MATCH_CONFIG: MatchConfig = {
  mode: 'ffa',
  botCount: 7,
  scoreLimit: 15,
  timeLimit: 300,
  playerName: '科大战士',
  playerTeam: 'blue',
};
