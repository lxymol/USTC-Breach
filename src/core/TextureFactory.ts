import * as THREE from 'three';
import { MATERIALS, USTC_COLORS } from './constants';
import type { MaterialType } from './types';

export type ProceduralTextureKey =
  | 'brick'
  | 'brick_cracked_1'
  | 'brick_cracked_2'
  | 'concrete'
  | 'concrete_cracked_1'
  | 'concrete_cracked_2'
  | 'rubble'
  | 'granite_plaza'
  | 'asphalt'
  | 'asphalt_marked'
  | 'terrazzo'
  | 'chalkboard'
  | 'wood'
  | 'bark'
  | 'cherry_blossom'
  | 'foliage'
  | 'metal'
  | 'stone'
  | 'roof'
  | 'lawn';

export type SignTextureKey =
  | 'first_teaching'
  | 'physics_lab'
  | 'ustc_gate'
  | 'motto';

export interface TextureSet {
  map: THREE.Texture;
  bumpMap: THREE.Texture;
  roughnessMap?: THREE.Texture;
}

export interface MaterialFactoryOptions {
  textureKey?: ProceduralTextureKey;
  repeatX?: number;
  repeatY?: number;
  damageStage?: 0 | 1 | 2;
  tint?: number;
  transparent?: boolean;
  opacity?: number;
  doubleSide?: boolean;
  bumpScale?: number;
}

/**
 * Deterministic PRNG (Mulberry32) so procedural campus textures are 100% consistent across runs.
 */
function createRng(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function makeCanvas(width: number, height: number): {
  canvas: HTMLCanvasElement;
  ctx: CanvasRenderingContext2D;
} | null {
  if (typeof document === 'undefined') return null;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;
  return { canvas, ctx };
}

function makeFallbackTexture(hex: number): THREE.DataTexture {
  const r = (hex >> 16) & 255;
  const g = (hex >> 8) & 255;
  const b = hex & 255;
  const data = new Uint8Array([r, g, b, 255]);
  const tex = new THREE.DataTexture(data, 1, 1, THREE.RGBAFormat);
  tex.colorSpace = THREE.SRGBColorSpace;
  tex.needsUpdate = true;
  return tex;
}

function configureTexture(
  canvas: HTMLCanvasElement,
  isColor: boolean,
  tile = true
): THREE.CanvasTexture {
  const tex = new THREE.CanvasTexture(canvas);
  tex.colorSpace = isColor ? THREE.SRGBColorSpace : THREE.NoColorSpace;
  if (tile) {
    tex.wrapS = THREE.RepeatWrapping;
    tex.wrapT = THREE.RepeatWrapping;
  } else {
    tex.wrapS = THREE.ClampToEdgeWrapping;
    tex.wrapT = THREE.ClampToEdgeWrapping;
  }
  tex.anisotropy = 8;
  tex.needsUpdate = true;
  return tex;
}

/**
 * Generates and caches procedural Canvas2D PBR textures (diffuse + bump + roughness)
 * and crisp USTC East Campus architectural signage.
 */
export class TextureFactory {
  private readonly baseSets = new Map<ProceduralTextureKey, TextureSet>();
  private readonly tiledSets = new Map<string, TextureSet>();
  private readonly signCache = new Map<string, THREE.Texture>();
  private readonly createdTextures: THREE.Texture[] = [];

  getTextureSet(
    key: ProceduralTextureKey,
    repeatX = 1,
    repeatY = 1
  ): TextureSet {
    let base = this.baseSets.get(key);
    if (!base) {
      base = this.generateTextureSet(key);
      this.baseSets.set(key, base);
    }

    if (repeatX === 1 && repeatY === 1) {
      return base;
    }

    const cacheKey = `${key}:${repeatX.toFixed(2)}x${repeatY.toFixed(2)}`;
    const existing = this.tiledSets.get(cacheKey);
    if (existing) return existing;

    const cloneTex = (src: THREE.Texture): THREE.Texture => {
      const cloned = src.clone();
      cloned.repeat.set(repeatX, repeatY);
      cloned.needsUpdate = true;
      this.createdTextures.push(cloned);
      return cloned;
    };

    const tiled: TextureSet = {
      map: cloneTex(base.map),
      bumpMap: cloneTex(base.bumpMap),
      roughnessMap: base.roughnessMap ? cloneTex(base.roughnessMap) : undefined,
    };
    this.tiledSets.set(cacheKey, tiled);
    return tiled;
  }

  /**
   * Builds a ready-to-use MeshStandardMaterial with procedural diffuse/bump textures.
   */
  createMaterial(
    materialType: MaterialType,
    options: MaterialFactoryOptions = {}
  ): THREE.MeshStandardMaterial {
    const cfg = MATERIALS[materialType];

    if (materialType === 'glass' && !options.textureKey) {
      return new THREE.MeshStandardMaterial({
        color: options.tint ?? USTC_COLORS.WINDOW_GLASS,
        roughness: cfg.roughness,
        metalness: cfg.metalness,
        transparent: options.transparent ?? true,
        opacity: options.opacity ?? 0.42,
        side: options.doubleSide ? THREE.DoubleSide : THREE.FrontSide,
      });
    }

    let key = options.textureKey ?? this.defaultTextureForMaterial(materialType);
    if (options.damageStage === 1) {
      if (key === 'concrete') key = 'concrete_cracked_1';
      if (key === 'brick') key = 'brick_cracked_1';
    } else if (options.damageStage === 2) {
      if (key === 'concrete') key = 'concrete_cracked_2';
      if (key === 'brick') key = 'brick_cracked_2';
    }

    const set = this.getTextureSet(key, options.repeatX ?? 1, options.repeatY ?? 1);
    const params: THREE.MeshStandardMaterialParameters = {
      map: set.map,
      bumpMap: set.bumpMap,
      bumpScale: options.bumpScale ?? 0.04,
      color: options.tint ?? 0xffffff,
      roughness: cfg.roughness,
      metalness: cfg.metalness,
      transparent: options.transparent ?? false,
      opacity: options.opacity ?? 1.0,
      side: options.doubleSide ? THREE.DoubleSide : THREE.FrontSide,
    };
    if (set.roughnessMap) {
      params.roughnessMap = set.roughnessMap;
    }
    return new THREE.MeshStandardMaterial(params);
  }

  private defaultTextureForMaterial(materialType: MaterialType): ProceduralTextureKey {
    switch (materialType) {
      case 'brick':
        return 'brick';
      case 'concrete':
        return 'concrete';
      case 'wood':
        return 'wood';
      case 'foliage':
        return 'foliage';
      case 'metal':
        return 'metal';
      case 'stone':
        return 'granite_plaza';
      case 'ground':
        return 'asphalt';
      case 'glass':
      default:
        return 'concrete';
    }
  }

  // ==========================================================================
  // SIGNAGE & ROOM PLATE GENERATORS (USTC EAST CAMPUS IDENTITY)
  // ==========================================================================

  getSignTexture(key: SignTextureKey): THREE.Texture {
    const cacheKey = `sign:${key}`;
    const cached = this.signCache.get(cacheKey);
    if (cached) return cached;

    const tex = this.generateSignTexture(key);
    this.signCache.set(cacheKey, tex);
    this.createdTextures.push(tex);
    return tex;
  }

  getRoomSignTexture(roomNumber: string, subtitle?: string): THREE.Texture {
    const cleanNum = roomNumber.trim();
    const label = subtitle ?? this.defaultRoomSubtitle(cleanNum);
    const cacheKey = `room:${cleanNum}:${label}`;
    const cached = this.signCache.get(cacheKey);
    if (cached) return cached;

    const pair = makeCanvas(512, 256);
    if (!pair) {
      const fb = makeFallbackTexture(USTC_COLORS.USTC_BLUE);
      this.signCache.set(cacheKey, fb);
      return fb;
    }

    const { canvas, ctx } = pair;
    // Brushed aluminum/white backing with USTC blue header band
    ctx.fillStyle = '#f2f4f8';
    ctx.fillRect(0, 0, 512, 256);

    ctx.fillStyle = '#004a99';
    ctx.fillRect(0, 0, 512, 86);

    // Metallic border
    ctx.strokeStyle = '#9aa7b8';
    ctx.lineWidth = 10;
    ctx.strokeRect(5, 5, 502, 246);

    // Corner mounting screws
    ctx.fillStyle = '#cfd6df';
    for (const [sx, sy] of [[24, 24], [488, 24], [24, 232], [488, 232]]) {
      ctx.beginPath();
      ctx.arc(sx, sy, 6, 0, Math.PI * 2);
      ctx.fill();
    }

    // Header text
    ctx.fillStyle = '#ffffff';
    ctx.font = '600 28px "Microsoft YaHei", "PingFang SC", sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('中国科学技术大学 · USTC', 256, 44);

    // Big room number
    ctx.fillStyle = '#0f223d';
    ctx.font = '800 84px "Segoe UI", Arial, sans-serif';
    ctx.fillText(cleanNum, 256, 152);

    // Subtitle
    ctx.fillStyle = '#475c78';
    ctx.font = '600 26px "Microsoft YaHei", "PingFang SC", sans-serif';
    ctx.fillText(label, 256, 218);

    const tex = configureTexture(canvas, true, false);
    this.signCache.set(cacheKey, tex);
    this.createdTextures.push(tex);
    return tex;
  }

  private defaultRoomSubtitle(roomNumber: string): string {
    const map: Record<string, string> = {
      '101': '大阶梯教室',
      '102': '微积分教室',
      '103': '力学教室',
      '104': '光学实验室',
      '201': '电磁学教室',
      '202': '热学教室',
      '203': '近代物理实验',
      '204': '原子物理教室',
      '301': '理论力学教室',
      '302': '电动力学教室',
      '303': '量子力学教室',
      '304': '统计物理研讨室',
    };
    return map[roomNumber] ?? '教学教室';
  }

  private generateSignTexture(key: SignTextureKey): THREE.Texture {
    const width = key === 'motto' || key === 'ustc_gate' ? 1024 : 768;
    const height = 256;
    const pair = makeCanvas(width, height);
    if (!pair) return makeFallbackTexture(USTC_COLORS.USTC_BLUE);

    const { canvas, ctx } = pair;
    const rng = createRng(key.length * 9173 + 42);

    if (key === 'motto') {
      // Iconic USTC motto granite wall: "红专并进  理实交融"
      const grad = ctx.createLinearGradient(0, 0, width, height);
      grad.addColorStop(0, '#6e1c1c');
      grad.addColorStop(0.5, '#862222');
      grad.addColorStop(1, '#5d1616');
      ctx.fillStyle = grad;
      ctx.fillRect(0, 0, width, height);

      // Subtle stone grain
      for (let i = 0; i < 3200; i++) {
        ctx.fillStyle = rng() > 0.5 ? 'rgba(255,255,255,0.035)' : 'rgba(0,0,0,0.05)';
        ctx.fillRect(rng() * width, rng() * height, 2, 2);
      }

      // Gold double frame
      ctx.strokeStyle = '#e2be68';
      ctx.lineWidth = 6;
      ctx.strokeRect(14, 14, width - 28, height - 28);
      ctx.lineWidth = 2;
      ctx.strokeRect(24, 24, width - 48, height - 48);

      // Embossed gold calligraphy
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = '900 84px "STKaiti", "KaiTi", "Microsoft YaHei", serif';
      ctx.fillStyle = 'rgba(0,0,0,0.45)';
      ctx.fillText('红专并进   理实交融', width * 0.5 + 3, height * 0.46 + 4);
      ctx.fillStyle = '#f6d57a';
      ctx.fillText('红专并进   理实交融', width * 0.5, height * 0.46);

      ctx.font = '600 22px "Segoe UI", Arial, sans-serif';
      ctx.fillStyle = 'rgba(246, 221, 152, 0.88)';
      ctx.fillText('BOTH RED AND EXPERT · INTEGRATING THEORY WITH PRACTICE', width * 0.5, height * 0.78);
      return configureTexture(canvas, true, false);
    }

    // USTC blue architectural fascia plaque
    const grad = ctx.createLinearGradient(0, 0, 0, height);
    grad.addColorStop(0, '#003a7a');
    grad.addColorStop(0.5, '#004a99');
    grad.addColorStop(1, '#002c5e');
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, width, height);

    // Subtle brushed metal sheen
    for (let y = 0; y < height; y += 3) {
      ctx.fillStyle = y % 6 === 0 ? 'rgba(255,255,255,0.03)' : 'rgba(0,0,0,0.03)';
      ctx.fillRect(0, y, width, 1);
    }

    ctx.strokeStyle = '#d9b55d';
    ctx.lineWidth = 6;
    ctx.strokeRect(10, 10, width - 20, height - 20);

    let title = '第一教学楼';
    let subtitle = 'FIRST TEACHING BUILDING · USTC EAST CAMPUS';
    if (key === 'physics_lab') {
      title = '物理实验楼';
      subtitle = 'PHYSICS EXPERIMENT BUILDING · USTC';
    } else if (key === 'ustc_gate') {
      title = '中国科学技术大学';
      subtitle = 'UNIVERSITY OF SCIENCE AND TECHNOLOGY OF CHINA';
    }

    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    const fontSize = key === 'ustc_gate' ? 86 : 82;
    ctx.font = `800 ${fontSize}px "Microsoft YaHei", "PingFang SC", sans-serif`;
    ctx.fillStyle = 'rgba(0, 0, 0, 0.4)';
    ctx.fillText(title, width * 0.5 + 3, height * 0.43 + 4);
    ctx.fillStyle = '#f9f2dc';
    ctx.fillText(title, width * 0.5, height * 0.43);

    ctx.font = '600 22px "Segoe UI", Arial, sans-serif';
    ctx.fillStyle = '#b9d6f7';
    ctx.fillText(subtitle, width * 0.5, height * 0.78);

    return configureTexture(canvas, true, false);
  }

  // ==========================================================================
  // PROCEDURAL PBR TEXTURE GENERATORS (DIFFUSE + BUMP + ROUGHNESS)
  // ==========================================================================

  private generateTextureSet(key: ProceduralTextureKey): TextureSet {
    const size = key === 'chalkboard' ? 1024 : 512;
    const height = key === 'chalkboard' ? 512 : 512;

    const diff = makeCanvas(size, height);
    const bump = makeCanvas(size, height);

    if (!diff || !bump) {
      const fb = makeFallbackTexture(USTC_COLORS.WARM_CONCRETE);
      return { map: fb, bumpMap: fb };
    }

    const dCtx = diff.ctx;
    const bCtx = bump.ctx;

    // Neutral mid-grey bump baseline
    bCtx.fillStyle = '#808080';
    bCtx.fillRect(0, 0, size, height);

    switch (key) {
      case 'brick':
        this.drawBrick(dCtx, bCtx, size, height, 0);
        break;
      case 'brick_cracked_1':
        this.drawBrick(dCtx, bCtx, size, height, 1);
        break;
      case 'brick_cracked_2':
        this.drawBrick(dCtx, bCtx, size, height, 2);
        break;
      case 'concrete':
        this.drawConcrete(dCtx, bCtx, size, height, 0);
        break;
      case 'concrete_cracked_1':
        this.drawConcrete(dCtx, bCtx, size, height, 1);
        break;
      case 'concrete_cracked_2':
        this.drawConcrete(dCtx, bCtx, size, height, 2);
        break;
      case 'rubble':
        this.drawRubble(dCtx, bCtx, size, height);
        break;
      case 'granite_plaza':
        this.drawGranitePlaza(dCtx, bCtx, size, height);
        break;
      case 'asphalt':
        this.drawAsphalt(dCtx, bCtx, size, height, false);
        break;
      case 'asphalt_marked':
        this.drawAsphalt(dCtx, bCtx, size, height, true);
        break;
      case 'terrazzo':
        this.drawTerrazzo(dCtx, bCtx, size, height);
        break;
      case 'chalkboard':
        this.drawChalkboard(dCtx, bCtx, size, height);
        break;
      case 'wood':
        this.drawWood(dCtx, bCtx, size, height);
        break;
      case 'bark':
        this.drawBark(dCtx, bCtx, size, height);
        break;
      case 'cherry_blossom':
        this.drawFoliage(dCtx, bCtx, size, height, true);
        break;
      case 'foliage':
        this.drawFoliage(dCtx, bCtx, size, height, false);
        break;
      case 'metal':
        this.drawMetal(dCtx, bCtx, size, height);
        break;
      case 'stone':
        this.drawGranitePlaza(dCtx, bCtx, size, height);
        break;
      case 'roof':
        this.drawRoofMembrane(dCtx, bCtx, size, height);
        break;
      case 'lawn':
        this.drawLawn(dCtx, bCtx, size, height);
        break;
    }

    const tile = key !== 'chalkboard';
    const map = configureTexture(diff.canvas, true, tile);
    const bumpMap = configureTexture(bump.canvas, false, tile);
    this.createdTextures.push(map, bumpMap);

    return { map, bumpMap };
  }

  private drawBrick(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    crackStage: 0 | 1 | 2
  ): void {
    const rng = createRng(1001 + crackStage * 73);
    // Warm grey-beige mortar bed
    d.fillStyle = '#c8bfb1';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#383838';
    b.fillRect(0, 0, w, h);

    const rows = 16;
    const cols = 8;
    const mortar = 4;
    const brickH = h / rows;
    const brickW = w / cols;

    for (let r = 0; r < rows; r++) {
      const offset = (r % 2) * (brickW * 0.5);
      for (let c = -1; c <= cols; c++) {
        const x = c * brickW + offset;
        const y = r * brickH;
        const tone = rng();
        const red = Math.floor(148 + tone * 34);
        const green = Math.floor(62 + tone * 24);
        const blue = Math.floor(46 + tone * 18);

        d.fillStyle = `rgb(${red},${green},${blue})`;
        d.fillRect(x + mortar * 0.5, y + mortar * 0.5, brickW - mortar, brickH - mortar);

        // Subtle weathering gradient per brick
        d.fillStyle = rng() > 0.5 ? 'rgba(255,235,215,0.08)' : 'rgba(30,10,5,0.10)';
        d.fillRect(x + mortar * 0.5, y + mortar * 0.5, brickW - mortar, (brickH - mortar) * 0.4);

        const bumpVal = Math.floor(165 + rng() * 50);
        b.fillStyle = `rgb(${bumpVal},${bumpVal},${bumpVal})`;
        b.fillRect(x + mortar * 0.5, y + mortar * 0.5, brickW - mortar, brickH - mortar);
      }
    }

    this.addSpeckleNoise(d, b, w, h, rng, 2800, 0.08);
    if (crackStage !== 0) {
      this.drawCracks(d, b, w, h, rng, crackStage);
    }
  }

  private drawConcrete(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    crackStage: 0 | 1 | 2
  ): void {
    const rng = createRng(2003 + crackStage * 97);
    d.fillStyle = '#dad3c6';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#888888';
    b.fillRect(0, 0, w, h);

    // Subtle architectural cast-concrete panel seams & tie holes
    d.strokeStyle = 'rgba(95, 88, 78, 0.22)';
    d.lineWidth = 2;
    b.strokeStyle = '#505050';
    b.lineWidth = 2;
    for (let y = 128; y < h; y += 128) {
      d.beginPath();
      d.moveTo(0, y);
      d.lineTo(w, y);
      d.stroke();
      b.beginPath();
      b.moveTo(0, y);
      b.lineTo(w, y);
      b.stroke();
    }
    for (let x = 256; x < w; x += 256) {
      d.beginPath();
      d.moveTo(x, 0);
      d.lineTo(x, h);
      d.stroke();
      b.beginPath();
      b.moveTo(x, 0);
      b.lineTo(x, h);
      b.stroke();
    }

    // Soft cloudy stains
    for (let i = 0; i < 40; i++) {
      const cx = rng() * w;
      const cy = rng() * h;
      const rad = 24 + rng() * 65;
      const grad = d.createRadialGradient(cx, cy, 4, cx, cy, rad);
      grad.addColorStop(0, rng() > 0.5 ? 'rgba(90,82,70,0.06)' : 'rgba(255,250,242,0.06)');
      grad.addColorStop(1, 'rgba(0,0,0,0)');
      d.fillStyle = grad;
      d.beginPath();
      d.arc(cx, cy, rad, 0, Math.PI * 2);
      d.fill();
    }

    this.addSpeckleNoise(d, b, w, h, rng, 4200, 0.09);
    if (crackStage !== 0) {
      this.drawCracks(d, b, w, h, rng, crackStage);
    }
  }

  private drawCracks(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    rng: () => number,
    stage: 1 | 2
  ): void {
    const crackCount = stage === 1 ? 5 : 13;
    const maxWidth = stage === 1 ? 3.2 : 6.0;

    for (let i = 0; i < crackCount; i++) {
      let x = (0.15 + rng() * 0.7) * w;
      let y = (0.15 + rng() * 0.7) * h;
      let angle = rng() * Math.PI * 2;
      const steps = stage === 1 ? 8 : 14;

      d.beginPath();
      b.beginPath();
      d.moveTo(x, y);
      b.moveTo(x, y);

      for (let s = 0; s < steps; s++) {
        angle += (rng() - 0.5) * 1.1;
        const stepLen = 14 + rng() * 28;
        x += Math.cos(angle) * stepLen;
        y += Math.sin(angle) * stepLen;
        d.lineTo(x, y);
        b.lineTo(x, y);
      }

      // Highlight chipped lip
      d.strokeStyle = 'rgba(235, 228, 215, 0.35)';
      d.lineWidth = maxWidth + 2.5;
      d.stroke();

      // Deep dark fracture core
      d.strokeStyle = stage === 2 ? 'rgba(26, 22, 20, 0.92)' : 'rgba(42, 36, 32, 0.78)';
      d.lineWidth = Math.max(1.4, maxWidth * (0.55 + rng() * 0.45));
      d.stroke();

      b.strokeStyle = '#0c0c0c';
      b.lineWidth = maxWidth + 1;
      b.stroke();
    }

    if (stage === 2) {
      // Spalled craters & dark stress bruising
      for (let i = 0; i < 10; i++) {
        const cx = rng() * w;
        const cy = rng() * h;
        const r = 8 + rng() * 22;
        d.fillStyle = 'rgba(48, 44, 40, 0.42)';
        d.beginPath();
        d.arc(cx, cy, r, 0, Math.PI * 2);
        d.fill();
        b.fillStyle = '#252525';
        b.beginPath();
        b.arc(cx, cy, r, 0, Math.PI * 2);
        b.fill();
      }
    }
  }

  private drawRubble(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(3011);
    d.fillStyle = '#736d65';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#606060';
    b.fillRect(0, 0, w, h);

    // Jagged fractured aggregate chunks
    for (let i = 0; i < 320; i++) {
      const cx = rng() * w;
      const cy = rng() * h;
      const r = 4 + rng() * 18;
      const shade = Math.floor(85 + rng() * 95);
      const warm = rng() > 0.75 ? 18 : 0;
      d.fillStyle = `rgb(${shade + warm},${shade + Math.floor(warm * 0.4)},${shade - 4})`;
      d.beginPath();
      const sides = 5 + Math.floor(rng() * 3);
      for (let s = 0; s < sides; s++) {
        const ang = (s / sides) * Math.PI * 2;
        const rad = r * (0.65 + rng() * 0.5);
        const px = cx + Math.cos(ang) * rad;
        const py = cy + Math.sin(ang) * rad;
        if (s === 0) d.moveTo(px, py);
        else d.lineTo(px, py);
      }
      d.closePath();
      d.fill();

      const bv = Math.floor(90 + rng() * 140);
      b.fillStyle = `rgb(${bv},${bv},${bv})`;
      b.fillRect(cx - r * 0.5, cy - r * 0.5, r, r);
    }

    // Occasional exposed rebar lines
    d.strokeStyle = '#5d3b2c';
    d.lineWidth = 4;
    for (let i = 0; i < 4; i++) {
      const y = (0.15 + i * 0.23) * h;
      d.beginPath();
      d.moveTo(0, y);
      d.lineTo(w, y + (rng() - 0.5) * 16);
      d.stroke();
    }

    this.addSpeckleNoise(d, b, w, h, rng, 3600, 0.14);
  }

  private drawGranitePlaza(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(4019);
    d.fillStyle = '#99958d';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#3c3c3c';
    b.fillRect(0, 0, w, h);

    const grid = 4;
    const tileW = w / grid;
    const tileH = h / grid;
    const gap = 4;

    for (let gy = 0; gy < grid; gy++) {
      for (let gx = 0; gx < grid; gx++) {
        const base = 180 + Math.floor((rng() - 0.5) * 24);
        d.fillStyle = `rgb(${base + 2},${base},${base - 5})`;
        d.fillRect(gx * tileW + gap * 0.5, gy * tileH + gap * 0.5, tileW - gap, tileH - gap);

        const bv = 175 + Math.floor(rng() * 30);
        b.fillStyle = `rgb(${bv},${bv},${bv})`;
        b.fillRect(gx * tileW + gap * 0.5, gy * tileH + gap * 0.5, tileW - gap, tileH - gap);
      }
    }

    // Granite quartz & mica speckles
    this.addSpeckleNoise(d, b, w, h, rng, 5500, 0.11);
  }

  private drawAsphalt(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    marked: boolean
  ): void {
    const rng = createRng(5021 + (marked ? 9 : 0));
    d.fillStyle = '#3a3d43';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#808080';
    b.fillRect(0, 0, w, h);

    this.addSpeckleNoise(d, b, w, h, rng, 7000, 0.14);

    if (marked) {
      // Crisp dashed campus avenue lane stripe
      d.fillStyle = '#e7e2d1';
      d.fillRect(w * 0.48, h * 0.08, w * 0.04, h * 0.36);
      d.fillRect(w * 0.48, h * 0.56, w * 0.04, h * 0.36);
    }
  }

  private drawTerrazzo(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(6029);
    // Classic Chinese university light beige-grey terrazzo
    d.fillStyle = '#cfc9bc';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#929292';
    b.fillRect(0, 0, w, h);

    const chipColors = ['#e8e3d9', '#8c887f', '#64625d', '#b89f84', '#d8d5ce', '#4e5257'];
    for (let i = 0; i < 1600; i++) {
      d.fillStyle = chipColors[Math.floor(rng() * chipColors.length)];
      const x = rng() * w;
      const y = rng() * h;
      const rw = 2 + rng() * 6;
      const rh = 2 + rng() * 5;
      d.fillRect(x, y, rw, rh);
    }

    // Brass divider strips forming 2x2 floor bays
    d.strokeStyle = '#9d8a5c';
    d.lineWidth = 3;
    d.strokeRect(1.5, 1.5, w - 3, h - 3);
    d.beginPath();
    d.moveTo(w * 0.5, 0);
    d.lineTo(w * 0.5, h);
    d.moveTo(0, h * 0.5);
    d.lineTo(w, h * 0.5);
    d.stroke();
  }

  private drawChalkboard(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(7039);
    // Deep green classroom slate
    d.fillStyle = '#1b3a2d';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#808080';
    b.fillRect(0, 0, w, h);

    // Soft erased chalk dust smudges
    for (let i = 0; i < 45; i++) {
      const cx = rng() * w;
      const cy = rng() * h;
      const rad = 40 + rng() * 90;
      const grad = d.createRadialGradient(cx, cy, 4, cx, cy, rad);
      grad.addColorStop(0, 'rgba(235, 244, 238, 0.055)');
      grad.addColorStop(1, 'rgba(235, 244, 238, 0)');
      d.fillStyle = grad;
      d.beginPath();
      d.arc(cx, cy, rad, 0, Math.PI * 2);
      d.fill();
    }

    // Wooden chalkboard frame
    d.strokeStyle = '#6f4827';
    d.lineWidth = 18;
    d.strokeRect(9, 9, w - 18, h - 18);

    // Chalk Physics Equations (USTC signature: Schrödinger + Maxwell!)
    d.textAlign = 'left';
    d.textBaseline = 'top';

    d.fillStyle = 'rgba(246, 248, 240, 0.9)';
    d.font = '600 30px "Microsoft YaHei", "PingFang SC", sans-serif';
    d.fillText('中国科大 · 理论物理 / 量子力学 & 电动力学', 48, 36);

    // Underline
    d.strokeStyle = 'rgba(246, 248, 240, 0.45)';
    d.lineWidth = 2;
    d.beginPath();
    d.moveTo(48, 78);
    d.lineTo(w - 48, 78);
    d.stroke();

    // Left column: Schrödinger Equation
    d.fillStyle = 'rgba(255, 236, 170, 0.92)';
    d.font = 'italic 700 40px Georgia, "Times New Roman", serif';
    d.fillText('iℏ ∂ψ/∂t = [ -(ℏ²/2m)∇² + V(r,t) ] ψ', 52, 108);

    d.fillStyle = 'rgba(240, 246, 242, 0.85)';
    d.font = 'italic 30px Georgia, "Times New Roman", serif';
    d.fillText('⟨ψ|Ĥ|ψ⟩ = E,   Δx · Δp ≥ ℏ/2', 52, 176);

    // Right / Lower section: Maxwell's Equations
    d.fillStyle = 'rgba(182, 230, 255, 0.92)';
    d.font = 'italic 600 34px Georgia, "Times New Roman", serif';
    d.fillText('∇ · E = ρ / ε₀          ∇ · B = 0', 52, 256);
    d.fillText('∇ × E = -∂B/∂t          ∇ × B = μ₀J + μ₀ε₀ ∂E/∂t', 52, 314);

    // Simple sine wavepacket diagram on lower right
    d.strokeStyle = 'rgba(255, 210, 140, 0.85)';
    d.lineWidth = 2.5;
    d.beginPath();
    for (let x = 0; x <= 260; x += 4) {
      const u = (x - 130) / 55;
      const env = Math.exp(-u * u);
      const y = 425 - Math.sin(x * 0.22) * 34 * env;
      if (x === 0) d.moveTo(690 + x, y);
      else d.lineTo(690 + x, y);
    }
    d.stroke();

    // Axis lines for wavepacket
    d.strokeStyle = 'rgba(235, 245, 240, 0.5)';
    d.lineWidth = 1.5;
    d.beginPath();
    d.moveTo(680, 425);
    d.lineTo(960, 425);
    d.moveTo(820, 380);
    d.lineTo(820, 468);
    d.stroke();

    d.fillStyle = 'rgba(240, 245, 240, 0.72)';
    d.font = '24px "Microsoft YaHei", sans-serif';
    d.fillText('ψ(x,t) 波包演化   c = 1/√(μ₀ε₀)', 52, 412);
  }

  private drawWood(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(8053);
    d.fillStyle = '#9c6c42';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#858585';
    b.fillRect(0, 0, w, h);

    // Plank strips
    const planks = 6;
    const plankH = h / planks;
    for (let p = 0; p < planks; p++) {
      const y0 = p * plankH;
      const shift = Math.floor((rng() - 0.5) * 24);
      d.fillStyle = `rgb(${156 + shift},${108 + Math.floor(shift * 0.75)},${66 + Math.floor(shift * 0.5)})`;
      d.fillRect(0, y0, w, plankH - 2);

      // Wood grain fibers
      for (let i = 0; i < 48; i++) {
        const gy = y0 + rng() * (plankH - 3);
        d.strokeStyle = rng() > 0.5 ? 'rgba(65,38,18,0.16)' : 'rgba(225,180,130,0.11)';
        d.lineWidth = 1 + rng() * 1.5;
        d.beginPath();
        d.moveTo(0, gy);
        d.bezierCurveTo(w * 0.33, gy + (rng() - 0.5) * 6, w * 0.66, gy + (rng() - 0.5) * 6, w, gy);
        d.stroke();
      }

      // Plank groove
      d.fillStyle = 'rgba(42, 24, 10, 0.55)';
      d.fillRect(0, y0 + plankH - 2, w, 2);
      b.fillStyle = '#383838';
      b.fillRect(0, y0 + plankH - 2, w, 2);
    }
  }

  private drawBark(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(9067);
    d.fillStyle = '#564131';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#707070';
    b.fillRect(0, 0, w, h);

    // Vertical bark ridges
    for (let i = 0; i < 180; i++) {
      const x = rng() * w;
      const rw = 2 + rng() * 9;
      const shade = Math.floor((rng() - 0.5) * 34);
      d.fillStyle = `rgb(${84 + shade},${63 + Math.floor(shade * 0.8)},${47 + Math.floor(shade * 0.6)})`;
      d.fillRect(x, 0, rw, h);

      const bv = Math.floor(90 + rng() * 130);
      b.fillStyle = `rgb(${bv},${bv},${bv})`;
      b.fillRect(x, 0, rw, h);
    }

    // Horizontal bark fissures
    for (let i = 0; i < 240; i++) {
      const x = rng() * w;
      const y = rng() * h;
      d.fillStyle = 'rgba(26, 18, 12, 0.45)';
      d.fillRect(x, y, 4 + rng() * 14, 2 + rng() * 5);
    }
  }

  private drawFoliage(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    isCherryBlossom: boolean
  ): void {
    const rng = createRng(isCherryBlossom ? 10099 : 10079);
    d.fillStyle = isCherryBlossom ? '#d6829d' : '#355f2e';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#787878';
    b.fillRect(0, 0, w, h);

    const palette = isCherryBlossom
      ? ['#fce1ea', '#f7bfd2', '#f2a1bc', '#fff4f8', '#df85a4', '#6b4752']
      : ['#2b4f25', '#3e6e35', '#528744', '#679c52', '#264420'];

    for (let i = 0; i < 900; i++) {
      const cx = rng() * w;
      const cy = rng() * h;
      const rx = 5 + rng() * 14;
      const ry = 4 + rng() * 11;
      const color = palette[Math.floor(rng() * palette.length)];

      d.fillStyle = color;
      d.beginPath();
      d.ellipse(cx, cy, rx, ry, rng() * Math.PI, 0, Math.PI * 2);
      d.fill();

      const bv = Math.floor(80 + rng() * 150);
      b.fillStyle = `rgb(${bv},${bv},${bv})`;
      b.beginPath();
      b.arc(cx, cy, rx * 0.7, 0, Math.PI * 2);
      b.fill();
    }
  }

  private drawMetal(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(11087);
    d.fillStyle = '#76818c';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#888888';
    b.fillRect(0, 0, w, h);

    // Brushed metallic horizontal streaks
    for (let y = 0; y < h; y += 2) {
      const delta = Math.floor((rng() - 0.5) * 18);
      d.fillStyle = `rgb(${118 + delta},${128 + delta},${138 + delta})`;
      d.fillRect(0, y, w, 2);
    }

    // HVAC panel seams & louver slots
    d.strokeStyle = 'rgba(35, 42, 50, 0.65)';
    d.lineWidth = 4;
    d.strokeRect(8, 8, w - 16, h - 16);
    b.strokeStyle = '#303030';
    b.lineWidth = 4;
    b.strokeRect(8, 8, w - 16, h - 16);

    for (let y = 96; y < h - 96; y += 28) {
      d.fillStyle = 'rgba(28, 34, 42, 0.68)';
      d.fillRect(64, y, w - 128, 10);
      b.fillStyle = '#202020';
      b.fillRect(64, y, w - 128, 10);
    }
  }

  private drawRoofMembrane(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(12041);
    d.fillStyle = '#60646b';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#808080';
    b.fillRect(0, 0, w, h);

    // Waterproof membrane seam lines
    d.strokeStyle = 'rgba(40,42,46,0.4)';
    d.lineWidth = 3;
    for (let x = 0; x < w; x += 128) {
      d.beginPath();
      d.moveTo(x, 0);
      d.lineTo(x, h);
      d.stroke();
    }

    this.addSpeckleNoise(d, b, w, h, rng, 4500, 0.1);
  }

  private drawLawn(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number
  ): void {
    const rng = createRng(13099);
    d.fillStyle = '#537e3f';
    d.fillRect(0, 0, w, h);
    b.fillStyle = '#808080';
    b.fillRect(0, 0, w, h);

    const greens = ['#466f34', '#5c8a45', '#68994d', '#3e622d', '#75a358'];
    for (let i = 0; i < 4200; i++) {
      d.fillStyle = greens[Math.floor(rng() * greens.length)];
      const x = rng() * w;
      const y = rng() * h;
      d.fillRect(x, y, 2, 4 + rng() * 6);
    }
    this.addSpeckleNoise(d, b, w, h, rng, 2000, 0.08);
  }

  private addSpeckleNoise(
    d: CanvasRenderingContext2D,
    b: CanvasRenderingContext2D,
    w: number,
    h: number,
    rng: () => number,
    count: number,
    alpha: number
  ): void {
    for (let i = 0; i < count; i++) {
      const x = rng() * w;
      const y = rng() * h;
      const s = 1 + rng() * 2.2;
      const light = rng() > 0.5;
      d.fillStyle = light ? `rgba(255,255,255,${alpha})` : `rgba(0,0,0,${alpha})`;
      d.fillRect(x, y, s, s);
      b.fillStyle = light ? 'rgba(220,220,220,0.22)' : 'rgba(30,30,30,0.22)';
      b.fillRect(x, y, s, s);
    }
  }

  dispose(): void {
    for (const tex of this.createdTextures) {
      tex.dispose();
    }
    this.createdTextures.length = 0;
    this.baseSets.clear();
    this.tiledSets.clear();
    this.signCache.clear();
  }
}
