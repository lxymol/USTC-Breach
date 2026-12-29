import * as THREE from 'three';
import { DEFAULT_MATCH_CONFIG, FLOOR_HEIGHT } from './core/constants';
import { Engine } from './core/Engine';
import { EventBus } from './core/events';
import { PhysicsWorld } from './core/PhysicsWorld';
import { TextureFactory } from './core/TextureFactory';
import type { GamePhase, MatchConfig } from './core/types';

export interface GameOptions {
  canvas: HTMLCanvasElement;
  hudRoot: HTMLElement;
  onStatus?: (message: string) => void;
}

/**
 * Top-level game orchestrator for USTC Campus Combat.
 * Phase 1 provides the clean boot shell with live Engine, Rapier3D PhysicsWorld,
 * procedural TextureFactory, EventBus, and debug hook ready for Phase 2 modules.
 */
export class Game {
  readonly events: EventBus;
  readonly engine: Engine;
  readonly physics: PhysicsWorld;
  readonly textures: TextureFactory;
  readonly hudRoot: HTMLElement;

  private phase: GamePhase = 'menu';
  private matchConfig: MatchConfig = { ...DEFAULT_MATCH_CONFIG };
  private readonly shellGroup = new THREE.Group();
  private orbitAngle = 0;

  constructor(private readonly options: GameOptions) {
    this.hudRoot = options.hudRoot;
    this.events = new EventBus();
    this.engine = new Engine(options.canvas);
    this.physics = new PhysicsWorld();
    this.textures = new TextureFactory();

    this.shellGroup.name = 'BootShellPreview';
    this.engine.scene.add(this.shellGroup);
  }

  async init(): Promise<void> {
    this.options.onStatus?.('正在初始化 Rapier3D 物理引擎...');
    await this.physics.init();

    this.options.onStatus?.('正在生成中科大东区基础材质与测试场景...');
    this.buildTemporaryBootStage();

    // Wire VFX screen shake event directly into Engine
    this.events.on('vfx:screenShake', ({ intensity, duration }) => {
      this.engine.triggerScreenShake(intensity, duration);
    });

    // Wire simulation & frame loops
    this.engine.setFixedUpdateCallback((fixedDt) => {
      this.physics.step(fixedDt);
    });

    this.engine.setFrameUpdateCallback((dt) => {
      this.orbitAngle += dt * 0.18;
      const radius = 22;
      this.engine.camera.position.set(
        Math.sin(this.orbitAngle) * radius,
        7.5,
        Math.cos(this.orbitAngle) * radius
      );
      this.engine.camera.lookAt(0, 2.2, 0);
    });

    // Expose debug/verification handle
    this.engine.registerDebugHandle({
      ready: true,
      phase: this.phase,
      getState: () => ({
        phase: this.phase,
        mode: this.matchConfig.mode,
        fps: this.engine.getFps(),
        physicsInitialized: this.physics.isInitialized,
      }),
      setPhase: (next: GamePhase) => {
        const prev = this.phase;
        this.phase = next;
        this.events.emit('game:phaseChange', { from: prev, to: next });
      },
    });

    this.engine.start();
  }

  /**
   * Temporary Phase 1 preview floor & textured USTC architectural sample blocks.
   * Replaced by CampusWorld in Phase 2 integration.
   */
  private buildTemporaryBootStage(): void {
    // Granite plaza test ground
    const groundGeo = new THREE.BoxGeometry(80, 0.5, 80);
    const groundMat = this.textures.createMaterial('stone', {
      textureKey: 'granite_plaza',
      repeatX: 20,
      repeatY: 20,
    });
    const groundMesh = new THREE.Mesh(groundGeo, groundMat);
    groundMesh.position.set(0, -0.25, 0);
    groundMesh.receiveShadow = true;
    this.shellGroup.add(groundMesh);

    this.physics.addStaticBox(
      { x: 0, y: -0.25, z: 0 },
      { x: 40, y: 0.25, z: 40 },
      { kind: 'static', id: 'boot_ground', material: 'ground' }
    );

    // Sample USTC terracotta brick wall with First Teaching Building plaque
    const wallGeo = new THREE.BoxGeometry(8, FLOOR_HEIGHT, 0.4);
    const wallMat = this.textures.createMaterial('brick', {
      repeatX: 3,
      repeatY: 1.5,
    });
    const wallMesh = new THREE.Mesh(wallGeo, wallMat);
    wallMesh.position.set(0, FLOOR_HEIGHT * 0.5, 0);
    wallMesh.castShadow = true;
    wallMesh.receiveShadow = true;
    this.shellGroup.add(wallMesh);

    const signGeo = new THREE.PlaneGeometry(5.4, 1.8);
    const signMat = new THREE.MeshStandardMaterial({
      map: this.textures.getSignTexture('first_teaching'),
      roughness: 0.4,
      metalness: 0.25,
    });
    const signMesh = new THREE.Mesh(signGeo, signMat);
    signMesh.position.set(0, FLOOR_HEIGHT * 0.56, 0.22);
    this.shellGroup.add(signMesh);
  }

  dispose(): void {
    this.engine.dispose();
    this.physics.dispose();
    this.textures.dispose();
    this.events.clear();
  }
}
