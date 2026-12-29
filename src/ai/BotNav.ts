import type { NavNode, Vec3 } from '../core/types';

interface OpenHeapEntry {
  id: string;
  f: number;
}

function dist3D(a: Vec3, b: Vec3): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  const dz = a.z - b.z;
  return Math.hypot(dx, dy, dz);
}

/**
 * Lightweight binary min-heap keyed on A* f-score for fast, allocation-frugal pathfinding.
 */
class MinHeap {
  private readonly items: OpenHeapEntry[] = [];

  get size(): number {
    return this.items.length;
  }

  push(entry: OpenHeapEntry): void {
    this.items.push(entry);
    this.bubbleUp(this.items.length - 1);
  }

  pop(): OpenHeapEntry | undefined {
    const count = this.items.length;
    if (count === 0) return undefined;
    const top = this.items[0];
    const last = this.items.pop()!;
    if (count > 1) {
      this.items[0] = last;
      this.sinkDown(0);
    }
    return top;
  }

  private bubbleUp(index: number): void {
    let i = index;
    while (i > 0) {
      const parent = (i - 1) >> 1;
      if (this.items[i].f >= this.items[parent].f) break;
      const tmp = this.items[i];
      this.items[i] = this.items[parent];
      this.items[parent] = tmp;
      i = parent;
    }
  }

  private sinkDown(index: number): void {
    let i = index;
    const len = this.items.length;
    while (true) {
      const left = (i << 1) + 1;
      const right = left + 1;
      let smallest = i;

      if (left < len && this.items[left].f < this.items[smallest].f) {
        smallest = left;
      }
      if (right < len && this.items[right].f < this.items[smallest].f) {
        smallest = right;
      }
      if (smallest === i) break;

      const tmp = this.items[i];
      this.items[i] = this.items[smallest];
      this.items[smallest] = tmp;
      i = smallest;
    }
  }
}

/**
 * Multi-story A* pathfinding and tactical node query engine over USTC campus NavNodes.
 * Gracefully handles empty graphs, missing node IDs, and disconnected subgraphs.
 */
export class BotNav {
  private nodes: NavNode[] = [];
  private readonly nodeMap = new Map<string, NavNode>();
  private readonly adjacency = new Map<string, string[]>();
  private highGroundNodes: NavNode[] = [];
  private grappleNodes: NavNode[] = [];

  constructor(nodes: NavNode[] = []) {
    this.setNodes(nodes);
  }

  /** Replaces the navigation graph and rebuilds lookup/adjacency tables defensively. */
  setNodes(nodes: NavNode[]): void {
    this.nodes = nodes.slice();
    this.nodeMap.clear();
    this.adjacency.clear();

    for (const node of this.nodes) {
      this.nodeMap.set(node.id, node);
    }

    // Build clean deduplicated bidirectional adjacency sets (ignoring broken/self links)
    const adjSets = new Map<string, Set<string>>();
    for (const node of this.nodes) {
      let set = adjSets.get(node.id);
      if (!set) {
        set = new Set<string>();
        adjSets.set(node.id, set);
      }

      for (const neighborId of node.neighbors) {
        if (neighborId === node.id || !this.nodeMap.has(neighborId)) continue;
        set.add(neighborId);

        let revSet = adjSets.get(neighborId);
        if (!revSet) {
          revSet = new Set<string>();
          adjSets.set(neighborId, revSet);
        }
        revSet.add(node.id);
      }
    }

    for (const [id, set] of adjSets.entries()) {
      this.adjacency.set(id, Array.from(set));
    }

    this.highGroundNodes = this.nodes.filter(
      (n) => n.kind === 'roof' || n.floor >= 2
    );
    this.grappleNodes = this.nodes.filter((n) => n.grapplePoint === true);
  }

  getNode(id: string): NavNode | undefined {
    return this.nodeMap.get(id);
  }

  getAllNodes(): readonly NavNode[] {
    return this.nodes;
  }

  /**
   * Returns the nearest NavNode to `pos` (with a slight vertical weighting so entities
   * on 1F do not snap to a 2F node directly overhead).
   */
  findNearestNode(
    pos: Vec3,
    filter?: (node: NavNode) => boolean
  ): NavNode | null {
    if (this.nodes.length === 0) return null;

    let best: NavNode | null = null;
    let bestScore = Infinity;

    for (let i = 0; i < this.nodes.length; i++) {
      const node = this.nodes[i];
      if (filter && !filter(node)) continue;

      const dx = node.pos.x - pos.x;
      const dy = (node.pos.y - pos.y) * 1.65;
      const dz = node.pos.z - pos.z;
      const scoreSq = dx * dx + dy * dy + dz * dz;

      if (scoreSq < bestScore) {
        bestScore = scoreSq;
        best = node;
      }
    }

    return best;
  }

  /**
   * A* pathfinding between `startId` and `goalId` using 3D Euclidean heuristic
   * and a slight stair/vertical preference when transitioning between building floors.
   * Returns `[]` if either node is missing or no path exists.
   */
  findPath(startId: string, goalId: string): NavNode[] {
    const start = this.nodeMap.get(startId);
    const goal = this.nodeMap.get(goalId);
    if (!start || !goal) return [];
    if (startId === goalId) return [start];

    const open = new MinHeap();
    const gScore = new Map<string, number>();
    const cameFrom = new Map<string, string>();
    const closed = new Set<string>();

    gScore.set(startId, 0);
    open.push({ id: startId, f: dist3D(start.pos, goal.pos) });

    const maxIterations = Math.max(512, this.nodes.length * 6);
    let iterations = 0;

    while (open.size > 0 && iterations < maxIterations) {
      iterations++;
      const currentEntry = open.pop()!;
      const currentId = currentEntry.id;

      if (closed.has(currentId)) continue;
      if (currentId === goalId) {
        return this.reconstructPath(cameFrom, goalId);
      }

      closed.add(currentId);
      const currentNode = this.nodeMap.get(currentId);
      if (!currentNode) continue;

      const currentG = gScore.get(currentId) ?? Infinity;
      const neighbors = this.adjacency.get(currentId);
      if (!neighbors || neighbors.length === 0) continue;

      const needsFloorChange = currentNode.floor !== goal.floor;

      for (let i = 0; i < neighbors.length; i++) {
        const nextId = neighbors[i];
        if (closed.has(nextId)) continue;

        const nextNode = this.nodeMap.get(nextId);
        if (!nextNode) continue;

        let stepCost = dist3D(currentNode.pos, nextNode.pos);
        // Slight preference for stair transitions when moving between floors
        if (
          needsFloorChange &&
          (nextNode.kind === 'stair' ||
            Math.abs(nextNode.floor - goal.floor) < Math.abs(currentNode.floor - goal.floor))
        ) {
          stepCost *= 0.92;
        }

        const tentativeG = currentG + Math.max(0.05, stepCost);
        const prevG = gScore.get(nextId);

        if (prevG === undefined || tentativeG < prevG) {
          cameFrom.set(nextId, currentId);
          gScore.set(nextId, tentativeG);
          const h = dist3D(nextNode.pos, goal.pos);
          open.push({ id: nextId, f: tentativeG + h });
        }
      }
    }

    return [];
  }

  private reconstructPath(
    cameFrom: Map<string, string>,
    goalId: string
  ): NavNode[] {
    const path: NavNode[] = [];
    const visited = new Set<string>();
    let curr: string | undefined = goalId;

    while (curr !== undefined && !visited.has(curr)) {
      visited.add(curr);
      const node = this.nodeMap.get(curr);
      if (node) path.push(node);
      curr = cameFrom.get(curr);
    }

    path.reverse();
    return path;
  }

  /** Returns a random NavNode satisfying optional `filter`, or `null` if none match. */
  getRandomNode(filter?: (node: NavNode) => boolean): NavNode | null {
    if (this.nodes.length === 0) return null;

    if (!filter) {
      const idx = Math.floor(Math.random() * this.nodes.length);
      return this.nodes[idx] ?? null;
    }

    const candidates: NavNode[] = [];
    for (let i = 0; i < this.nodes.length; i++) {
      const node = this.nodes[i];
      if (filter(node)) candidates.push(node);
    }
    if (candidates.length === 0) return null;

    return candidates[Math.floor(Math.random() * candidates.length)] ?? null;
  }

  /** Returns all elevated tactical nodes (rooftops, 2F, and 3F). */
  getHighGroundNodes(): NavNode[] {
    return this.highGroundNodes.slice();
  }

  /** Returns all nodes flagged with `grapplePoint === true`. */
  getGrappleNodes(): NavNode[] {
    return this.grappleNodes.slice();
  }

  /** Finds a tactical cover/indoor retreat node that increases distance from `threatPos`. */
  findRetreatNode(fromPos: Vec3, threatPos: Vec3): NavNode | null {
    if (this.nodes.length === 0) return null;

    const currentThreatDist = dist3D(fromPos, threatPos);
    let best: NavNode | null = null;
    let bestScore = -Infinity;

    for (let i = 0; i < this.nodes.length; i++) {
      const node = this.nodes[i];
      const dSelf = dist3D(fromPos, node.pos);
      if (dSelf < 4 || dSelf > 34) continue;

      const dThreat = dist3D(threatPos, node.pos);
      const coverBonus =
        node.kind === 'cover' || node.kind === 'room' || node.kind === 'hallway'
          ? 7.5
          : node.kind === 'roof'
            ? 4.0
            : 0;
      const floorBonus = Math.abs(node.pos.y - fromPos.y) <= 1.2 ? 3.5 : 0;

      // Prefer nodes meaningfully farther from threat than current position, not excessively far from self
      const score =
        (dThreat - currentThreatDist) * 1.4 - dSelf * 0.45 + coverBonus + floorBonus + Math.random() * 2;

      if (score > bestScore) {
        bestScore = score;
        best = node;
      }
    }

    return best ?? this.getRandomNode();
  }
}
