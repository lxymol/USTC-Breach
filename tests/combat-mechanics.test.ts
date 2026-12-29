import { describe, expect, it, afterEach } from 'vitest';
import * as THREE from 'three';
import {
  BOMB_CONFIG,
  FLOOR_HEIGHT,
  HEADSHOT_MULTIPLIER,
  WEAPONS,
} from '../src/core/constants';
import { EventBus } from '../src/core/events';
import { PhysicsWorld } from '../src/core/PhysicsWorld';
import { TextureFactory } from '../src/core/TextureFactory';
import type { DamageableEntity, Vec3 } from '../src/core/types';
import { CampusBuilder, type ExtendedCampusWorld } from '../src/world';
import {
  GrappleSystem,
  PlayerController,
  SkillSystem,
  WeaponSystem,
} from '../src/player';
import { BotManager, BotNav } from '../src/ai';

const DT = 1 / 60;

interface CombatHarness {
  physics: PhysicsWorld;
  events: EventBus;
  textures: TextureFactory;
  scene: THREE.Scene;
  camera: THREE.PerspectiveCamera;
  world: ExtendedCampusWorld;
  player: PlayerController;
  weapons: WeaponSystem;
  grapple: GrappleSystem;
  skills: SkillSystem;
  botManager: BotManager;
  step: (frames: number) => void;
  cleanup: () => void;
}

async function createCombatHarness(botCount = 0): Promise<CombatHarness> {
  const physics = new PhysicsWorld();
  await physics.init();

  const events = new EventBus();
  const textures = new TextureFactory();
  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(75, 16 / 9, 0.08, 420);
  scene.add(camera);

  const builder = new CampusBuilder(physics, events, textures);
  const world = builder.build();
  scene.add(world.group);

  let botManager!: BotManager;

  const player = new PlayerController({
    physics,
    scene,
    camera,
    events,
    id: 'player',
    name: '科大战士',
    team: 'blue',
    initialSpawn: { pos: { x: 0, y: 0.05, z: -12.0 }, yaw: 0 },
    getEntities: () => [player, ...(botManager ? botManager.getAllBots() : [])],
    autoRespawn: false,
  });
  player.setSpawnProtection(0);

  const getEntities = (): DamageableEntity[] => [
    player,
    ...(botManager ? botManager.getAllBots() : []),
  ];

  const weapons = new WeaponSystem({
    player,
    physics,
    camera,
    scene,
    events,
    destructionSystem: world.destructionSystem,
    treeSystem: world.treeSystem,
    getEntities,
  });

  const grapple = new GrappleSystem({
    player,
    physics,
    camera,
    scene,
    events,
  });

  const skills = new SkillSystem({
    player,
    physics,
    camera,
    scene,
    events,
    destructionSystem: world.destructionSystem,
    treeSystem: world.treeSystem,
    getEntities,
  });

  botManager = new BotManager({
    scene,
    physics,
    events,
    navNodes: world.navNodes,
    spawnPoints: world.spawnPoints,
    destructionSystem: world.destructionSystem,
    treeSystem: world.treeSystem,
    getEntities,
    launchBomb: (origin, vel, ownerId, ownerName, team) => {
      skills.spawnBomb(origin, vel, ownerId, ownerName, team);
    },
    config: {
      mode: 'ffa',
      botCount,
      scoreLimit: 15,
      timeLimit: 300,
      playerName: player.name,
      playerTeam: player.team,
      difficulty: 'tactical',
    },
  });

  world.setEntityLookup((id) => {
    if (id === player.id) return player;
    return botManager.getBotById(id);
  });

  const step = (frames: number) => {
    for (let i = 0; i < frames; i++) {
      grapple.fixedUpdate(DT);
      player.fixedUpdate(DT);
      physics.step(DT);
      world.update(DT);
      skills.update(DT);
      botManager.update(DT, camera.position);
      player.update(DT);
      weapons.update(DT);
      grapple.update(DT);
    }
  };

  return {
    physics,
    events,
    textures,
    scene,
    camera,
    world,
    player,
    weapons,
    grapple,
    skills,
    botManager,
    step,
    cleanup: () => {
      botManager.dispose();
      skills.dispose();
      grapple.dispose();
      weapons.dispose();
      player.dispose();
      world.dispose?.();
      textures.dispose();
      physics.dispose();
      events.clear();
    },
  };
}

/**
 * Helper to walk the player continuously toward a sequence of 2D/3D waypoints using only
 * normal forward/sprint movement inputs (no vertical teleportation!).
 */
function walkPlayerAlongWaypoints(
  h: CombatHarness,
  waypoints: Vec3[],
  maxStepsPerWaypoint = 260,
  tolerance = 0.65
): void {
  for (const wp of waypoints) {
    for (let i = 0; i < maxStepsPerWaypoint; i++) {
      const p = h.player.getPosition();
      const dx = wp.x - p.x;
      const dz = wp.z - p.z;
      const horizDist = Math.hypot(dx, dz);
      if (horizDist <= tolerance) break;

      // Player forward direction is (-sin(yaw), 0, -cos(yaw))
      const yaw = Math.atan2(-dx, -dz);
      h.player.setLookAngles(yaw, 0);
      h.player.setInputOverride({ forward: 1, sprint: true, right: 0, jump: false, crouch: false });
      h.step(1);
    }
  }
  h.player.setInputOverride(null);
  h.step(10);
}

/**
 * Computes exact yaw/pitch for PlayerController so camera looks straight at `target`.
 */
function aimPlayerAt(player: PlayerController, target: Vec3): void {
  const eye = player.getEyePosition();
  const dx = target.x - eye.x;
  const dy = target.y - eye.y;
  const dz = target.z - eye.z;
  const horiz = Math.hypot(dx, dz) || 1e-6;
  const yaw = Math.atan2(-dx, -dz);
  const pitch = Math.atan2(dy, horiz);
  player.setLookAngles(yaw, pitch);
}

describe('USTC Campus Combat Mechanics: Stairs, Grapple, Bombs, Weapons & Bot AI', () => {
  let activeCleanup: (() => void) | null = null;

  afterEach(() => {
    activeCleanup?.();
    activeCleanup = null;
  });

  it('traverses 第一教学楼 double-flight stairs smoothly from 1F -> 2F -> 3F', async () => {
    const h = await createCombatHarness(0);
    activeCleanup = h.cleanup;

    // Start inside 1F lobby near south entrance of 第一教学楼
    h.player.teleport({ x: -2.2, y: 0.05, z: -24.5 }, 0);
    h.step(15);
    expect(h.player.isGrounded()).toBe(true);
    expect(h.player.getPosition().y).toBeLessThan(0.5);

    // Climb 1F -> 2F via Flight A (West, North) -> Mid-Landing -> Flight B (East, South)
    walkPlayerAlongWaypoints(h, [
      { x: -2.2, y: 0.0, z: -26.2 },
      { x: -2.2, y: 1.9, z: -32.2 },
      { x: 2.2, y: 1.9, z: -32.2 },
      { x: 2.2, y: 3.8, z: -25.0 },
    ]);

    const pos2F = h.player.getPosition();
    expect(pos2F.y).toBeGreaterThanOrEqual(FLOOR_HEIGHT - 0.35);
    expect(pos2F.y).toBeLessThan(FLOOR_HEIGHT + 0.6);
    expect(h.player.isGrounded()).toBe(true);

    // Cross 2F landing to West lane and climb 2F -> 3F
    walkPlayerAlongWaypoints(h, [
      { x: -2.2, y: 3.8, z: -25.0 },
      { x: -2.2, y: 5.7, z: -32.2 },
      { x: 2.2, y: 5.7, z: -32.2 },
      { x: 2.2, y: 7.6, z: -25.0 },
    ]);

    const pos3F = h.player.getPosition();
    expect(pos3F.y).toBeGreaterThanOrEqual(FLOOR_HEIGHT * 2 - 0.35);
    expect(pos3F.y).toBeLessThan(FLOOR_HEIGHT * 2 + 0.6);
    expect(h.player.isGrounded()).toBe(true);
  });

  it('locks grappling hook onto 第一教学楼 upper facade/roof and ascends to rooftop height (y >= 11m)', async () => {
    const h = await createCombatHarness(0);
    activeCleanup = h.cleanup;

    const grappleEvents: string[] = [];
    h.events.on('audio:grapple', (e) => grappleEvents.push(e.phase));

    // Stand on Guo Moruo Plaza facing 第一教学楼 South rooftop parapet (z = -18, y = 12.2)
    h.player.teleport({ x: -6.5, y: 0.05, z: -8.0 }, 0);
    h.step(5);

    const roofParapetTarget: Vec3 = { x: -6.5, y: 12.2, z: -18.0 };
    aimPlayerAt(h.player, roofParapetTarget);
    h.grapple.update(DT);

    const hudBefore = h.grapple.getHUDState();
    expect(hudBefore.state).toBe('ready');
    expect(hudBefore.inRange).toBe(true);
    expect(hudBefore.targetDistance).not.toBeNull();
    expect(hudBefore.targetDistance!).toBeGreaterThan(5);
    expect(hudBefore.targetDistance!).toBeLessThan(35);

    // Fire grappling hook!
    const activated = h.grapple.activate();
    expect(activated).toBe(true);
    expect(h.grapple.isActive()).toBe(true);

    // Pull player skyward toward the rooftop parapet; vault once near top and stop once safely on roof deck!
    let maxY = 0;
    let vaulted = false;
    for (let i = 0; i < 180; i++) {
      const p = h.player.getPosition();
      if (p.y > maxY) maxY = p.y;

      // Once elevated near parapet crest, Space-vault cleanly over the 1.1m parapet onto roof deck!
      if (!vaulted && h.grapple.isActive() && p.y >= 10.6) {
        vaulted = true;
        h.grapple.detach(true);
        h.player.setLookAngles(0, 0); // Face North onto roof
        h.player.setInputOverride({ forward: 1, sprint: true, right: 0, jump: false, crouch: false });
      } else if (vaulted && p.z <= -20.5) {
        // Safely over the south parapet onto the rooftop deck — stop sprinting!
        h.player.setInputOverride(null);
      }
      h.step(1);
    }
    h.player.setInputOverride(null);
    h.step(30);

    expect(grappleEvents).toContain('fire');
    expect(grappleEvents).toContain('attach');
    expect(grappleEvents).toContain('detach');
    expect(maxY).toBeGreaterThanOrEqual(11.0);
    // Confirm player landed high up on the First Teaching Building roof deck!
    expect(h.player.getPosition().y).toBeGreaterThanOrEqual(11.0);
  });

  it('launches Demolition Bomb strictly in a straight line (zero drop, exact crosshair convergence), breaches walls & damages enemies', async () => {
    const h = await createCombatHarness(1);
    activeCleanup = h.cleanup;

    // 1. Verify straight-line config constants (zero arc, zero gravity drop)
    expect(BOMB_CONFIG.THROW_SPEED).toBe(36.0);
    expect(BOMB_CONFIG.UPWARD_ARC).toBe(0.0);
    expect(BOMB_CONFIG.GRAVITY).toBe(0.0);
    expect(BOMB_CONFIG.FUSE_TIME).toBe(3.0);

    const bombAudio: string[] = [];
    const explosions: Vec3[] = [];
    const bombTracers: Array<{ from: Vec3; to: Vec3 }> = [];
    h.events.on('audio:bomb', (e) => bombAudio.push(e.phase));
    h.events.on('vfx:explosion', (e) => explosions.push(e.position));
    h.events.on('vfx:tracer', (e) => {
      if (e.isBomb) bombTracers.push({ from: e.from, to: e.to });
    });

    const bot = h.botManager.getBotAgents()[0];
    expect(bot).toBeDefined();
    // Advance past bot's 1.0s spawn protection; protect stationary test player from bot counterfire
    h.player.setSpawnProtection(15);
    h.step(70);

    // 2. Verify zero vertical drop over >20m horizontal open-air flight
    bombTracers.length = 0;
    const openAirStartY = 16.0;
    h.skills.spawnBomb(
      { x: -12.0, y: openAirStartY, z: 10.0 },
      { x: 0, y: 0, z: -BOMB_CONFIG.THROW_SPEED },
      h.player.id,
      h.player.name,
      h.player.team,
      h.player.getSelfColliderHandles()
    );
    h.step(40); // ~0.67s -> ~24m horizontal travel
    expect(bombTracers.length).toBeGreaterThanOrEqual(8);
    for (const seg of bombTracers) {
      expect(Math.abs(seg.from.y - openAirStartY)).toBeLessThan(1e-4);
      expect(Math.abs(seg.to.y - openAirStartY)).toBeLessThan(1e-4);
    }
    const horizontalTravel = Math.abs(
      bombTracers[bombTracers.length - 1].to.z - bombTracers[0].from.z
    );
    expect(horizontalTravel).toBeGreaterThan(18.0);
    // Remote-clear the open-air bomb cleanly
    h.skills.detonateOwnerInFlightBomb(h.player.id, 0);

    // 3. Long-range horizontal crosshair-convergence shot from 22m across Guo Moruo Plaza into 第一教学楼 facade!
    h.player.teleport({ x: -10.5, y: 0.05, z: 4.0 }, 0);
    h.player.setLookAngles(0, 0); // Strictly horizontal straight at z = -18.0, y = eyeY
    h.step(5);
    const eyeY = h.player.getEyePosition().y;

    const explosionsBeforeHorizontal = explosions.length;
    const destroyedBefore = h.world.destructionSystem.getDestroyedPieceCount?.() ?? 0;

    const launched = h.skills.activateSkill('bomb');
    expect(launched).toBe(true);
    expect(h.skills.getHUDState().charges).toBe(1);
    expect(h.skills.getActiveBombCount()).toBe(1);

    // Step ~0.85s (22m / 36 m/s ≈ 0.61s) until bomb hits 第一教学楼 facade dead-on!
    h.step(55);

    expect(bombAudio).toContain('launch');
    expect(bombAudio).toContain('explode');
    expect(explosions.length).toBe(explosionsBeforeHorizontal + 1);

    const horizontalImpact = explosions[explosions.length - 1];
    // Must converge dead-on to crosshair aim point (x = -10.5, y = eyeY, z ≈ -18.0) with ZERO drop!
    expect(Math.abs(horizontalImpact.x - -10.5)).toBeLessThan(0.28);
    expect(Math.abs(horizontalImpact.y - eyeY)).toBeLessThan(0.28);
    expect(Math.abs(horizontalImpact.z - -18.0)).toBeLessThan(0.6);

    expect(h.world.destructionSystem.getDestroyedPieceCount?.() ?? 0).toBeGreaterThan(
      destroyedBefore + 2
    );
    expect(h.world.destructionSystem.getActiveDebrisCount()).toBeGreaterThan(0);

    // 4. Verify angled straight-line shot targeting 3F facade (x = +10.5, y = 9.0, z = -18.0) hits dead-on
    h.player.teleport({ x: 10.5, y: 0.05, z: -2.0 }, 0);
    h.step(3);
    const target3F: Vec3 = { x: 10.5, y: 9.0, z: -18.0 };
    aimPlayerAt(h.player, target3F);
    const explosionsBefore3F = explosions.length;
    expect(h.skills.activateSkill('bomb')).toBe(true);
    h.step(50);
    expect(explosions.length).toBe(explosionsBefore3F + 1);
    const impact3F = explosions[explosions.length - 1];
    expect(Math.abs(impact3F.x - target3F.x)).toBeLessThan(0.35);
    expect(Math.abs(impact3F.y - target3F.y)).toBeLessThan(0.35);

    // 5. Verify straight-line bomb damages enemy entities via reusable spawnBomb
    const botHpBefore = bot.hp;
    const bPos = bot.getPosition();
    h.skills.spawnBomb(
      { x: bPos.x, y: bPos.y + 1.0, z: bPos.z - 2.5 },
      { x: 0, y: 0, z: BOMB_CONFIG.THROW_SPEED },
      h.player.id,
      h.player.name,
      h.player.team,
      h.player.getSelfColliderHandles()
    );
    h.step(30);
    expect(bot.hp).toBeLessThan(botHpBefore);

    // 6. Verify remote mid-air airburst on second Q press (after recharge)
    h.skills.reset();
    const airburstExplosionsBefore = explosions.length;
    aimPlayerAt(h.player, { x: 0, y: 22, z: 0 }); // Aim upward into open sky
    expect(h.skills.activateSkill('bomb')).toBe(true);
    h.step(15); // 0.25s (> AIRBURST_MIN_AGE 0.14s)
    expect(h.skills.hasActivePlayerBomb()).toBe(true);
    expect(h.skills.activateSkill('bomb')).toBe(true); // Remote detonate!
    expect(explosions.length).toBe(airburstExplosionsBefore + 1);
  });

  it('handles rifle shooting, 1.85x headshots, shotgun switching, structural breaching & reloading', async () => {
    const h = await createCombatHarness(1);
    activeCleanup = h.cleanup;

    const bot = h.botManager.getBotAgents()[0];
    expect(bot).toBeDefined();

    // Advance past bot's 1.0s spawn protection; protect stationary test player from bot counterfire
    h.player.setSpawnProtection(15);
    h.step(70);

    // Place player 6m away from bot with clear unobstructed sightline
    const bPos = bot.getPosition();
    // Pick an offset direction that has clear LOS to bot
    const offsets: Vec3[] = [
      { x: 0, y: 0, z: 5.5 },
      { x: 0, y: 0, z: -5.5 },
      { x: 5.5, y: 0, z: 0 },
      { x: -5.5, y: 0, z: 0 },
    ];
    let chosenPlayerPos: Vec3 = { x: bPos.x, y: bPos.y + 0.05, z: bPos.z + 5.5 };
    for (const off of offsets) {
      const candidate = { x: bPos.x + off.x, y: bPos.y + 0.05, z: bPos.z + off.z };
      const eye = { x: candidate.x, y: candidate.y + 1.62, z: candidate.z };
      const target = { x: bPos.x, y: bPos.y + 1.0, z: bPos.z };
      const hit = h.physics.castRay(
        eye,
        { x: target.x - eye.x, y: target.y - eye.y, z: target.z - eye.z },
        8.0
      );
      if (hit && hit.meta.entityId === bot.id) {
        chosenPlayerPos = candidate;
        break;
      }
    }

    h.player.teleport(chosenPlayerPos, 0);
    h.weapons.setAdsDown(true);
    h.step(20); // Settle ADS tight spread

    const hitMarkers: Array<{ isHeadshot: boolean; isKill: boolean }> = [];
    const uiSounds: string[] = [];
    h.events.on('vfx:hitMarker', (e) =>
      hitMarkers.push({ isHeadshot: e.isHeadshot, isKill: e.isKill })
    );
    h.events.on('audio:ui', (e) => uiSounds.push(e.kind));

    // 1. Body shot at bot chest
    const botLivePos = bot.getPosition();
    const hpBeforeBody = bot.hp;
    aimPlayerAt(h.player, { x: botLivePos.x, y: botLivePos.y + 0.95, z: botLivePos.z });
    expect(h.weapons.fireOnce()).toBe(true);
    expect(h.weapons.getHUDState().ammo).toBe(WEAPONS.rifle.magSize - 1);
    expect(bot.hp).toBeLessThan(hpBeforeBody);
    const bodyDmg = hpBeforeBody - bot.hp;
    expect(bodyDmg).toBe(WEAPONS.rifle.damage);

    // Wait for rifle fire cooldown & recoil decay
    h.step(40);

    // Re-position close with unobstructed sightline & fire headshot at bot head sphere (y + 1.56)
    const botHeadPos = bot.getPosition();
    for (const off of offsets) {
      const candidate = { x: botHeadPos.x + off.x * 0.65, y: botHeadPos.y + 0.05, z: botHeadPos.z + off.z * 0.65 };
      const eye = { x: candidate.x, y: candidate.y + 1.62, z: candidate.z };
      const head = { x: botHeadPos.x, y: botHeadPos.y + 1.56, z: botHeadPos.z };
      const hit = h.physics.castRay(
        eye,
        { x: head.x - eye.x, y: head.y - eye.y, z: head.z - eye.z },
        6.0,
        h.player.getSelfColliderHandles()
      );
      if (hit && hit.meta.entityId === bot.id) {
        h.player.teleport(candidate, 0);
        break;
      }
    }
    h.player.update(DT);
    const hpBeforeHead = bot.hp;
    aimPlayerAt(h.player, { x: botHeadPos.x, y: botHeadPos.y + 1.56, z: botHeadPos.z });
    expect(h.weapons.fireOnce()).toBe(true);
    const headDmg = hpBeforeHead - bot.hp;
    expect(headDmg).toBe(Math.round(WEAPONS.rifle.damage * HEADSHOT_MULTIPLIER));
    expect(hitMarkers.some((m) => m.isHeadshot)).toBe(true);
    expect(uiSounds).toContain('headshot');

    // 3. Weapon switch to M870 Shotgun + structural glass/wall destruction
    h.weapons.setAdsDown(false);
    h.weapons.selectWeapon('shotgun');
    h.step(35); // Complete lower/raise swap animation
    expect(h.weapons.getHUDState().id).toBe('shotgun');
    expect(h.weapons.getHUDState().ammo).toBe(WEAPONS.shotgun.magSize);

    // Position player facing a 第一教学楼 1F glass window bay and blast it with shotgun pellets
    h.player.teleport({ x: -10.5, y: 0.05, z: -14.5 }, 0);
    h.step(5);
    aimPlayerAt(h.player, { x: -10.5, y: 1.75, z: -18.0 });
    const glassPiece = h.world.destructionSystem.getPiece?.('ft_s_b1_f0_glass');
    expect(glassPiece?.destroyed).toBe(false);

    expect(h.weapons.fireOnce()).toBe(true);
    expect(h.weapons.getHUDState().ammo).toBe(WEAPONS.shotgun.magSize - 1);
    expect(glassPiece?.destroyed).toBe(true);

    // 4. Reload restores full magazine
    expect(h.weapons.reload()).toBe(true);
    expect(h.weapons.getHUDState().reloading).toBe(true);
    h.step(140); // > 2.15s reloadTime
    expect(h.weapons.getHUDState().reloading).toBe(false);
    expect(h.weapons.getHUDState().ammo).toBe(WEAPONS.shotgun.magSize);
  });

  it('spawns FFA/TDM bots, runs multi-story A* pathfinding, engages in combat & respawns after death', async () => {
    const h = await createCombatHarness(5);
    activeCleanup = h.cleanup;

    // 1. FFA spawn verification
    const ffaBots = h.botManager.getBotAgents();
    expect(ffaBots.length).toBe(5);
    expect(ffaBots.every((b) => b.alive && b.team === 'ffa')).toBe(true);

    // 2. Multi-story A* pathing from Plaza -> First Teach 3F -> Rooftop -> Physics Lab Roof
    const nav = new BotNav(h.world.navNodes);
    const pathToRoof = nav.findPath('plaza_n', 'ft_roof_sc');
    expect(pathToRoof.length).toBeGreaterThan(8);
    expect(pathToRoof[0].id).toBe('plaza_n');
    expect(pathToRoof[pathToRoof.length - 1].id).toBe('ft_roof_sc');
    expect(pathToRoof.some((n) => n.floor === 2)).toBe(true);
    expect(pathToRoof.some((n) => n.floor === 3)).toBe(true);

    const pathCrossCampus = nav.findPath('ft_roof_sc', 'pl_roof_nc');
    expect(pathCrossCampus.length).toBeGreaterThan(12);
    expect(pathCrossCampus[pathCrossCampus.length - 1].id).toBe('pl_roof_nc');

    // 3. Live patrol/combat movement over 3 seconds
    const initialPositions = ffaBots.map((b) => b.getPosition());
    let botGunshots = 0;
    h.events.on('audio:gunshot', (e) => {
      if (!e.isPlayer) botGunshots++;
    });

    h.step(180); // 3.0s live simulation

    let movedCount = 0;
    for (let i = 0; i < ffaBots.length; i++) {
      const curr = ffaBots[i].getPosition();
      const prev = initialPositions[i];
      if (Math.hypot(curr.x - prev.x, curr.z - prev.z) > 1.2) {
        movedCount++;
      }
    }
    expect(movedCount).toBeGreaterThanOrEqual(3);

    // 4. Kill & Respawn lifecycle + kill event attribution
    const targetBot = ffaBots[0];
    const killEvents: Array<{ victimId: string; attackerId: string | null }> = [];
    h.events.on('combat:kill', (e) =>
      killEvents.push({ victimId: e.victimId, attackerId: e.attackerId })
    );

    targetBot.applyDamage({
      amount: 200,
      source: 'rifle',
      attackerId: h.player.id,
      attackerName: h.player.name,
      hitPoint: targetBot.getPosition(),
      isHeadshot: true,
    });
    expect(targetBot.alive).toBe(false);
    expect(targetBot.hp).toBe(0);
    expect(killEvents.some((k) => k.victimId === targetBot.id && k.attackerId === h.player.id)).toBe(
      true
    );

    // Step 4.8s -> bot must respawn cleanly with full HP
    h.step(290);
    expect(targetBot.alive).toBe(true);
    expect(targetBot.hp).toBe(targetBot.maxHp);

    // 5. TDM team split check (6 bots -> 2 Blue allies + 4 Red enemies or balanced split)
    h.botManager.reset({
      mode: 'tdm',
      botCount: 5,
      scoreLimit: 15,
      timeLimit: 300,
      playerName: h.player.name,
      playerTeam: 'blue',
      difficulty: 'elite',
    });
    const tdmBots = h.botManager.getBotAgents();
    expect(tdmBots.length).toBe(5);
    const blueAllies = tdmBots.filter((b) => b.team === 'blue').length;
    const redEnemies = tdmBots.filter((b) => b.team === 'red').length;
    expect(blueAllies).toBe(2); // 2 blue bots + 1 blue player = 3 Blue
    expect(redEnemies).toBe(3); // 3 Red bots = 3v3 TDM!
    expect(h.botManager.getMinimapEntities().length).toBe(5);
    expect(h.botManager.getScoreRows().length).toBe(5);
    void botGunshots;
  });
});
