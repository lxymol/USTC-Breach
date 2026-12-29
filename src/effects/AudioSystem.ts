import type { EventBus } from '../core/events';
import type { MaterialType, Vec3, WeaponId } from '../core/types';

interface SpatialParams {
  gain: number;
  pan: number;
  distance: number;
  airCutoffHz: number;
}

interface ActiveZipVoice {
  osc: OscillatorNode;
  noise: AudioBufferSourceNode;
  gain: GainNode;
}

/**
 * Pure procedural Web Audio API sound engine for USTC Campus Combat.
 * Synthesizes realistic layered gunfire, mechanical reloads, grapple pneumatics/zip,
 * seismic demolition explosions, material impacts, heavy debris crush slams, surface
 * footsteps, and crisp tactical UI feedback — with zero external audio assets and
 * graceful silent no-op fallback in headless / non-WebAudio environments.
 */
export class AudioSystem {
  private readonly events: EventBus;
  private readonly unsubscribers: Array<() => void> = [];

  private ctx: AudioContext | null = null;
  private masterGain: GainNode | null = null;
  private compressor: DynamicsCompressorNode | null = null;

  // Reusable noise buffers (generated once upon AudioContext init)
  private whiteNoiseBuffer: AudioBuffer | null = null;
  private brownNoiseBuffer: AudioBuffer | null = null;

  private volume = 0.8;
  private muted = false;
  private disposed = false;

  // Listener pose for distance attenuation & stereo panning
  private listenerPos: Vec3 = { x: 0, y: 1.62, z: 0 };
  private listenerRight: Vec3 = { x: 1, y: 0, z: 0 };

  // Active sustained grapple cable zip voice so detach cuts it cleanly
  private activeGrappleZip: ActiveZipVoice | null = null;

  // Rate-limiting timestamps (seconds) to avoid clipping storms during mass collapses
  private lastImpactAt = 0;
  private lastFootstepAt = 0;
  private lastCrushAt = 0;

  private readonly boundUnlock: () => void;

  constructor(events: EventBus) {
    this.events = events;
    this.boundUnlock = () => {
      this.unlock();
    };

    if (typeof window !== 'undefined') {
      window.addEventListener('pointerdown', this.boundUnlock, { passive: true });
      window.addEventListener('keydown', this.boundUnlock, { passive: true });
      window.addEventListener('touchstart', this.boundUnlock, { passive: true });
    }

    this.subscribeEvents();
  }

  // ============================================================================
  // PUBLIC CONTROLS
  // ============================================================================

  /**
   * Initializes or resumes the Web Audio context cleanly on user gesture.
   */
  unlock(): void {
    if (this.disposed) return;
    if (!this.ctx) {
      this.initContext();
    }
    if (this.ctx && this.ctx.state === 'suspended') {
      this.ctx.resume().catch(() => {
        // Ignore browser autoplay rejection until next gesture
      });
    }
  }

  setVolume(v: number): void {
    this.volume = Math.max(0, Math.min(1, Number.isFinite(v) ? v : 0.8));
    this.applyMasterGain();
  }

  getVolume(): number {
    return this.volume;
  }

  setMuted(m: boolean): void {
    this.muted = Boolean(m);
    this.applyMasterGain();
  }

  isMuted(): boolean {
    return this.muted;
  }

  setListenerPosition(pos: Vec3, forward?: Vec3): void {
    this.listenerPos.x = pos.x;
    this.listenerPos.y = pos.y;
    this.listenerPos.z = pos.z;

    if (forward) {
      // right = normalize(forward x up(0,1,0)) = (-forward.z, 0, forward.x)
      const rx = -forward.z;
      const rz = forward.x;
      const len = Math.hypot(rx, rz);
      if (len > 1e-4) {
        this.listenerRight.x = rx / len;
        this.listenerRight.y = 0;
        this.listenerRight.z = rz / len;
      }
    }
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;

    for (const unsub of this.unsubscribers) {
      unsub();
    }
    this.unsubscribers.length = 0;

    if (typeof window !== 'undefined') {
      window.removeEventListener('pointerdown', this.boundUnlock);
      window.removeEventListener('keydown', this.boundUnlock);
      window.removeEventListener('touchstart', this.boundUnlock);
    }

    this.stopGrappleZip();

    if (this.ctx) {
      this.ctx.close().catch(() => {});
      this.ctx = null;
      this.masterGain = null;
      this.compressor = null;
    }
  }

  // ============================================================================
  // AUDIO CONTEXT & ROUTING SETUP
  // ============================================================================

  private initContext(): void {
    if (typeof window === 'undefined') return;
    const AudioCtxCtor =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtxCtor) return;

    try {
      const ctx = new AudioCtxCtor();
      const compressor = ctx.createDynamicsCompressor();
      compressor.threshold.value = -10;
      compressor.knee.value = 18;
      compressor.ratio.value = 8;
      compressor.attack.value = 0.003;
      compressor.release.value = 0.16;

      const masterGain = ctx.createGain();
      masterGain.gain.value = this.muted ? 0 : this.volume;

      compressor.connect(masterGain);
      masterGain.connect(ctx.destination);

      this.ctx = ctx;
      this.compressor = compressor;
      this.masterGain = masterGain;

      this.whiteNoiseBuffer = this.createNoiseBuffer(ctx, 2.4, false);
      this.brownNoiseBuffer = this.createNoiseBuffer(ctx, 2.6, true);
    } catch {
      // Headless / blocked AudioContext: stay silently disabled
      this.ctx = null;
    }
  }

  private createNoiseBuffer(
    ctx: AudioContext,
    durationSec: number,
    brownian: boolean
  ): AudioBuffer {
    const length = Math.max(1, Math.floor(ctx.sampleRate * durationSec));
    const buffer = ctx.createBuffer(1, length, ctx.sampleRate);
    const data = buffer.getChannelData(0);
    if (!brownian) {
      for (let i = 0; i < length; i++) {
        data[i] = Math.random() * 2 - 1;
      }
    } else {
      let last = 0;
      for (let i = 0; i < length; i++) {
        const white = Math.random() * 2 - 1;
        last = (last + 0.06 * white) / 1.06;
        data[i] = Math.max(-1, Math.min(1, last * 3.4));
      }
    }
    return buffer;
  }

  private applyMasterGain(): void {
    if (!this.ctx || !this.masterGain) return;
    const now = this.ctx.currentTime;
    const target = this.muted ? 0 : this.volume;
    this.masterGain.gain.setTargetAtTime(target, now, 0.015);
  }

  private ready(): AudioContext | null {
    if (this.disposed || this.muted || this.volume <= 0.001) return null;
    if (!this.ctx) {
      this.initContext();
    }
    if (!this.ctx || !this.compressor) return null;
    if (this.ctx.state === 'suspended') {
      return null;
    }
    return this.ctx;
  }

  private createOutputBus(gainValue: number, pan: number): GainNode {
    const ctx = this.ctx!;
    const out = ctx.createGain();
    out.gain.value = gainValue;

    if (typeof ctx.createStereoPanner === 'function' && Math.abs(pan) > 0.02) {
      const panner = ctx.createStereoPanner();
      panner.pan.value = Math.max(-0.92, Math.min(0.92, pan));
      out.connect(panner);
      panner.connect(this.compressor!);
    } else {
      out.connect(this.compressor!);
    }
    return out;
  }

  private computeSpatial(
    pos: Vec3,
    refDist: number,
    maxDist: number,
    isPlayerLocal = false
  ): SpatialParams {
    if (isPlayerLocal) {
      return { gain: 1.0, pan: 0, distance: 0, airCutoffHz: 18000 };
    }
    const dx = pos.x - this.listenerPos.x;
    const dy = pos.y - this.listenerPos.y;
    const dz = pos.z - this.listenerPos.z;
    const dist = Math.hypot(dx, dy, dz);
    if (dist >= maxDist) {
      return { gain: 0, pan: 0, distance: dist, airCutoffHz: 900 };
    }
    // Smooth inverse distance falloff tapering cleanly to 0 at maxDist
    const inv = refDist / (refDist + Math.max(0, dist - refDist * 0.4));
    const edgeFade = Math.max(0, 1 - Math.pow(dist / maxDist, 2.2));
    const gain = Math.min(1, inv * edgeFade);

    let pan = 0;
    if (dist > 0.35) {
      const nx = dx / dist;
      const nz = dz / dist;
      pan = nx * this.listenerRight.x + nz * this.listenerRight.z;
    }
    // Subtle high-frequency air absorption with distance
    const distRatio = Math.min(1, dist / maxDist);
    const airCutoffHz = 16000 * Math.pow(1 - distRatio * 0.86, 2) + 950;
    return { gain, pan, distance: dist, airCutoffHz };
  }

  private subscribeEvents(): void {
    this.unsubscribers.push(
      this.events.on('audio:gunshot', ({ weapon, position, isPlayer }) => {
        this.playGunshot(weapon, position, isPlayer);
      }),
      this.events.on('audio:reload', ({ weapon, position }) => {
        this.playReload(weapon, position);
      }),
      this.events.on('audio:grapple', ({ phase, position }) => {
        this.playGrapple(phase, position);
      }),
      this.events.on('audio:bomb', ({ phase, position, radius }) => {
        this.playBomb(phase, position, radius);
      }),
      this.events.on('audio:impact', ({ material, position, intensity }) => {
        this.playImpact(material, position, intensity);
      }),
      this.events.on('audio:debrisCrush', ({ position, intensity }) => {
        this.playDebrisCrush(position, intensity);
      }),
      this.events.on('audio:footstep', ({ material, position, isPlayer }) => {
        this.playFootstep(material, position, isPlayer);
      }),
      this.events.on('audio:ui', ({ kind }) => {
        this.playUI(kind);
      })
    );
  }

  // ============================================================================
  // PROCEDURAL SFX SYNTHESIZERS
  // ============================================================================

  private playGunshot(weapon: WeaponId, position: Vec3, isPlayer: boolean): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer || !this.brownNoiseBuffer) return;

    const spatial = this.computeSpatial(position, 9, 88, isPlayer);
    if (spatial.gain < 0.015) return;

    const now = ctx.currentTime;
    const pitchVar = 0.94 + Math.random() * 0.12;
    const bus = this.createOutputBus((isPlayer ? 0.62 : 0.48) * spatial.gain, spatial.pan);

    if (weapon === 'shotgun') {
      // Heavy M870 booming blast
      // 1. Sub-chest boom drop
      const bodyOsc = ctx.createOscillator();
      const bodyGain = ctx.createGain();
      bodyOsc.type = 'triangle';
      bodyOsc.frequency.setValueAtTime(132 * pitchVar, now);
      bodyOsc.frequency.exponentialRampToValueAtTime(34, now + 0.22);
      bodyGain.gain.setValueAtTime(0.95, now);
      bodyGain.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
      bodyOsc.connect(bodyGain);
      bodyGain.connect(bus);
      bodyOsc.start(now);
      bodyOsc.stop(now + 0.26);

      // 2. Massive filtered blast roar
      const roar = ctx.createBufferSource();
      roar.buffer = this.whiteNoiseBuffer;
      const roarFilter = ctx.createBiquadFilter();
      roarFilter.type = 'lowpass';
      roarFilter.frequency.setValueAtTime(Math.min(2800, spatial.airCutoffHz), now);
      roarFilter.frequency.exponentialRampToValueAtTime(220, now + 0.34);
      const roarGain = ctx.createGain();
      roarGain.gain.setValueAtTime(0.95, now);
      roarGain.gain.exponentialRampToValueAtTime(0.001, now + 0.38);
      roar.connect(roarFilter);
      roarFilter.connect(roarGain);
      roarGain.connect(bus);
      roar.start(now, Math.random() * 0.8, 0.4);

      // 3. Sharp muzzle transient crack
      const snap = ctx.createBufferSource();
      snap.buffer = this.whiteNoiseBuffer;
      const snapFilter = ctx.createBiquadFilter();
      snapFilter.type = 'bandpass';
      snapFilter.frequency.setValueAtTime(1550 * pitchVar, now);
      snapFilter.Q.value = 1.1;
      const snapGain = ctx.createGain();
      snapGain.gain.setValueAtTime(0.75, now);
      snapGain.gain.exponentialRampToValueAtTime(0.001, now + 0.075);
      snap.connect(snapFilter);
      snapFilter.connect(snapGain);
      snapGain.connect(bus);
      snap.start(now, Math.random() * 0.8, 0.09);

      // 4. Tactile pump-action "chk-chk" slide (player only)
      if (isPlayer) {
        this.scheduleMetallicClick(ctx, bus, now + 0.26, 1750, 0.18, 0.045);
        this.scheduleMetallicClick(ctx, bus, now + 0.39, 2250, 0.22, 0.05);
      }
      return;
    }

    // QBZ-191 Assault Rifle layered crack
    // 1. High-energy supersonic transient crack
    const crack = ctx.createBufferSource();
    crack.buffer = this.whiteNoiseBuffer;
    const crackFilter = ctx.createBiquadFilter();
    crackFilter.type = 'bandpass';
    crackFilter.frequency.setValueAtTime(Math.min(2400 * pitchVar, spatial.airCutoffHz), now);
    crackFilter.frequency.exponentialRampToValueAtTime(620, now + 0.065);
    crackFilter.Q.value = 0.85;
    const crackGain = ctx.createGain();
    crackGain.gain.setValueAtTime(0.88, now);
    crackGain.gain.exponentialRampToValueAtTime(0.001, now + 0.085);
    crack.connect(crackFilter);
    crackFilter.connect(crackGain);
    crackGain.connect(bus);
    crack.start(now, Math.random() * 1.1, 0.1);

    // 2. Low-mid punchy muzzle body
    const punch = ctx.createOscillator();
    const punchGain = ctx.createGain();
    punch.type = 'triangle';
    punch.frequency.setValueAtTime(195 * pitchVar, now);
    punch.frequency.exponentialRampToValueAtTime(54, now + 0.088);
    punchGain.gain.setValueAtTime(0.68, now);
    punchGain.gain.exponentialRampToValueAtTime(0.001, now + 0.098);
    punch.connect(punchGain);
    punchGain.connect(bus);
    punch.start(now);
    punch.stop(now + 0.11);

    // 3. Metallic bolt / receiver ping
    if (isPlayer) {
      const bolt = ctx.createOscillator();
      const boltGain = ctx.createGain();
      bolt.type = 'square';
      bolt.frequency.setValueAtTime(3150 * pitchVar, now + 0.004);
      bolt.frequency.exponentialRampToValueAtTime(1850, now + 0.032);
      const boltFilter = ctx.createBiquadFilter();
      boltFilter.type = 'bandpass';
      boltFilter.frequency.value = 2800;
      boltFilter.Q.value = 3.2;
      boltGain.gain.setValueAtTime(0.14, now + 0.004);
      boltGain.gain.exponentialRampToValueAtTime(0.001, now + 0.036);
      bolt.connect(boltFilter);
      boltFilter.connect(boltGain);
      boltGain.connect(bus);
      bolt.start(now + 0.004);
      bolt.stop(now + 0.04);
    }

    // 4. Campus courtyard slap-back acoustic tail
    const tail = ctx.createBufferSource();
    tail.buffer = this.brownNoiseBuffer;
    const tailFilter = ctx.createBiquadFilter();
    tailFilter.type = 'lowpass';
    tailFilter.frequency.setValueAtTime(Math.min(1100, spatial.airCutoffHz), now + 0.02);
    tailFilter.frequency.exponentialRampToValueAtTime(240, now + 0.24);
    const tailGain = ctx.createGain();
    tailGain.gain.setValueAtTime(0.28, now + 0.015);
    tailGain.gain.exponentialRampToValueAtTime(0.001, now + 0.25);
    tail.connect(tailFilter);
    tailFilter.connect(tailGain);
    tailGain.connect(bus);
    tail.start(now + 0.015, Math.random() * 0.9, 0.26);
  }

  private playReload(weapon: WeaponId, position?: Vec3): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer) return;

    const spatial = position
      ? this.computeSpatial(position, 6, 26, false)
      : { gain: 1, pan: 0, distance: 0, airCutoffHz: 18000 };
    if (spatial.gain < 0.04) return;

    const now = ctx.currentTime;
    const bus = this.createOutputBus(0.45 * spatial.gain, spatial.pan);

    if (weapon === 'shotgun') {
      // Shell tube insertions + heavy pump rack
      this.scheduleMetallicClick(ctx, bus, now + 0.14, 1450, 0.26, 0.045);
      this.scheduleMetallicClick(ctx, bus, now + 0.56, 1520, 0.26, 0.045);
      this.scheduleMetallicClick(ctx, bus, now + 0.98, 1580, 0.26, 0.045);
      this.scheduleMetallicClick(ctx, bus, now + 1.48, 1800, 0.34, 0.07);
      this.scheduleMetallicClick(ctx, bus, now + 1.66, 2350, 0.38, 0.065);
      return;
    }

    // 3-stage rifle reload:
    // Stage 1: Mag release click + slide out
    this.scheduleMetallicClick(ctx, bus, now + 0.08, 2200, 0.25, 0.04);
    this.scheduleSlideNoise(ctx, bus, now + 0.15, 1100, 750, 0.14, 0.16);

    // Stage 2: Mag-in firm clunk + latch snap
    this.scheduleThud(ctx, bus, now + 0.88, 210, 88, 0.42, 0.09);
    this.scheduleMetallicClick(ctx, bus, now + 0.91, 2500, 0.34, 0.05);

    // Stage 3: Bolt-rack slide back & slam forward
    this.scheduleSlideNoise(ctx, bus, now + 1.38, 1800, 2600, 0.11, 0.22);
    this.scheduleMetallicClick(ctx, bus, now + 1.54, 2900, 0.4, 0.055);
  }

  private playGrapple(phase: 'fire' | 'attach' | 'detach', position: Vec3): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer) return;

    const spatial = this.computeSpatial(position, 12, 60, false);
    if (spatial.gain < 0.02) return;
    const now = ctx.currentTime;
    const bus = this.createOutputBus(0.52 * spatial.gain, spatial.pan);

    if (phase === 'fire') {
      this.stopGrappleZip();
      // Pneumatic compressed-air burst
      const air = ctx.createBufferSource();
      air.buffer = this.whiteNoiseBuffer;
      const airFilter = ctx.createBiquadFilter();
      airFilter.type = 'highpass';
      airFilter.frequency.setValueAtTime(1600, now);
      const airGain = ctx.createGain();
      airGain.gain.setValueAtTime(0.45, now);
      airGain.gain.exponentialRampToValueAtTime(0.001, now + 0.18);
      air.connect(airFilter);
      airFilter.connect(airGain);
      airGain.connect(bus);
      air.start(now, 0, 0.2);

      // Metallic claw launch spring chirp
      const claw = ctx.createOscillator();
      const clawGain = ctx.createGain();
      claw.type = 'sawtooth';
      claw.frequency.setValueAtTime(620, now);
      claw.frequency.exponentialRampToValueAtTime(2200, now + 0.12);
      const clawFilter = ctx.createBiquadFilter();
      clawFilter.type = 'bandpass';
      clawFilter.frequency.value = 1800;
      clawFilter.Q.value = 2.4;
      clawGain.gain.setValueAtTime(0.32, now);
      clawGain.gain.exponentialRampToValueAtTime(0.001, now + 0.14);
      claw.connect(clawFilter);
      clawFilter.connect(clawGain);
      clawGain.connect(bus);
      claw.start(now);
      claw.stop(now + 0.15);
      return;
    }

    if (phase === 'attach') {
      // Crisp metallic anchor latch clang (inharmonic partials)
      const freqs = [960, 1520, 2380];
      for (let i = 0; i < freqs.length; i++) {
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = i === 0 ? 'triangle' : 'sine';
        osc.frequency.setValueAtTime(freqs[i], now);
        g.gain.setValueAtTime(0.28 / (i + 1), now);
        g.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
        osc.connect(g);
        g.connect(bus);
        osc.start(now);
        osc.stop(now + 0.17);
      }

      // Rising tension motorized cable zip whir
      this.stopGrappleZip();
      const zipOsc = ctx.createOscillator();
      zipOsc.type = 'sawtooth';
      zipOsc.frequency.setValueAtTime(220, now + 0.03);
      zipOsc.frequency.exponentialRampToValueAtTime(860, now + 0.72);
      const zipFilter = ctx.createBiquadFilter();
      zipFilter.type = 'bandpass';
      zipFilter.frequency.setValueAtTime(900, now + 0.03);
      zipFilter.frequency.exponentialRampToValueAtTime(2600, now + 0.72);
      zipFilter.Q.value = 2.8;

      const zipNoise = ctx.createBufferSource();
      zipNoise.buffer = this.whiteNoiseBuffer;
      const noiseFilter = ctx.createBiquadFilter();
      noiseFilter.type = 'bandpass';
      noiseFilter.frequency.setValueAtTime(2400, now + 0.03);
      noiseFilter.Q.value = 1.6;

      const zipGain = ctx.createGain();
      zipGain.gain.setValueAtTime(0.001, now + 0.03);
      zipGain.gain.linearRampToValueAtTime(0.24, now + 0.11);
      zipGain.gain.exponentialRampToValueAtTime(0.001, now + 1.15);

      zipOsc.connect(zipFilter);
      zipFilter.connect(zipGain);
      zipNoise.connect(noiseFilter);
      noiseFilter.connect(zipGain);
      zipGain.connect(bus);

      zipOsc.start(now + 0.03);
      zipOsc.stop(now + 1.18);
      zipNoise.start(now + 0.03, 0, 1.15);

      this.activeGrappleZip = { osc: zipOsc, noise: zipNoise, gain: zipGain };
      zipOsc.onended = () => {
        if (this.activeGrappleZip?.osc === zipOsc) {
          this.activeGrappleZip = null;
        }
      };
      return;
    }

    // phase === 'detach': quick cable release whoosh + ratchet click
    this.stopGrappleZip();
    this.scheduleSlideNoise(ctx, bus, now, 1800, 520, 0.24, 0.22);
    this.scheduleMetallicClick(ctx, bus, now, 1650, 0.22, 0.035);
  }

  private stopGrappleZip(): void {
    if (!this.activeGrappleZip || !this.ctx) return;
    const { osc, noise, gain } = this.activeGrappleZip;
    const now = this.ctx.currentTime;
    try {
      gain.gain.cancelScheduledValues(now);
      gain.gain.setTargetAtTime(0.0001, now, 0.02);
      osc.stop(now + 0.07);
      noise.stop(now + 0.07);
    } catch {
      // Already stopped
    }
    this.activeGrappleZip = null;
  }

  private playBomb(phase: 'launch' | 'explode', position: Vec3, radius = 7.5): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer || !this.brownNoiseBuffer) return;

    const now = ctx.currentTime;

    if (phase === 'launch') {
      const spatial = this.computeSpatial(position, 10, 52, false);
      if (spatial.gain < 0.02) return;
      const bus = this.createOutputBus(0.58 * spatial.gain, spatial.pan);

      // Pneumatic launcher tube thump
      this.scheduleThud(ctx, bus, now, 168, 52, 0.72, 0.16);
      this.scheduleSlideNoise(ctx, bus, now, 950, 420, 0.26, 0.18);

      // Crisp tactical arming beep
      const beep = ctx.createOscillator();
      const beepGain = ctx.createGain();
      beep.type = 'sine';
      beep.frequency.setValueAtTime(1480, now + 0.04);
      beepGain.gain.setValueAtTime(0.14, now + 0.04);
      beepGain.gain.exponentialRampToValueAtTime(0.001, now + 0.11);
      beep.connect(beepGain);
      beepGain.connect(bus);
      beep.start(now + 0.04);
      beep.stop(now + 0.12);
      return;
    }

    // phase === 'explode': Massive layered seismic demolition explosion!
    const blastMaxDist = Math.max(95, radius * 14);
    const spatial = this.computeSpatial(position, 14, blastMaxDist, false);
    if (spatial.gain < 0.015) return;

    const power = Math.max(0.75, Math.min(1.45, radius / 7.0));
    const bus = this.createOutputBus(0.95 * spatial.gain * power, spatial.pan);

    // Layer 1: 45Hz seismic sub-bass shockwave drop
    const sub = ctx.createOscillator();
    const subGain = ctx.createGain();
    sub.type = 'sine';
    sub.frequency.setValueAtTime(98, now);
    sub.frequency.exponentialRampToValueAtTime(42, now + 0.22);
    sub.frequency.exponentialRampToValueAtTime(28, now + 0.92);
    subGain.gain.setValueAtTime(1.15, now);
    subGain.gain.exponentialRampToValueAtTime(0.001, now + 0.98);
    sub.connect(subGain);
    subGain.connect(bus);
    sub.start(now);
    sub.stop(now + 1.0);

    // Layer 2: Instant supersonic detonation crack
    const crack = ctx.createBufferSource();
    crack.buffer = this.whiteNoiseBuffer;
    const crackFilter = ctx.createBiquadFilter();
    crackFilter.type = 'lowpass';
    crackFilter.frequency.setValueAtTime(Math.min(4800, spatial.airCutoffHz), now);
    crackFilter.frequency.exponentialRampToValueAtTime(320, now + 0.18);
    const crackGain = ctx.createGain();
    crackGain.gain.setValueAtTime(1.0, now);
    crackGain.gain.exponentialRampToValueAtTime(0.001, now + 0.22);
    crack.connect(crackFilter);
    crackFilter.connect(crackGain);
    crackGain.connect(bus);
    crack.start(now, Math.random() * 0.5, 0.24);

    // Layer 3: Rolling deep filtered roaring blast tail
    const roar = ctx.createBufferSource();
    roar.buffer = this.brownNoiseBuffer;
    const roarFilter = ctx.createBiquadFilter();
    roarFilter.type = 'lowpass';
    roarFilter.frequency.setValueAtTime(Math.min(1450, spatial.airCutoffHz), now);
    roarFilter.frequency.exponentialRampToValueAtTime(135, now + 1.65);
    const roarGain = ctx.createGain();
    roarGain.gain.setValueAtTime(0.92, now + 0.015);
    roarGain.gain.exponentialRampToValueAtTime(0.001, now + 1.75);
    roar.connect(roarFilter);
    roarFilter.connect(roarGain);
    roarGain.connect(bus);
    roar.start(now, Math.random() * 0.5, 1.8);

    // Layer 4: Rubble & masonry debris crackle tail
    for (let i = 0; i < 6; i++) {
      const delay = 0.18 + i * 0.14 + Math.random() * 0.12;
      const crackle = ctx.createBufferSource();
      crackle.buffer = this.whiteNoiseBuffer;
      const cf = ctx.createBiquadFilter();
      cf.type = 'bandpass';
      cf.frequency.value = 600 + Math.random() * 1400;
      cf.Q.value = 2.0;
      const cg = ctx.createGain();
      const peak = 0.24 * (1 - i * 0.12);
      cg.gain.setValueAtTime(peak, now + delay);
      cg.gain.exponentialRampToValueAtTime(0.001, now + delay + 0.09);
      crackle.connect(cf);
      cf.connect(cg);
      cg.connect(bus);
      crackle.start(now + delay, Math.random() * 1.2, 0.1);
    }
  }

  private playImpact(material: MaterialType, position: Vec3, intensity: number): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer) return;

    const now = ctx.currentTime;
    if (now - this.lastImpactAt < 0.028) return;
    this.lastImpactAt = now;

    const spatial = this.computeSpatial(position, 7, 52, false);
    if (spatial.gain < 0.02) return;

    const clamped = Math.max(0.2, Math.min(1.5, intensity));
    const bus = this.createOutputBus(0.45 * spatial.gain * clamped, spatial.pan);

    if (material === 'glass') {
      // Crisp crystalline glass shatter chimes + tinkling cascade
      const chimeFreqs = [2780, 3540, 4420, 5280, 6190, 3910];
      for (let i = 0; i < chimeFreqs.length; i++) {
        const delay = i * 0.024 + Math.random() * 0.03;
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = 'sine';
        osc.frequency.setValueAtTime(chimeFreqs[i] * (0.92 + Math.random() * 0.16), now + delay);
        g.gain.setValueAtTime(0.18, now + delay);
        g.gain.exponentialRampToValueAtTime(0.001, now + delay + 0.18 + Math.random() * 0.14);
        osc.connect(g);
        g.connect(bus);
        osc.start(now + delay);
        osc.stop(now + delay + 0.34);
      }
      // Sparkling high-frequency shatter wash
      const burst = ctx.createBufferSource();
      burst.buffer = this.whiteNoiseBuffer;
      const hp = ctx.createBiquadFilter();
      hp.type = 'highpass';
      hp.frequency.value = 3400;
      const bg = ctx.createGain();
      bg.gain.setValueAtTime(0.42, now);
      bg.gain.exponentialRampToValueAtTime(0.001, now + 0.28);
      burst.connect(hp);
      hp.connect(bg);
      bg.connect(bus);
      burst.start(now, Math.random(), 0.3);
      return;
    }

    if (material === 'metal') {
      // Metallic ricochet ping
      const base = 1850 + Math.random() * 900;
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(base, now);
      osc.frequency.exponentialRampToValueAtTime(base * 0.62, now + 0.19);
      g.gain.setValueAtTime(0.32, now);
      g.gain.exponentialRampToValueAtTime(0.001, now + 0.21);
      osc.connect(g);
      g.connect(bus);
      osc.start(now);
      osc.stop(now + 0.22);
      this.scheduleMetallicClick(ctx, bus, now, 3200, 0.28, 0.04);
      return;
    }

    if (material === 'wood') {
      // Hollow resonant wood crack
      this.scheduleThud(ctx, bus, now, 320, 118, 0.45, 0.11);
      this.scheduleSlideNoise(ctx, bus, now, 1600, 520, 0.34, 0.12);
      return;
    }

    if (material === 'foliage') {
      this.scheduleSlideNoise(ctx, bus, now, 2200, 1200, 0.22, 0.14);
      return;
    }

    // Concrete / brick / stone / ground: punchy stone thud + gravel chip
    this.scheduleThud(ctx, bus, now, 175, 58, 0.5, 0.11);
    const chip = ctx.createBufferSource();
    chip.buffer = this.whiteNoiseBuffer;
    const cf = ctx.createBiquadFilter();
    cf.type = 'bandpass';
    cf.frequency.setValueAtTime(1150 + Math.random() * 500, now);
    cf.Q.value = 1.4;
    const cg = ctx.createGain();
    cg.gain.setValueAtTime(0.45, now);
    cg.gain.exponentialRampToValueAtTime(0.001, now + 0.13);
    chip.connect(cf);
    cf.connect(cg);
    cg.connect(bus);
    chip.start(now, Math.random(), 0.15);
  }

  private playDebrisCrush(position: Vec3, intensity: number): void {
    const ctx = this.ready();
    if (!ctx || !this.brownNoiseBuffer || !this.whiteNoiseBuffer) return;

    const now = ctx.currentTime;
    if (now - this.lastCrushAt < 0.08) return;
    this.lastCrushAt = now;

    const spatial = this.computeSpatial(position, 10, 62, false);
    if (spatial.gain < 0.02) return;

    const power = Math.max(0.5, Math.min(1.5, intensity));
    const bus = this.createOutputBus(0.85 * spatial.gain * power, spatial.pan);

    // Bone-rattling low concrete slam
    const slam = ctx.createOscillator();
    const slamGain = ctx.createGain();
    slam.type = 'triangle';
    slam.frequency.setValueAtTime(115, now);
    slam.frequency.exponentialRampToValueAtTime(32, now + 0.28);
    slamGain.gain.setValueAtTime(1.0, now);
    slamGain.gain.exponentialRampToValueAtTime(0.001, now + 0.34);
    slam.connect(slamGain);
    slamGain.connect(bus);
    slam.start(now);
    slam.stop(now + 0.36);

    // Heavy stone crunch & settling rubble rumble
    const crunch = ctx.createBufferSource();
    crunch.buffer = this.brownNoiseBuffer;
    const cf = ctx.createBiquadFilter();
    cf.type = 'lowpass';
    cf.frequency.setValueAtTime(920, now);
    cf.frequency.exponentialRampToValueAtTime(140, now + 0.55);
    const cg = ctx.createGain();
    cg.gain.setValueAtTime(0.88, now);
    cg.gain.exponentialRampToValueAtTime(0.001, now + 0.62);
    crunch.connect(cf);
    cf.connect(cg);
    cg.connect(bus);
    crunch.start(now, Math.random() * 0.6, 0.65);

    // Gritty high-mid stone fracture snap
    this.scheduleSlideNoise(ctx, bus, now, 1800, 420, 0.42, 0.16);
  }

  private playFootstep(material: MaterialType, position: Vec3, isPlayer: boolean): void {
    const ctx = this.ready();
    if (!ctx || !this.whiteNoiseBuffer) return;

    const now = ctx.currentTime;
    if (!isPlayer && now - this.lastFootstepAt < 0.08) return;
    if (!isPlayer) this.lastFootstepAt = now;

    const spatial = this.computeSpatial(position, 4.5, 24, isPlayer);
    if (spatial.gain < 0.03) return;

    const bus = this.createOutputBus((isPlayer ? 0.16 : 0.13) * spatial.gain, spatial.pan);
    const varPitch = 0.88 + Math.random() * 0.24;

    if (material === 'foliage') {
      // Soft grass rustle
      this.scheduleSlideNoise(ctx, bus, now, 1900 * varPitch, 900, 0.55, 0.085);
      return;
    }

    if (material === 'wood') {
      this.scheduleThud(ctx, bus, now, 215 * varPitch, 95, 0.62, 0.065);
      this.scheduleSlideNoise(ctx, bus, now, 950, 520, 0.24, 0.055);
      return;
    }

    if (material === 'metal') {
      this.scheduleThud(ctx, bus, now, 260 * varPitch, 140, 0.4, 0.05);
      this.scheduleMetallicClick(ctx, bus, now, 2100 * varPitch, 0.28, 0.04);
      return;
    }

    // Granite / concrete / brick / ground crisp boot tap
    this.scheduleThud(ctx, bus, now, 155 * varPitch, 68, 0.58, 0.055);
    this.scheduleSlideNoise(ctx, bus, now, 1450 * varPitch, 720, 0.3, 0.05);
  }

  private playUI(kind: 'hit' | 'headshot' | 'kill' | 'click'): void {
    const ctx = this.ready();
    if (!ctx) return;

    const now = ctx.currentTime;
    const bus = this.createOutputBus(0.42, 0);

    if (kind === 'click') {
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(1320, now);
      osc.frequency.exponentialRampToValueAtTime(860, now + 0.022);
      g.gain.setValueAtTime(0.22, now);
      g.gain.exponentialRampToValueAtTime(0.001, now + 0.026);
      osc.connect(g);
      g.connect(bus);
      osc.start(now);
      osc.stop(now + 0.03);
      return;
    }

    if (kind === 'hit') {
      // Crisp tactical hitmarker tick
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(2250, now);
      osc.frequency.exponentialRampToValueAtTime(980, now + 0.032);
      g.gain.setValueAtTime(0.55, now);
      g.gain.exponentialRampToValueAtTime(0.001, now + 0.038);
      osc.connect(g);
      g.connect(bus);
      osc.start(now);
      osc.stop(now + 0.045);
      return;
    }

    if (kind === 'headshot') {
      // Metallic headshot bell-dink + crisp tick
      const freqs = [1980, 3960, 2970];
      for (let i = 0; i < freqs.length; i++) {
        const osc = ctx.createOscillator();
        const g = ctx.createGain();
        osc.type = i === 0 ? 'triangle' : 'sine';
        osc.frequency.setValueAtTime(freqs[i], now);
        g.gain.setValueAtTime(0.36 / (i + 1), now);
        g.gain.exponentialRampToValueAtTime(0.001, now + 0.16);
        osc.connect(g);
        g.connect(bus);
        osc.start(now);
        osc.stop(now + 0.18);
      }
      return;
    }

    // kind === 'kill': Satisfying tactical rising confirm chord
    const notes: Array<[number, number, number]> = [
      [659.25, 0.0, 0.16],
      [987.77, 0.03, 0.2],
      [1318.5, 0.07, 0.28],
    ];
    for (const [freq, delay, dur] of notes) {
      const osc = ctx.createOscillator();
      const g = ctx.createGain();
      osc.type = 'triangle';
      osc.frequency.setValueAtTime(freq, now + delay);
      g.gain.setValueAtTime(0.28, now + delay);
      g.gain.exponentialRampToValueAtTime(0.001, now + delay + dur);
      osc.connect(g);
      g.connect(bus);
      osc.start(now + delay);
      osc.stop(now + delay + dur + 0.02);
    }
  }

  // ============================================================================
  // SYNTH BUILDING BLOCKS
  // ============================================================================

  private scheduleThud(
    ctx: AudioContext,
    dest: AudioNode,
    startTime: number,
    startHz: number,
    endHz: number,
    peakGain: number,
    duration: number
  ): void {
    const osc = ctx.createOscillator();
    const g = ctx.createGain();
    osc.type = 'sine';
    osc.frequency.setValueAtTime(startHz, startTime);
    osc.frequency.exponentialRampToValueAtTime(Math.max(20, endHz), startTime + duration);
    g.gain.setValueAtTime(peakGain, startTime);
    g.gain.exponentialRampToValueAtTime(0.001, startTime + duration);
    osc.connect(g);
    g.connect(dest);
    osc.start(startTime);
    osc.stop(startTime + duration + 0.01);
  }

  private scheduleMetallicClick(
    ctx: AudioContext,
    dest: AudioNode,
    startTime: number,
    freqHz: number,
    peakGain: number,
    duration: number
  ): void {
    if (!this.whiteNoiseBuffer) return;
    const src = ctx.createBufferSource();
    src.buffer = this.whiteNoiseBuffer;
    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(freqHz, startTime);
    filter.Q.value = 5.5;
    const g = ctx.createGain();
    g.gain.setValueAtTime(peakGain, startTime);
    g.gain.exponentialRampToValueAtTime(0.001, startTime + duration);
    src.connect(filter);
    filter.connect(g);
    g.connect(dest);
    src.start(startTime, Math.random() * 0.8, duration + 0.02);
  }

  private scheduleSlideNoise(
    ctx: AudioContext,
    dest: AudioNode,
    startTime: number,
    startHz: number,
    endHz: number,
    peakGain: number,
    duration: number
  ): void {
    if (!this.whiteNoiseBuffer) return;
    const src = ctx.createBufferSource();
    src.buffer = this.whiteNoiseBuffer;
    const filter = ctx.createBiquadFilter();
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(startHz, startTime);
    filter.frequency.exponentialRampToValueAtTime(Math.max(120, endHz), startTime + duration);
    filter.Q.value = 1.6;
    const g = ctx.createGain();
    g.gain.setValueAtTime(peakGain, startTime);
    g.gain.exponentialRampToValueAtTime(0.001, startTime + duration);
    src.connect(filter);
    filter.connect(g);
    g.connect(dest);
    src.start(startTime, Math.random() * 0.8, duration + 0.02);
  }
}
