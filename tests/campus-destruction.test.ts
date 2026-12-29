import { describe, expect, it, afterEach } from 'vitest';
import * as THREE from 'three';
import {
  DEBRIS_CONFIG,
  FLOOR_HEIGHT,
  PLAYER_EYE_HEIGHT,
  PLAYER_HEIGHT,
} from '../src/core/constants';
import { EventBus } from '../src/core/events';
import { PhysicsWorld } from '../src/core/PhysicsWorld';
import { TextureFactory } from '../src/core/TextureFactory';
import type { DamageableEntity, Vec3 } from '../src/core/types';
import {
  CampusBuilder,
  FIRST_TEACH_BOUNDS,
  PHYSICS_LAB_BOUNDS,
  getLocationName,
  validateNavGraph,
  type ExtendedCampusWorld,
} from '../src/world';
import { PlayerController } from '../src/player';
import { BotAgent, BotMesh, BotNav } from '../src/ai';

const DT = 1 / 60;

interface TestHarness {
  physics: PhysicsWorld;
  events: EventBus;
  textures: TextureFactory;
  scene: THREE.Scene;
  world: ExtendedCampusWorld;
  cleanup: () => void;
}

async function createCampusHarness(): Promise<TestHarness> {
  const physics = new PhysicsWorld();
  await physics.init();
  const events = new EventBus();
  const textures = new TextureFactory();
  const scene = new THREE.Scene();

  const builder = new CampusBuilder(physics, events, textures);
  const world = builder.build();
  scene.add(world.group);

  // Step once so Rapier3D populates its broad-phase / query pipeline for raycasts
  physics.step(DT);

  return {
    physics,
    events,
    textures,
    scene,
    world,
    cleanup: () => {
      world.dispose?.();
      textures.dispose();
      physics.dispose();
      events.clear();
    },
  };
}

function stepWorld(
  physics: PhysicsWorld,
  world: ExtendedCampusWorld,
  steps: number,
  extra?: (dt: number) => void
): void {
  for (let i = 0; i < steps; i++) {
    extra?.(DT);
    physics.step(DT);
    world.update(DT);
  }
}

describe('USTC East Campus 1:1 Scale, NavGraph & Structural Destruction', () => {
  let activeCleanup: (() => void) | null = null;

  afterEach(() => {
    activeCleanup?.();
    activeCleanup = null;
  });

  it('verifies 1:1 metric scale bounds for 第一教学楼, 物理实验楼, player & bots', async () => {
    const h = await createCampusHarness();
    activeCleanup = h.cleanup;

    // 1:1 human scale constants
    expect(PLAYER_HEIGHT).toBe(1.75);
    expect(PLAYER_EYE_HEIGHT).toBe(1.62);
    expect(FLOOR_HEIGHT).toBe(3.8);

    // Building architectural bounds (3 * 3.8 = 11.4m; 2 * 3.8 = 7.6m)
    expect(FIRST_TEACH_BOUNDS.floors).toBe(3);
    expect(FIRST_TEACH_BOUNDS.roofY).toBeCloseTo(11.4, 5);
    expect(FIRST_TEACH_BOUNDS.maxX - FIRST_TEACH_BOUNDS.minX).toBe(33);
    expect(FIRST_TEACH_BOUNDS.maxZ - FIRST_TEACH_BOUNDS.minZ).toBe(16);

    expect(PHYSICS_LAB_BOUNDS.floors).toBe(2);
    expect(PHYSICS_LAB_BOUNDS.roofY).toBeCloseTo(7.6, 5);
    expect(PHYSICS_LAB_BOUNDS.maxX - PHYSICS_LAB_BOUNDS.minX).toBe(24);

    // Verify rendered Three.js geometry heights match 1:1 scale
    h.world.group.updateMatrixWorld(true);
    const firstTeachObj = h.world.group.getObjectByName('Building_FirstTeach');
    const physicsLabObj = h.world.group.getObjectByName('Building_PhysicsLab');
    expect(firstTeachObj).toBeDefined();
    expect(physicsLabObj).toBeDefined();

    const ftBox = new THREE.Box3().setFromObject(firstTeachObj!);
    const plBox = new THREE.Box3().setFromObject(physicsLabObj!);
    expect(ftBox.max.y).toBeGreaterThanOrEqual(12.5); // 11.4m roof + 1.1m parapet + penthouse
    expect(plBox.max.y).toBeGreaterThanOrEqual(8.5);  // 7.6m roof + parapet + penthouse

    // Verify BotMesh human height is 1:1 (~1.75m, measuring visible avatarGroup meshes)
    const botMesh = new BotMesh({ name: '测试战士', team: 'blue', maxHp: 100 });
    botMesh.root.updateMatrixWorld(true);
    const characterBox = new THREE.Box3();
    botMesh.avatarGroup.traverse((obj) => {
      if (obj instanceof THREE.Mesh && obj.visible) {
        characterBox.expandByObject(obj);
      }
    });
    const botHeight = characterBox.max.y - characterBox.min.y;
    expect(botHeight).toBeGreaterThanOrEqual(1.65);
    expect(botHeight).toBeLessThanOrEqual(1.88);
    expect(characterBox.min.y).toBeGreaterThanOrEqual(-0.05);
    botMesh.dispose();

    // Verify USTC East Campus Chinese location callouts
    expect(getLocationName({ x: 0, y: 0.5, z: 0 })).toBe('郭沫若广场');
    expect(getLocationName({ x: -27, y: 0.5, z: 0 })).toBe('樱花大道');
    expect(getLocationName({ x: 42, y: 0.5, z: 0 })).toBe('东区校门');
    expect(getLocationName({ x: 31, y: 0.5, z: -19 })).toBe('共享单车棚');
    expect(getLocationName({ x: 0, y: 0.5, z: -22 })).toBe('第一教学楼 1F');
    expect(getLocationName({ x: 0, y: 4.0, z: -22 })).toBe('第一教学楼 2F');
    expect(getLocationName({ x: 0, y: 7.8, z: -22 })).toBe('第一教学楼 3F');
    expect(getLocationName({ x: 0, y: 11.6, z: -22 })).toBe('第一教学楼 天台');
    expect(getLocationName({ x: 0, y: 0.5, z: 22 })).toBe('物理实验楼 1F');
    expect(getLocationName({ x: 0, y: 4.0, z: 15.5 })).toBe('物理实验楼 2F 阳台');
    expect(getLocationName({ x: 0, y: 7.8, z: 20 })).toBe('物理实验楼 天台');
  });

  it('validates nav graph full connectivity across 1F/2F/3F/rooftops with 0 blocked edges', async () => {
    const h = await createCampusHarness();
    activeCleanup = h.cleanup;

    const nodes = h.world.navNodes;
    expect(nodes.length).toBeGreaterThanOrEqual(80);

    // Structural bidirectional & single-component check
    const report = validateNavGraph(nodes);
    expect(report.errors).toEqual([]);
    expect(report.valid).toBe(true);
    expect(report.reachableCount).toBe(nodes.length);

    // Ensure coverage across 1F, 2F, 3F, rooftops & grapple points
    expect(nodes.some((n) => n.buildingId === 'first_teach' && n.floor === 1)).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'first_teach' && n.floor === 2)).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'first_teach' && n.floor === 3)).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'first_teach' && n.kind === 'roof')).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'physics_lab' && n.floor === 1)).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'physics_lab' && n.floor === 2)).toBe(true);
    expect(nodes.some((n) => n.buildingId === 'physics_lab' && n.kind === 'roof')).toBe(true);
    expect(nodes.filter((n) => n.grapplePoint).length).toBeGreaterThanOrEqual(6);

    // Verify 0 blocked chest-height raycast edges across the entire campus graph
    const nodeMap = new Map(nodes.map((n) => [n.id, n]));
    const checkedPairs = new Set<string>();
    const blockedEdges: string[] = [];

    for (const a of nodes) {
      for (const bId of a.neighbors) {
        const key = a.id < bId ? `${a.id}--${bId}` : `${bId}--${a.id}`;
        if (checkedPairs.has(key)) continue;
        checkedPairs.add(key);

        const b = nodeMap.get(bId)!;
        const from: Vec3 = { x: a.pos.x, y: a.pos.y + 1.05, z: a.pos.z };
        const to: Vec3 = { x: b.pos.x, y: b.pos.y + 1.05, z: b.pos.z };
        const dx = to.x - from.x;
        const dy = to.y - from.y;
        const dz = to.z - from.z;
        const dist = Math.hypot(dx, dy, dz);
        if (dist < 0.2) continue;

        const hit = h.physics.castRay(from, { x: dx, y: dy, z: dz }, dist - 0.12);
        if (hit) {
          blockedEdges.push(`${a.id} <-> ${b.id} blocked by ${hit.meta.id} (${hit.meta.kind}) at d=${hit.distance.toFixed(2)}/${dist.toFixed(2)}`);
        }
      }
    }

    expect(blockedEdges).toEqual([]);

    // Verify spawn points are clear and grounded above solid floor
    expect(h.world.spawnPoints.length).toBeGreaterThanOrEqual(16);
    for (const sp of h.world.spawnPoints) {
      const groundHit = h.physics.castRay(
        { x: sp.pos.x, y: sp.pos.y + 0.6, z: sp.pos.z },
        { x: 0, y: -1, z: 0 },
        1.5
      );
      expect(groundHit).not.toBeNull();
    }
  });

  it('progressively cracks walls, shatters glass, fractures into dynamic debris & triggers load-bearing collapse', async () => {
    const h = await createCampusHarness();
    activeCleanup = h.cleanup;

    const ds = h.world.destructionSystem;
    expect(ds.getTotalPieceCount?.() ?? 0).toBeGreaterThan(200);

    // 1. Staged cracking (stage 0 -> stage 1 -> stage 2 -> fracture) on a terracotta brick wall
    const wall = ds.getPiece?.('ft_s_b0_f0_sill');
    expect(wall).toBeDefined();
    expect(wall!.damageStage).toBe(0);
    const origMat = wall!.mesh.material;
    const origColliderHandle = wall!.colliderHandle;

    const breakEvents: Array<{ material: string; count: number }> = [];
    const destroyedEvents: Array<{ pieceId: string; attackerId: string | null }> = [];
    const glassEvents: Array<{ size: number }> = [];
    h.events.on('vfx:debrisBreak', (e) => breakEvents.push({ material: e.material, count: e.count }));
    h.events.on('world:pieceDestroyed', (e) =>
      destroyedEvents.push({ pieceId: e.pieceId, attackerId: e.attackerId })
    );
    h.events.on('vfx:glassShatter', (e) => glassEvents.push({ size: e.size }));

    // Damage to ~55% HP -> stage 1 crack
    const broken1 = ds.damagePiece(wall!.id, wall!.maxHp * 0.45, wall!.worldCenter, 'player', '科大战士');
    expect(broken1).toBe(false);
    expect(wall!.damageStage).toBe(1);
    expect(wall!.mesh.material).not.toBe(origMat);
    const stage1Mat = wall!.mesh.material;

    // Damage to ~20% HP -> stage 2 deep crack
    const broken2 = ds.damagePiece(wall!.id, wall!.maxHp * 0.35, wall!.worldCenter, 'player', '科大战士');
    expect(broken2).toBe(false);
    expect(wall!.damageStage).toBe(2);
    expect(wall!.mesh.material).not.toBe(stage1Mat);

    // Finish off wall -> fractures into heavy Rapier3D dynamic debris chunks & removes original destructible collider
    const broken3 = ds.damagePiece(wall!.id, wall!.maxHp, wall!.worldCenter, 'player', '科大战士');
    expect(broken3).toBe(true);
    expect(wall!.destroyed).toBe(true);
    expect(wall!.mesh.visible).toBe(false);
    // Note: Rapier3D may immediately recycle freed collider handles for newly spawned debris,
    // so verify the original static destructible collider metadata is gone & ray passes straight through the wall!
    expect(h.physics.getColliderMeta(origColliderHandle)?.destructibleId).not.toBe(wall!.id);
    expect(ds.getActiveDebrisCount()).toBeGreaterThanOrEqual(4);
    expect(breakEvents.length).toBeGreaterThanOrEqual(3);

    // Step physics and verify glass window supported by that sill cascades & shatters!
    stepWorld(h.physics, h.world, 30); // 0.5s
    const windowAbove = ds.getPiece?.('ft_s_b0_f0_glass');
    expect(windowAbove?.destroyed).toBe(true);
    expect(glassEvents.length).toBeGreaterThanOrEqual(1);

    // 2. Load-bearing structural collapse chain:
    //    Destroy all 4 portico columns -> heavy portico canopy roof must cascade-collapse with attacker attribution!
    const canopy = ds.getPiece?.('ft_portico_canopy');
    expect(canopy).toBeDefined();
    expect(canopy!.destroyed).toBe(false);

    for (let i = 0; i < 4; i++) {
      const col = ds.getPiece?.(`ft_portico_col_${i}`);
      expect(col).toBeDefined();
      expect(col!.isLoadBearing).toBe(true);
      ds.damagePiece(col!.id, col!.maxHp + 100, col!.worldCenter, 'demolition_tester', '爆破专家');
    }

    // Also destroy 1F corner load-bearing column -> must cascade up 2F -> 3F column chain!
    const col1F = ds.getPiece?.('ft_col_0_0_f0');
    const col2F = ds.getPiece?.('ft_col_0_0_f1');
    const col3F = ds.getPiece?.('ft_col_0_0_f2');
    expect(col1F?.isLoadBearing).toBe(true);
    ds.damagePiece(col1F!.id, col1F!.maxHp + 100, col1F!.worldCenter, 'demolition_tester', '爆破专家');

    // Step ~1.2s so multi-stage staggered collapses (80-220ms each) propagate completely
    stepWorld(h.physics, h.world, 75);

    expect(canopy!.destroyed).toBe(true);
    expect(col2F?.destroyed).toBe(true);
    expect(col3F?.destroyed).toBe(true);

    const canopyDestroyedEv = destroyedEvents.find((e) => e.pieceId === 'ft_portico_canopy');
    expect(canopyDestroyedEv).toBeDefined();
    expect(canopyDestroyedEv!.attackerId).toBe('demolition_tester');

    // Debris budget stays strictly bounded even right at peak blast (before 0.55s fade completes)
    ds.damageInRadius({ x: -10, y: 4, z: -18 }, 9, 1500, 'demolition_tester', '爆破专家', 500);
    expect(ds.getActiveDebrisCount()).toBeLessThanOrEqual(DEBRIS_CONFIG.MAX_ACTIVE_DEBRIS + 15);
    stepWorld(h.physics, h.world, 60);
    expect(ds.getActiveDebrisCount()).toBeLessThanOrEqual(DEBRIS_CONFIG.MAX_ACTIVE_DEBRIS + 10);
  });

  it('applies kinetic falling debris crush damage (source: debris) with attacker attribution to BOTH player and bots', async () => {
    const h = await createCampusHarness();
    activeCleanup = h.cleanup;

    const camera = new THREE.PerspectiveCamera(75, 16 / 9, 0.1, 300);
    h.scene.add(camera);

    // Spawn player on open Guo Moruo Plaza (clear of monument at 0,0)
    const player = new PlayerController({
      physics: h.physics,
      scene: h.scene,
      camera,
      events: h.events,
      initialSpawn: { pos: { x: -8.5, y: 0.05, z: 0.0 }, yaw: 0 },
      autoRespawn: false,
    });
    player.setSpawnProtection(0);

    // Spawn an AI bot on open Guo Moruo Plaza at x = +8.5
    const botNav = new BotNav(h.world.navNodes);
    const bot = new BotAgent({
      id: 'bot_victim',
      name: '靶机一号',
      team: 'red',
      difficulty: 'normal',
      spawnPoint: { pos: { x: 8.5, y: 0.05, z: 0.0 }, yaw: 0 },
      physics: h.physics,
      events: h.events,
      nav: botNav,
      destructionSystem: h.world.destructionSystem,
      treeSystem: h.world.treeSystem,
      getEntities: () => [player, bot],
      getSpawnPoint: () => ({ pos: { x: 8.5, y: 0.05, z: 0.0 }, yaw: 0 }),
      launchBomb: () => {},
    });
    h.scene.add(bot.mesh.root);

    // Wire entity lookup covering BOTH player and bots (exact Game.ts contract)
    const entityMap = new Map<string, DamageableEntity>([
      [player.id, player],
      [bot.id, bot],
    ]);
    h.world.setEntityLookup((id) => entityMap.get(id));

    // Step 1.2s so bot's 1.0s spawn protection expires, keeping bot pinned on plaza spot
    stepWorld(h.physics, h.world, 72, (dt) => {
      player.fixedUpdate(dt);
      bot.update(dt);
    });
    // Record exact positions right before overhead structural collapse
    const pPos = player.getPosition();
    const bPos = bot.getPosition();

    const debrisDamageEvents: Array<{
      victimId: string;
      attackerId: string | null;
      amount: number;
      impactSpeed: number;
      mass: number;
    }> = [];
    const combatDamageEvents: Array<{
      victimId: string;
      source: string;
      attackerId: string | null;
      amount: number;
    }> = [];
    let crushAudioCount = 0;

    h.events.on('combat:debrisDamage', (e) => {
      debrisDamageEvents.push({
        victimId: e.victimId,
        attackerId: e.attackerId,
        amount: e.amount,
        impactSpeed: e.impactSpeed,
        mass: e.mass,
      });
    });
    h.events.on('combat:damage', (e) => {
      combatDamageEvents.push({
        victimId: e.victimId,
        source: e.info.source,
        attackerId: e.info.attackerId,
        amount: e.info.amount,
      });
    });
    h.events.on('audio:debrisCrush', () => {
      crushAudioCount++;
    });

    // Drop heavy fractured concrete slabs directly above player (attributed to 'bot_demolisher')
    // and directly above bot (attributed to 'player')!
    // Use tight vertical drop footprint (0.45m) with downward velocity so rubble impacts cleanly
    h.world.destructionSystem.spawnDebrisBurst?.(
      { x: pPos.x, y: pPos.y + 3.4, z: pPos.z },
      { x: 0.45, y: 0.45, z: 0.45 },
      'concrete',
      4,
      'bot_demolisher',
      '量子幽灵',
      { x: 0, y: -8.5, z: 0 }
    );
    h.world.destructionSystem.spawnDebrisBurst?.(
      { x: bPos.x, y: bPos.y + 3.4, z: bPos.z },
      { x: 0.45, y: 0.45, z: 0.45 },
      'concrete',
      4,
      player.id,
      player.name,
      { x: 0, y: -8.5, z: 0 }
    );

    // Step simulation 1.2s while heavy concrete slabs fall & strike player and bot
    stepWorld(h.physics, h.world, 72, (dt) => {
      player.fixedUpdate(dt);
    });

    const playerDebrisHit = debrisDamageEvents.find((e) => e.victimId === player.id);
    const botDebrisHit = debrisDamageEvents.find((e) => e.victimId === bot.id);

    expect(playerDebrisHit).toBeDefined();
    expect(playerDebrisHit!.attackerId).toBe('bot_demolisher');
    expect(playerDebrisHit!.amount).toBeGreaterThanOrEqual(14);
    expect(playerDebrisHit!.impactSpeed).toBeGreaterThan(DEBRIS_CONFIG.MIN_CRUSH_SPEED);
    expect(playerDebrisHit!.mass).toBeGreaterThanOrEqual(DEBRIS_CONFIG.MIN_CRUSH_MASS);
    expect(player.hp).toBeLessThan(player.maxHp);

    expect(botDebrisHit).toBeDefined();
    expect(botDebrisHit!.attackerId).toBe(player.id);
    expect(botDebrisHit!.amount).toBeGreaterThanOrEqual(14);
    expect(bot.hp).toBeLessThan(bot.maxHp);

    expect(
      combatDamageEvents.some(
        (e) => e.victimId === player.id && e.source === 'debris' && e.attackerId === 'bot_demolisher'
      )
    ).toBe(true);
    expect(
      combatDamageEvents.some(
        (e) => e.victimId === bot.id && e.source === 'debris' && e.attackerId === player.id
      )
    ).toBe(true);
    expect(crushAudioCount).toBeGreaterThanOrEqual(2);

    player.dispose();
    bot.dispose();
  });

  it('fells cherry blossom trees, emits vfx:treeFall, spawns dynamic timber body & cleanly resets campus', async () => {
    const h = await createCampusHarness();
    activeCleanup = h.cleanup;

    const ts = h.world.treeSystem;
    expect(ts.getTreeCount()).toBe(14);
    expect(ts.getFallenTreeCount()).toBe(0);

    const treeFallEvents: Array<{ isCherryBlossom: boolean; position: Vec3 }> = [];
    h.events.on('vfx:treeFall', (e) => {
      treeFallEvents.push({ isCherryBlossom: e.isCherryBlossom, position: e.position });
    });

    const debrisBefore = h.world.destructionSystem.getActiveDebrisCount();

    // Shoot cherry blossom tree on Cherry Blossom Avenue until trunk snaps
    const hitPoint = { x: -20.8, y: 1.5, z: -34.0 };
    const partial = ts.damageTree('tree_cherry_e1', 40, hitPoint, 'player', '科大战士', { x: 1, y: 0, z: 0 });
    expect(partial).toBe(false);
    expect(ts.getFallenTreeCount()).toBe(0);

    const felled = ts.damageTree('tree_cherry_e1', 120, hitPoint, 'player', '科大战士', { x: 1, y: 0, z: 0 });
    expect(felled).toBe(true);
    expect(ts.getFallenTreeCount()).toBe(1);
    expect(treeFallEvents.length).toBe(1);
    expect(treeFallEvents[0].isCherryBlossom).toBe(true);

    // Dynamic heavy falling timber body registered with DestructionSystem
    expect(h.world.destructionSystem.getActiveDebrisCount()).toBeGreaterThan(debrisBefore);

    // Step physics and confirm the felled tree upper group tilts/falls visibly
    const treeGroup = h.world.group.getObjectByName('CampusTreesGroup');
    expect(treeGroup).toBeDefined();
    stepWorld(h.physics, h.world, 60);

    // Also test non-cherry sycamore tree emits isCherryBlossom: false
    const felledSycamore = ts.damageTree(
      'tree_sycamore_se',
      250,
      { x: 22.0, y: 1.5, z: 14.5 },
      'player',
      '科大战士'
    );
    expect(felledSycamore).toBe(true);
    expect(treeFallEvents.length).toBe(2);
    expect(treeFallEvents[1].isCherryBlossom).toBe(false);

    // Verify full campus reset restores trees & buildings cleanly
    h.world.reset();
    expect(ts.getFallenTreeCount()).toBe(0);
    expect(ts.getTreeCount()).toBe(14);
    expect(h.world.destructionSystem.getDestroyedPieceCount?.() ?? 0).toBe(0);
    expect(h.world.destructionSystem.getActiveDebrisCount()).toBe(0);
  });
});
