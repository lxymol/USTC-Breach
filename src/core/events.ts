import type {
  DamageInfo,
  DamageSource,
  GamePhase,
  MatchConfig,
  MaterialType,
  TeamId,
  Vec3,
  WeaponId,
} from './types';

export interface GameEventMap {
  // Visual Effects (VFX)
  'vfx:bulletImpact': {
    point: Vec3;
    normal: Vec3;
    material: MaterialType;
    isEntity: boolean;
  };
  'vfx:tracer': {
    from: Vec3;
    to: Vec3;
    color?: number;
    isBomb?: boolean;
  };
  'vfx:muzzleFlash': {
    position: Vec3;
    direction: Vec3;
  };
  'vfx:explosion': {
    position: Vec3;
    radius: number;
    intensity: number;
  };
  'vfx:debrisBreak': {
    position: Vec3;
    halfExtents: Vec3;
    material: MaterialType;
    count: number;
  };
  'vfx:glassShatter': {
    position: Vec3;
    normal: Vec3;
    size: number;
  };
  'vfx:treeFall': {
    position: Vec3;
    direction: Vec3;
    isCherryBlossom: boolean;
  };
  'vfx:screenShake': {
    intensity: number;
    duration: number;
  };
  'vfx:hitMarker': {
    isKill: boolean;
    isHeadshot: boolean;
    isDebris?: boolean;
  };
  'vfx:damageIndicator': {
    sourcePos: Vec3;
    amount: number;
    source: DamageSource;
  };

  // Procedural WebAudio
  'audio:gunshot': {
    weapon: WeaponId;
    position: Vec3;
    isPlayer: boolean;
  };
  'audio:reload': {
    weapon: WeaponId;
    position?: Vec3;
  };
  'audio:grapple': {
    phase: 'fire' | 'attach' | 'detach';
    position: Vec3;
  };
  'audio:bomb': {
    phase: 'launch' | 'explode';
    position: Vec3;
    radius?: number;
  };
  'audio:impact': {
    material: MaterialType;
    position: Vec3;
    intensity: number;
  };
  'audio:debrisCrush': {
    position: Vec3;
    intensity: number;
  };
  'audio:footstep': {
    material: MaterialType;
    position: Vec3;
    isPlayer: boolean;
  };
  'audio:ui': {
    kind: 'hit' | 'headshot' | 'kill' | 'click';
  };

  // Combat & Scoring
  'combat:damage': {
    victimId: string;
    victimName: string;
    victimTeam: TeamId;
    info: DamageInfo;
    remainingHp: number;
  };
  'combat:kill': {
    victimId: string;
    victimName: string;
    victimTeam: TeamId;
    attackerId: string | null;
    attackerName: string;
    attackerTeam: TeamId;
    source: DamageSource;
    isHeadshot: boolean;
    position: Vec3;
  };
  'combat:debrisDamage': {
    victimId: string;
    victimName?: string;
    attackerId: string | null;
    attackerName: string;
    amount: number;
    impactSpeed: number;
    mass: number;
    position: Vec3;
  };

  // World & Destruction
  'world:pieceDestroyed': {
    pieceId: string;
    buildingId?: string;
    position: Vec3;
    material: MaterialType;
    attackerId: string | null;
    isLoadBearing?: boolean;
  };

  // Game Lifecycle
  'game:phaseChange': {
    from: GamePhase;
    to: GamePhase;
  };
  'game:matchConfig': {
    config: MatchConfig;
  };
}

export type GameEventKey = keyof GameEventMap;
export type EventHandler<K extends GameEventKey> = (payload: GameEventMap[K]) => void;

/**
 * Strongly typed publish/subscribe event bus decoupling combat, world, AI, VFX, audio, and HUD.
 */
export class EventBus {
  private readonly listeners = new Map<GameEventKey, Set<EventHandler<GameEventKey>>>();

  on<K extends GameEventKey>(event: K, handler: EventHandler<K>): () => void {
    let bucket = this.listeners.get(event);
    if (!bucket) {
      bucket = new Set();
      this.listeners.set(event, bucket);
    }
    bucket.add(handler as EventHandler<GameEventKey>);
    return () => this.off(event, handler);
  }

  once<K extends GameEventKey>(event: K, handler: EventHandler<K>): () => void {
    const wrapper: EventHandler<K> = (payload) => {
      this.off(event, wrapper);
      handler(payload);
    };
    return this.on(event, wrapper);
  }

  off<K extends GameEventKey>(event: K, handler: EventHandler<K>): void {
    const bucket = this.listeners.get(event);
    if (!bucket) return;
    bucket.delete(handler as EventHandler<GameEventKey>);
    if (bucket.size === 0) {
      this.listeners.delete(event);
    }
  }

  emit<K extends GameEventKey>(event: K, payload: GameEventMap[K]): void {
    const bucket = this.listeners.get(event);
    if (!bucket || bucket.size === 0) return;
    // Snapshot to stay safe if a handler subscribes/unsubscribes during emit
    const snapshot = Array.from(bucket);
    for (let i = 0; i < snapshot.length; i++) {
      snapshot[i](payload);
    }
  }

  clear(event?: GameEventKey): void {
    if (event) {
      this.listeners.delete(event);
    } else {
      this.listeners.clear();
    }
  }

  listenerCount(event?: GameEventKey): number {
    if (event) {
      return this.listeners.get(event)?.size ?? 0;
    }
    let total = 0;
    for (const set of this.listeners.values()) {
      total += set.size;
    }
    return total;
  }
}
