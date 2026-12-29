import * as THREE from 'three';
import {
  CAMERA_FAR,
  CAMERA_FOV,
  CAMERA_NEAR,
  FIXED_TIMESTEP,
  MAX_FRAME_DT,
  USTC_COLORS,
} from './constants';
import type { USTCGameDebugHandle } from './types';

declare global {
  interface Window {
    __USTC_GAME__?: USTCGameDebugHandle;
  }
}

export type FixedUpdateCallback = (fixedDt: number) => void;
export type FrameUpdateCallback = (dt: number, alpha: number) => void;

/**
 * Core Three.js rendering engine for USTC Campus Combat.
 * Configures golden afternoon sunlight, crisp 2048x2048 shadows over [-70, 70],
 * procedural sky dome with sun halo, atmospheric fog, camera shake, and fixed-timestep loop.
 */
export class Engine {
  readonly canvas: HTMLCanvasElement;
  readonly renderer: THREE.WebGLRenderer;
  readonly scene: THREE.Scene;
  readonly camera: THREE.PerspectiveCamera;
  readonly sunLight: THREE.DirectionalLight;
  readonly hemiLight: THREE.HemisphereLight;
  readonly skyDome: THREE.Mesh;

  private fixedUpdateCb: FixedUpdateCallback | null = null;
  private frameUpdateCb: FrameUpdateCallback | null = null;

  private rafId: number | null = null;
  private lastTime = 0;
  private accumulator = 0;
  private running = false;

  // FPS smoothing
  private fpsFrames = 0;
  private fpsAccum = 0;
  private currentFps = 60;

  // Screen shake state
  private shakeTimeRemaining = 0;
  private shakeDuration = 0;
  private shakeIntensity = 0;
  private readonly shakeOffset = new THREE.Vector3();

  private readonly boundResize: () => void;

  constructor(canvas: HTMLCanvasElement) {
    this.canvas = canvas;

    this.renderer = new THREE.WebGLRenderer({
      canvas,
      antialias: true,
      powerPreference: 'high-performance',
    });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.setSize(window.innerWidth, window.innerHeight, false);
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.1;
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(USTC_COLORS.SKY_HORIZON);
    this.scene.fog = new THREE.Fog(USTC_COLORS.FOG_COLOR, 65, 240);

    const aspect = Math.max(window.innerWidth, 1) / Math.max(window.innerHeight, 1);
    this.camera = new THREE.PerspectiveCamera(CAMERA_FOV, aspect, CAMERA_NEAR, CAMERA_FAR);
    this.camera.position.set(0, 8, 24);
    this.camera.lookAt(0, 3, 0);
    this.scene.add(this.camera);

    // Golden afternoon sun DirectionalLight tightly fitted to campus bounds [-70, 70]
    this.sunLight = new THREE.DirectionalLight(0xfff0d4, 2.55);
    this.sunLight.position.set(56, 74, 42);
    this.sunLight.castShadow = true;
    this.sunLight.shadow.mapSize.set(2048, 2048);
    this.sunLight.shadow.camera.left = -70;
    this.sunLight.shadow.camera.right = 70;
    this.sunLight.shadow.camera.top = 70;
    this.sunLight.shadow.camera.bottom = -70;
    this.sunLight.shadow.camera.near = 8;
    this.sunLight.shadow.camera.far = 220;
    this.sunLight.shadow.bias = -0.00045;
    this.sunLight.shadow.normalBias = 0.032;
    this.scene.add(this.sunLight);
    this.scene.add(this.sunLight.target);

    // Sky/ground hemisphere ambient bounce
    this.hemiLight = new THREE.HemisphereLight(0x9bc8ff, 0x7c6a58, 0.85);
    this.hemiLight.position.set(0, 50, 0);
    this.scene.add(this.hemiLight);

    // Cool sky fill light from opposite side so interior rooms & shadowed facades read cleanly
    const fillLight = new THREE.DirectionalLight(0xbedbff, 0.42);
    fillLight.position.set(-48, 34, -40);
    this.scene.add(fillLight);

    // Procedural sunlit sky dome with zenith-to-horizon gradient & warm afternoon sun halo
    this.skyDome = this.createSkyDome(this.sunLight.position.clone().normalize());
    this.scene.add(this.skyDome);

    this.boundResize = this.handleResize.bind(this);
    window.addEventListener('resize', this.boundResize);
  }

  private createSkyDome(sunDir: THREE.Vector3): THREE.Mesh {
    const skyGeo = new THREE.SphereGeometry(330, 32, 20);
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      fog: false,
      uniforms: {
        uZenithColor: { value: new THREE.Color(USTC_COLORS.SKY_ZENITH) },
        uHorizonColor: { value: new THREE.Color(USTC_COLORS.SKY_HORIZON) },
        uGroundColor: { value: new THREE.Color(0x9da7b3) },
        uSunColor: { value: new THREE.Color(USTC_COLORS.SUN_GLOW) },
        uSunDir: { value: sunDir },
      },
      vertexShader: /* glsl */ `
        varying vec3 vWorldDir;
        void main() {
          vec4 worldPos = modelMatrix * vec4(position, 1.0);
          vWorldDir = normalize(position);
          gl_Position = projectionMatrix * viewMatrix * worldPos;
        }
      `,
      fragmentShader: /* glsl */ `
        uniform vec3 uZenithColor;
        uniform vec3 uHorizonColor;
        uniform vec3 uGroundColor;
        uniform vec3 uSunColor;
        uniform vec3 uSunDir;
        varying vec3 vWorldDir;

        void main() {
          vec3 dir = normalize(vWorldDir);
          float h = dir.y;
          vec3 col;
          if (h >= 0.0) {
            float t = pow(clamp(h, 0.0, 1.0), 0.55);
            col = mix(uHorizonColor, uZenithColor, t);
          } else {
            float t = clamp(-h * 3.0, 0.0, 1.0);
            col = mix(uHorizonColor, uGroundColor, t);
          }

          // Warm golden sun halo & crisp solar disc
          float sunDot = max(dot(dir, normalize(uSunDir)), 0.0);
          float halo = pow(sunDot, 12.0) * 0.42 + pow(sunDot, 96.0) * 0.55;
          float disc = smoothstep(0.9985, 0.9996, sunDot) * 1.4;
          col += uSunColor * (halo + disc);

          gl_FragColor = vec4(col, 1.0);
        }
      `,
    });

    const mesh = new THREE.Mesh(skyGeo, skyMat);
    mesh.name = 'SkyDome';
    mesh.renderOrder = -100;
    return mesh;
  }

  setFixedUpdateCallback(cb: FixedUpdateCallback | null): void {
    this.fixedUpdateCb = cb;
  }

  setFrameUpdateCallback(cb: FrameUpdateCallback | null): void {
    this.frameUpdateCb = cb;
  }

  /**
   * Triggers a decaying camera screen-shake offset (additive to camera pose during render).
   */
  triggerScreenShake(intensity: number, duration: number): void {
    if (intensity <= 0 || duration <= 0) return;
    if (intensity >= this.shakeIntensity || this.shakeTimeRemaining <= 0) {
      this.shakeIntensity = intensity;
      this.shakeDuration = duration;
      this.shakeTimeRemaining = duration;
    }
  }

  /** Alias for triggerScreenShake for ergonomic cross-module integration. */
  addScreenShake(intensity: number, duration: number): void {
    this.triggerScreenShake(intensity, duration);
  }

  /** Immediately renders a single frame (helpful for deterministic stepping / screenshots). */
  renderOnce(): void {
    this.skyDome.position.copy(this.camera.position);
    this.renderer.render(this.scene, this.camera);
  }

  getFps(): number {
    return this.currentFps;
  }

  registerDebugHandle(handle: USTCGameDebugHandle): void {
    window.__USTC_GAME__ = handle;
  }

  start(): void {
    if (this.running) return;
    this.running = true;
    this.lastTime = performance.now();
    this.accumulator = 0;
    this.rafId = requestAnimationFrame(this.loop);
  }

  stop(): void {
    this.running = false;
    if (this.rafId !== null) {
      cancelAnimationFrame(this.rafId);
      this.rafId = null;
    }
  }

  private readonly loop = (now: number): void => {
    if (!this.running) return;
    this.rafId = requestAnimationFrame(this.loop);

    const rawDt = (now - this.lastTime) / 1000;
    this.lastTime = now;
    const dt = Math.min(Math.max(rawDt, 0), MAX_FRAME_DT);

    // Update FPS gauge (ignore outlier pauses > 0.25s such as tab switch or screenshot stalls)
    if (rawDt > 0 && rawDt <= 0.25) {
      this.fpsFrames++;
      this.fpsAccum += rawDt;
      if (this.fpsAccum >= 0.4) {
        this.currentFps = Math.max(1, Math.round(this.fpsFrames / this.fpsAccum));
        this.fpsFrames = 0;
        this.fpsAccum = 0;
      }
    }

    // Fixed-timestep simulation updates
    this.accumulator += dt;
    let subSteps = 0;
    while (this.accumulator >= FIXED_TIMESTEP && subSteps < 4) {
      if (this.fixedUpdateCb) {
        this.fixedUpdateCb(FIXED_TIMESTEP);
      }
      this.accumulator -= FIXED_TIMESTEP;
      subSteps++;
    }

    const alpha = this.accumulator / FIXED_TIMESTEP;
    if (this.frameUpdateCb) {
      this.frameUpdateCb(dt, alpha);
    }

    // Keep sky dome centered on camera so horizon never clips
    this.skyDome.position.copy(this.camera.position);

    // Apply transient screen shake only around render pass so caller camera pose stays clean
    const hasShake = this.updateScreenShake(dt);
    if (hasShake) {
      this.camera.position.add(this.shakeOffset);
    }

    this.renderer.render(this.scene, this.camera);

    if (hasShake) {
      this.camera.position.sub(this.shakeOffset);
    }
  };

  private updateScreenShake(dt: number): boolean {
    if (this.shakeTimeRemaining <= 0) return false;
    this.shakeTimeRemaining = Math.max(0, this.shakeTimeRemaining - dt);
    const ratio = this.shakeDuration > 0 ? this.shakeTimeRemaining / this.shakeDuration : 0;
    const amp = this.shakeIntensity * ratio * ratio;
    this.shakeOffset.set(
      (Math.random() - 0.5) * 2 * amp,
      (Math.random() - 0.5) * 2 * amp,
      (Math.random() - 0.5) * 2 * amp
    );
    return amp > 0.0005;
  }

  private handleResize(): void {
    const w = Math.max(window.innerWidth, 1);
    const h = Math.max(window.innerHeight, 1);
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h, false);
  }

  dispose(): void {
    this.stop();
    window.removeEventListener('resize', this.boundResize);
    this.skyDome.geometry.dispose();
    if (Array.isArray(this.skyDome.material)) {
      this.skyDome.material.forEach((m) => m.dispose());
    } else {
      this.skyDome.material.dispose();
    }
    this.renderer.dispose();
  }
}
