import { FLOOR_HEIGHT } from '../core/constants';
import type { NavNode, NavNodeKind, SpawnPoint, Vec3 } from '../core/types';

interface RawNavNode {
  id: string;
  pos: Vec3;
  floor: number;
  buildingId: string | null;
  kind: NavNodeKind;
  grapplePoint?: boolean;
  coverNormal?: Vec3;
}

const F1 = 0;
const F2 = FLOOR_HEIGHT; // 3.8m
const F3 = FLOOR_HEIGHT * 2; // 7.6m
const F4 = FLOOR_HEIGHT * 3; // 11.4m

const M12 = FLOOR_HEIGHT * 0.5; // 1.9m
const M23 = FLOOR_HEIGHT * 1.5; // 5.7m
const M34 = FLOOR_HEIGHT * 2.5; // 9.5m

/**
 * Generates a fully connected, strictly bidirectional multi-story navigation graph
 * covering Guo Moruo Plaza, Cherry Blossom Avenue, East Approach & Bicycle Shed,
 * Renovation Scaffold, 3-story First Teaching Building (+ Rooftop), and
 * 2-story Physics Lab Building (+ 2F Balcony & Rooftop).
 */
export function buildCampusNavNodes(): NavNode[] {
  const rawNodes: RawNavNode[] = [
    // ========================================================================
    // 1. GUO MORUO PLAZA (郭沫若广场) & COVER RING
    // ========================================================================
    { id: 'plaza_n', pos: { x: 0, y: F1, z: -9.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'plaza_s', pos: { x: 0, y: F1, z: 9.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'plaza_w', pos: { x: -11.0, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'plaza_e', pos: { x: 11.0, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'plaza' },
    {
      id: 'plaza_nw',
      pos: { x: -9.0, y: F1, z: -8.5 },
      floor: 0,
      buildingId: null,
      kind: 'cover',
      coverNormal: { x: 0.7, y: 0, z: 0.7 },
    },
    {
      id: 'plaza_ne',
      pos: { x: 9.0, y: F1, z: -8.5 },
      floor: 0,
      buildingId: null,
      kind: 'cover',
      coverNormal: { x: -0.7, y: 0, z: 0.7 },
    },
    {
      id: 'plaza_sw',
      pos: { x: -9.0, y: F1, z: 8.5 },
      floor: 0,
      buildingId: null,
      kind: 'cover',
      coverNormal: { x: 0.7, y: 0, z: -0.7 },
    },
    {
      id: 'plaza_se',
      pos: { x: 9.0, y: F1, z: 8.5 },
      floor: 0,
      buildingId: null,
      kind: 'cover',
      coverNormal: { x: -0.7, y: 0, z: -0.7 },
    },
    { id: 'plaza_mon_w', pos: { x: -4.8, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'cover', coverNormal: { x: -1, y: 0, z: 0 } },
    { id: 'plaza_mon_e', pos: { x: 4.8, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'cover', coverNormal: { x: 1, y: 0, z: 0 } },

    // ========================================================================
    // 2. CHERRY BLOSSOM AVENUE (樱花大道 — West Flank Spine)
    // ========================================================================
    { id: 'ave_n2', pos: { x: -27.0, y: F1, z: -36.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_n1', pos: { x: -27.0, y: F1, z: -24.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_nw', pos: { x: -27.0, y: F1, z: -10.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_mid', pos: { x: -27.0, y: F1, z: 0.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_sw', pos: { x: -27.0, y: F1, z: 10.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_s1', pos: { x: -27.0, y: F1, z: 22.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ave_s2', pos: { x: -27.0, y: F1, z: 36.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'lawn_nw', pos: { x: -19.0, y: F1, z: -24.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ft_sw_corner', pos: { x: -18.5, y: F1, z: -15.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'lawn_sw', pos: { x: -16.0, y: F1, z: 22.5 }, floor: 0, buildingId: null, kind: 'plaza' },

    // ========================================================================
    // 3. EAST APPROACH ROAD, EAST GATE, BICYCLE SHED & RENOVATION SCAFFOLD
    // ========================================================================
    { id: 'east_road_w', pos: { x: 20.0, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'east_road_mid', pos: { x: 31.0, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'east_gate', pos: { x: 42.5, y: F1, z: 0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'bike_shed_w', pos: { x: 23.0, y: F1, z: -16.5 }, floor: 0, buildingId: null, kind: 'cover', coverNormal: { x: 0, y: 0, z: 1 } },
    { id: 'bike_shed_s', pos: { x: 31.0, y: F1, z: -12.5 }, floor: 0, buildingId: null, kind: 'cover', coverNormal: { x: 0, y: 0, z: 1 } },
    { id: 'lawn_ne', pos: { x: 19.8, y: F1, z: -24.0 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'ft_se_corner', pos: { x: 12.8, y: F1, z: -14.2 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'lawn_se', pos: { x: 17.0, y: F1, z: 22.5 }, floor: 0, buildingId: null, kind: 'plaza' },
    { id: 'scaffold_bot', pos: { x: 18.2, y: F1, z: -13.0 }, floor: 0, buildingId: null, kind: 'stair' },
    {
      id: 'scaffold_2f',
      pos: { x: 18.2, y: F2, z: -20.2 },
      floor: 2,
      buildingId: null,
      kind: 'roof',
      grapplePoint: true,
    },

    // ========================================================================
    // 4. FIRST TEACHING BUILDING (第一教学楼 — 1F, 2F, 3F, Stairs & Rooftop)
    // ========================================================================
    // 1F
    { id: 'ft_1f_portico', pos: { x: 0, y: F1, z: -15.6 }, floor: 1, buildingId: 'first_teach', kind: 'door' },
    { id: 'ft_1f_entry', pos: { x: 0, y: F1, z: -19.2 }, floor: 1, buildingId: 'first_teach', kind: 'hallway' },
    { id: 'ft_1f_lobby_w', pos: { x: -2.9, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'hallway' },
    { id: 'ft_1f_lobby_e', pos: { x: 2.9, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'hallway' },
    { id: 'ft_1f_stair_bot', pos: { x: -2.2, y: F1, z: -25.4 }, floor: 1, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_1f_101_e', pos: { x: -6.4, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_101_m', pos: { x: -10.2, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_101_w', pos: { x: -13.0, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_101_n', pos: { x: -10.2, y: F1, z: -28.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_door_w', pos: { x: -16.5, y: F1, z: -24.0 }, floor: 1, buildingId: 'first_teach', kind: 'door' },
    { id: 'ft_1f_102_w', pos: { x: 6.4, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_102_m', pos: { x: 10.2, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_102_e', pos: { x: 13.0, y: F1, z: -22.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_102_n', pos: { x: 10.2, y: F1, z: -28.0 }, floor: 1, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_1f_door_e', pos: { x: 16.5, y: F1, z: -24.0 }, floor: 1, buildingId: 'first_teach', kind: 'door' },

    // Stairwell 1F -> 2F
    { id: 'ft_s12_mid_w', pos: { x: -2.2, y: M12, z: -32.2 }, floor: 1, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s12_mid_e', pos: { x: 2.2, y: M12, z: -32.2 }, floor: 1, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s12_top', pos: { x: 2.2, y: F2, z: -25.4 }, floor: 2, buildingId: 'first_teach', kind: 'stair' },

    // 2F
    { id: 'ft_2f_hall', pos: { x: 0, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'hallway' },
    { id: 'ft_2f_stair_bot', pos: { x: -2.2, y: F2, z: -25.4 }, floor: 2, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_2f_201_e', pos: { x: -6.4, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_201_m', pos: { x: -10.2, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_201_w', pos: { x: -13.0, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_201_n', pos: { x: -10.2, y: F2, z: -28.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_202_w', pos: { x: 6.4, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_202_m', pos: { x: 10.2, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_202_e', pos: { x: 13.0, y: F2, z: -22.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_2f_202_n', pos: { x: 10.2, y: F2, z: -28.0 }, floor: 2, buildingId: 'first_teach', kind: 'room' },

    // Stairwell 2F -> 3F
    { id: 'ft_s23_mid_w', pos: { x: -2.2, y: M23, z: -32.2 }, floor: 2, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s23_mid_e', pos: { x: 2.2, y: M23, z: -32.2 }, floor: 2, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s23_top', pos: { x: 2.2, y: F3, z: -25.4 }, floor: 3, buildingId: 'first_teach', kind: 'stair' },

    // 3F
    { id: 'ft_3f_hall', pos: { x: 0, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'hallway' },
    { id: 'ft_3f_stair_bot', pos: { x: -2.2, y: F3, z: -25.4 }, floor: 3, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_3f_301_e', pos: { x: -6.4, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_301_m', pos: { x: -10.2, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_301_w', pos: { x: -13.0, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_301_n', pos: { x: -10.2, y: F3, z: -28.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_302_w', pos: { x: 6.4, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_302_m', pos: { x: 10.2, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_302_e', pos: { x: 13.0, y: F3, z: -22.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },
    { id: 'ft_3f_302_n', pos: { x: 10.2, y: F3, z: -28.0 }, floor: 3, buildingId: 'first_teach', kind: 'room' },

    // Stairwell 3F -> Rooftop
    { id: 'ft_s3r_mid_w', pos: { x: -2.2, y: M34, z: -32.2 }, floor: 3, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s3r_mid_e', pos: { x: 2.2, y: M34, z: -32.2 }, floor: 3, buildingId: 'first_teach', kind: 'stair' },
    { id: 'ft_s3r_top', pos: { x: 2.2, y: F4, z: -25.4 }, floor: 4, buildingId: 'first_teach', kind: 'stair' },

    // First Teaching Building Rooftop (Prime Grapple & Overlook Zone!)
    { id: 'ft_roof_exit', pos: { x: 0, y: F4, z: -23.2 }, floor: 4, buildingId: 'first_teach', kind: 'door' },
    { id: 'ft_roof_sc', pos: { x: 0, y: F4, z: -19.8 }, floor: 4, buildingId: 'first_teach', kind: 'roof', grapplePoint: true },
    { id: 'ft_roof_sw', pos: { x: -11.0, y: F4, z: -19.8 }, floor: 4, buildingId: 'first_teach', kind: 'roof', grapplePoint: true },
    { id: 'ft_roof_se', pos: { x: 11.0, y: F4, z: -19.8 }, floor: 4, buildingId: 'first_teach', kind: 'roof', grapplePoint: true },
    { id: 'ft_roof_w', pos: { x: -11.0, y: F4, z: -25.6 }, floor: 4, buildingId: 'first_teach', kind: 'roof' },
    { id: 'ft_roof_e', pos: { x: 11.0, y: F4, z: -25.6 }, floor: 4, buildingId: 'first_teach', kind: 'roof' },

    // ========================================================================
    // 5. PHYSICS LAB BUILDING (物理实验楼 — 1F, 2F, Balcony, Stairs & Rooftop)
    // ========================================================================
    // 1F
    { id: 'pl_1f_entry', pos: { x: 0, y: F1, z: 15.2 }, floor: 1, buildingId: 'physics_lab', kind: 'door' },
    { id: 'pl_1f_lobby', pos: { x: 0, y: F1, z: 19.2 }, floor: 1, buildingId: 'physics_lab', kind: 'hallway' },
    { id: 'pl_1f_lobby_w', pos: { x: -2.2, y: F1, z: 21.4 }, floor: 1, buildingId: 'physics_lab', kind: 'hallway' },
    { id: 'pl_1f_lobby_e', pos: { x: 2.2, y: F1, z: 21.4 }, floor: 1, buildingId: 'physics_lab', kind: 'hallway' },
    { id: 'pl_1f_stair_bot', pos: { x: -1.8, y: F1, z: 24.0 }, floor: 1, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_1f_101_e', pos: { x: -5.2, y: F1, z: 22.8 }, floor: 1, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_1f_101_w', pos: { x: -9.8, y: F1, z: 22.8 }, floor: 1, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_1f_door_w', pos: { x: -12.0, y: F1, z: 22.5 }, floor: 1, buildingId: 'physics_lab', kind: 'door' },
    { id: 'pl_1f_102_w', pos: { x: 5.2, y: F1, z: 22.8 }, floor: 1, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_1f_102_e', pos: { x: 9.8, y: F1, z: 22.8 }, floor: 1, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_1f_door_e', pos: { x: 12.0, y: F1, z: 22.5 }, floor: 1, buildingId: 'physics_lab', kind: 'door' },

    // Stairwell 1F -> 2F
    { id: 'pl_s12_mid_w', pos: { x: -1.8, y: M12, z: 29.7 }, floor: 1, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_s12_mid_e', pos: { x: 1.8, y: M12, z: 29.7 }, floor: 1, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_s12_top', pos: { x: 1.8, y: F2, z: 24.0 }, floor: 2, buildingId: 'physics_lab', kind: 'stair' },

    // 2F + Cantilevered Balcony
    { id: 'pl_2f_hall', pos: { x: 0, y: F2, z: 21.0 }, floor: 2, buildingId: 'physics_lab', kind: 'hallway' },
    { id: 'pl_2f_stair_bot', pos: { x: -1.8, y: F2, z: 24.0 }, floor: 2, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_2f_201', pos: { x: -5.6, y: F2, z: 22.6 }, floor: 2, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_2f_202', pos: { x: 5.6, y: F2, z: 22.6 }, floor: 2, buildingId: 'physics_lab', kind: 'room' },
    { id: 'pl_2f_balc_w', pos: { x: -5.7, y: F2, z: 15.7 }, floor: 2, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },
    { id: 'pl_2f_balc_c', pos: { x: 0, y: F2, z: 15.7 }, floor: 2, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },
    { id: 'pl_2f_balc_e', pos: { x: 5.7, y: F2, z: 15.7 }, floor: 2, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },

    // Stairwell 2F -> Rooftop
    { id: 'pl_s2r_mid_w', pos: { x: -1.8, y: M23, z: 29.7 }, floor: 2, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_s2r_mid_e', pos: { x: 1.8, y: M23, z: 29.7 }, floor: 2, buildingId: 'physics_lab', kind: 'stair' },
    { id: 'pl_s2r_top', pos: { x: 1.8, y: F3, z: 24.3 }, floor: 3, buildingId: 'physics_lab', kind: 'stair' },

    // Physics Lab Rooftop Terrace
    { id: 'pl_roof_exit', pos: { x: 0, y: F3, z: 21.8 }, floor: 3, buildingId: 'physics_lab', kind: 'door' },
    { id: 'pl_roof_nc', pos: { x: 0, y: F3, z: 18.8 }, floor: 3, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },
    { id: 'pl_roof_nw', pos: { x: -8.0, y: F3, z: 18.8 }, floor: 3, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },
    { id: 'pl_roof_ne', pos: { x: 8.0, y: F3, z: 18.8 }, floor: 3, buildingId: 'physics_lab', kind: 'roof', grapplePoint: true },
  ];

  // Build lookup map
  const nodeMap = new Map<string, NavNode>();
  for (const r of rawNodes) {
    nodeMap.set(r.id, {
      id: r.id,
      pos: { ...r.pos },
      floor: r.floor,
      buildingId: r.buildingId,
      kind: r.kind,
      neighbors: [],
      grapplePoint: r.grapplePoint,
      coverNormal: r.coverNormal ? { ...r.coverNormal } : undefined,
    });
  }

  // Strictly bidirectional edge helper
  const connect = (a: string, b: string) => {
    const na = nodeMap.get(a);
    const nb = nodeMap.get(b);
    if (!na || !nb || a === b) {
      throw new Error(`Invalid NavData edge: ${a} <-> ${b}`);
    }
    if (!na.neighbors.includes(b)) na.neighbors.push(b);
    if (!nb.neighbors.includes(a)) nb.neighbors.push(a);
  };

  // --- Plaza Ring & Crossings ---
  connect('plaza_n', 'plaza_nw');
  connect('plaza_n', 'plaza_ne');
  connect('plaza_n', 'plaza_mon_w');
  connect('plaza_n', 'plaza_mon_e');
  connect('plaza_s', 'plaza_sw');
  connect('plaza_s', 'plaza_se');
  connect('plaza_s', 'plaza_mon_w');
  connect('plaza_s', 'plaza_mon_e');
  connect('plaza_w', 'plaza_nw');
  connect('plaza_w', 'plaza_sw');
  connect('plaza_w', 'plaza_mon_w');
  connect('plaza_e', 'plaza_ne');
  connect('plaza_e', 'plaza_se');
  connect('plaza_e', 'plaza_mon_e');

  // --- Cherry Blossom Avenue Spine & Plaza/Building Links ---
  connect('ave_n2', 'ave_n1');
  connect('ave_n1', 'ave_nw');
  connect('ave_nw', 'ave_mid');
  connect('ave_mid', 'ave_sw');
  connect('ave_sw', 'ave_s1');
  connect('ave_s1', 'ave_s2');

  connect('ave_nw', 'plaza_nw');
  connect('ave_mid', 'plaza_w');
  connect('ave_sw', 'plaza_sw');
  connect('ave_n1', 'lawn_nw');
  connect('lawn_nw', 'ft_sw_corner');
  connect('ft_sw_corner', 'plaza_nw');
  connect('ft_sw_corner', 'ave_nw');
  connect('ave_s1', 'lawn_sw');
  connect('lawn_sw', 'plaza_sw');

  // --- East Road, Gate, Bicycle Shed & Scaffold Links ---
  connect('plaza_e', 'east_road_w');
  connect('east_road_w', 'east_road_mid');
  connect('east_road_mid', 'east_gate');
  connect('plaza_ne', 'ft_se_corner');
  connect('ft_se_corner', 'scaffold_bot');
  connect('east_road_w', 'scaffold_bot');
  connect('scaffold_bot', 'scaffold_2f');
  connect('scaffold_bot', 'bike_shed_w');
  connect('bike_shed_w', 'bike_shed_s');
  connect('bike_shed_s', 'east_road_mid');
  connect('bike_shed_w', 'lawn_ne');
  connect('east_road_w', 'lawn_se');
  connect('plaza_se', 'lawn_se');

  // --- First Teaching Building 1F ---
  connect('plaza_n', 'ft_1f_portico');
  connect('plaza_nw', 'ft_1f_portico');
  connect('plaza_ne', 'ft_1f_portico');
  connect('ft_1f_portico', 'ft_1f_entry');
  connect('ft_1f_entry', 'ft_1f_lobby_w');
  connect('ft_1f_entry', 'ft_1f_lobby_e');
  connect('ft_1f_lobby_w', 'ft_1f_stair_bot');
  connect('ft_1f_lobby_e', 'ft_1f_stair_bot');
  connect('ft_1f_lobby_w', 'ft_1f_101_e');
  connect('ft_1f_101_e', 'ft_1f_101_m');
  connect('ft_1f_101_m', 'ft_1f_101_w');
  connect('ft_1f_101_m', 'ft_1f_101_n');
  connect('ft_1f_101_w', 'ft_1f_door_w');
  connect('ft_1f_door_w', 'lawn_nw');

  connect('ft_1f_lobby_e', 'ft_1f_102_w');
  connect('ft_1f_102_w', 'ft_1f_102_m');
  connect('ft_1f_102_m', 'ft_1f_102_e');
  connect('ft_1f_102_m', 'ft_1f_102_n');
  connect('ft_1f_102_e', 'ft_1f_door_e');
  connect('ft_1f_door_e', 'lawn_ne');

  // --- First Teaching Building Stairs 1->2 & 2F ---
  connect('ft_1f_stair_bot', 'ft_s12_mid_w');
  connect('ft_s12_mid_w', 'ft_s12_mid_e');
  connect('ft_s12_mid_e', 'ft_s12_top');
  connect('ft_s12_top', 'ft_2f_hall');
  connect('ft_s12_top', 'ft_2f_stair_bot');
  connect('ft_2f_hall', 'ft_2f_stair_bot');
  connect('ft_2f_hall', 'ft_2f_201_e');
  connect('ft_2f_201_e', 'ft_2f_201_m');
  connect('ft_2f_201_m', 'ft_2f_201_w');
  connect('ft_2f_201_m', 'ft_2f_201_n');
  connect('ft_2f_hall', 'ft_2f_202_w');
  connect('ft_2f_202_w', 'ft_2f_202_m');
  connect('ft_2f_202_m', 'ft_2f_202_e');
  connect('ft_2f_202_m', 'ft_2f_202_n');

  // --- First Teaching Building Stairs 2->3 & 3F ---
  connect('ft_2f_stair_bot', 'ft_s23_mid_w');
  connect('ft_s23_mid_w', 'ft_s23_mid_e');
  connect('ft_s23_mid_e', 'ft_s23_top');
  connect('ft_s23_top', 'ft_3f_hall');
  connect('ft_s23_top', 'ft_3f_stair_bot');
  connect('ft_3f_hall', 'ft_3f_stair_bot');
  connect('ft_3f_hall', 'ft_3f_301_e');
  connect('ft_3f_301_e', 'ft_3f_301_m');
  connect('ft_3f_301_m', 'ft_3f_301_w');
  connect('ft_3f_301_m', 'ft_3f_301_n');
  connect('ft_3f_hall', 'ft_3f_302_w');
  connect('ft_3f_302_w', 'ft_3f_302_m');
  connect('ft_3f_302_m', 'ft_3f_302_e');
  connect('ft_3f_302_m', 'ft_3f_302_n');

  // --- First Teaching Building Stairs 3->Roof & Rooftop ---
  connect('ft_3f_stair_bot', 'ft_s3r_mid_w');
  connect('ft_s3r_mid_w', 'ft_s3r_mid_e');
  connect('ft_s3r_mid_e', 'ft_s3r_top');
  connect('ft_s3r_top', 'ft_roof_exit');
  connect('ft_roof_exit', 'ft_roof_sc');
  connect('ft_roof_sc', 'ft_roof_sw');
  connect('ft_roof_sc', 'ft_roof_se');
  connect('ft_roof_sw', 'ft_roof_w');
  connect('ft_roof_se', 'ft_roof_e');
  connect('ft_roof_exit', 'ft_roof_w');
  connect('ft_roof_exit', 'ft_roof_e');

  // --- Physics Lab Building 1F ---
  connect('plaza_s', 'pl_1f_entry');
  connect('plaza_sw', 'pl_1f_entry');
  connect('plaza_se', 'pl_1f_entry');
  connect('pl_1f_entry', 'pl_1f_lobby');
  connect('pl_1f_lobby', 'pl_1f_lobby_w');
  connect('pl_1f_lobby', 'pl_1f_lobby_e');
  connect('pl_1f_lobby_w', 'pl_1f_stair_bot');
  connect('pl_1f_lobby_e', 'pl_1f_stair_bot');
  connect('pl_1f_lobby_w', 'pl_1f_101_e');
  connect('pl_1f_101_e', 'pl_1f_101_w');
  connect('pl_1f_101_w', 'pl_1f_door_w');
  connect('pl_1f_door_w', 'lawn_sw');
  connect('pl_1f_lobby_e', 'pl_1f_102_w');
  connect('pl_1f_102_w', 'pl_1f_102_e');
  connect('pl_1f_102_e', 'pl_1f_door_e');
  connect('pl_1f_door_e', 'lawn_se');

  // --- Physics Lab Stairs 1->2, 2F & Balcony ---
  connect('pl_1f_stair_bot', 'pl_s12_mid_w');
  connect('pl_s12_mid_w', 'pl_s12_mid_e');
  connect('pl_s12_mid_e', 'pl_s12_top');
  connect('pl_s12_top', 'pl_2f_hall');
  connect('pl_s12_top', 'pl_2f_stair_bot');
  connect('pl_2f_hall', 'pl_2f_stair_bot');
  connect('pl_2f_hall', 'pl_2f_201');
  connect('pl_2f_hall', 'pl_2f_202');
  connect('pl_2f_201', 'pl_2f_balc_w');
  connect('pl_2f_202', 'pl_2f_balc_e');
  connect('pl_2f_balc_w', 'pl_2f_balc_c');
  connect('pl_2f_balc_c', 'pl_2f_balc_e');

  // --- Physics Lab Stairs 2->Roof & Rooftop ---
  connect('pl_2f_stair_bot', 'pl_s2r_mid_w');
  connect('pl_s2r_mid_w', 'pl_s2r_mid_e');
  connect('pl_s2r_mid_e', 'pl_s2r_top');
  connect('pl_s2r_top', 'pl_roof_exit');
  connect('pl_roof_exit', 'pl_roof_nc');
  connect('pl_roof_nc', 'pl_roof_nw');
  connect('pl_roof_nc', 'pl_roof_ne');
  connect('pl_roof_exit', 'pl_roof_nw');
  connect('pl_roof_exit', 'pl_roof_ne');

  return Array.from(nodeMap.values());
}

/**
 * Validates that every NavNode neighbor edge is bidirectional, references an existing node,
 * and that the entire multi-story graph forms a single connected component.
 */
export function validateNavGraph(nodes: readonly NavNode[]): {
  valid: boolean;
  reachableCount: number;
  errors: string[];
} {
  const errors: string[] = [];
  const map = new Map<string, NavNode>();
  for (const n of nodes) {
    if (map.has(n.id)) errors.push(`Duplicate node id: ${n.id}`);
    map.set(n.id, n);
  }

  for (const n of nodes) {
    for (const nbId of n.neighbors) {
      const nb = map.get(nbId);
      if (!nb) {
        errors.push(`Missing neighbor '${nbId}' referenced by '${n.id}'`);
      } else if (!nb.neighbors.includes(n.id)) {
        errors.push(`One-way edge '${n.id}' -> '${nbId}'`);
      }
    }
  }

  // BFS reachability check from first node
  const visited = new Set<string>();
  if (nodes.length > 0) {
    const queue: string[] = [nodes[0].id];
    visited.add(nodes[0].id);
    while (queue.length > 0) {
      const curr = queue.shift()!;
      const node = map.get(curr);
      if (!node) continue;
      for (const next of node.neighbors) {
        if (!visited.has(next)) {
          visited.add(next);
          queue.push(next);
        }
      }
    }
  }

  if (visited.size !== nodes.length) {
    errors.push(`Graph disconnected: reached ${visited.size}/${nodes.length} nodes`);
  }

  return {
    valid: errors.length === 0,
    reachableCount: visited.size,
    errors,
  };
}

/**
 * Well-spaced spawn points across USTC East Campus (safely clear of walls, trees & props,
 * elevated at y = groundY + 0.1). Includes FFA spawns + balanced TDM Blue (North) & Red (South) spawns.
 */
export function buildCampusSpawnPoints(): SpawnPoint[] {
  return [
    // ========================================================================
    // TDM BLUE TEAM SPAWNS (North / First Teaching Building side, facing South)
    // ========================================================================
    { pos: { x: 0.0, y: 0.1, z: -12.5 }, yaw: Math.PI, team: 'blue', label: '一教南门广场' },
    { pos: { x: -12.5, y: 0.1, z: -13.0 }, yaw: Math.PI * 0.9, team: 'blue', label: '一教西侧广场' },
    { pos: { x: 12.5, y: 0.1, z: -13.0 }, yaw: -Math.PI * 0.9, team: 'blue', label: '一教东侧广场' },
    { pos: { x: -27.0, y: 0.1, z: -26.0 }, yaw: Math.PI * 0.85, team: 'blue', label: '樱花大道北段' },
    { pos: { x: 24.5, y: 0.1, z: -14.0 }, yaw: -Math.PI * 0.78, team: 'blue', label: '单车棚西侧' },
    { pos: { x: -10.5, y: 0.1, z: -28.0 }, yaw: Math.PI, team: 'blue', label: '第一教学楼 101' },

    // ========================================================================
    // TDM RED TEAM SPAWNS (South / Physics Lab Building side, facing North)
    // ========================================================================
    { pos: { x: 0.0, y: 0.1, z: 12.5 }, yaw: 0, team: 'red', label: '物理实验楼北广场' },
    { pos: { x: -12.5, y: 0.1, z: 13.0 }, yaw: -Math.PI * 0.12, team: 'red', label: '实验楼西侧' },
    { pos: { x: 12.5, y: 0.1, z: 13.0 }, yaw: Math.PI * 0.12, team: 'red', label: '实验楼东侧' },
    { pos: { x: -27.0, y: 0.1, z: 24.0 }, yaw: -Math.PI * 0.18, team: 'red', label: '樱花大道南段' },
    { pos: { x: 18.0, y: 0.1, z: 23.0 }, yaw: Math.PI * 0.25, team: 'red', label: '实验楼东草坪' },
    { pos: { x: 5.5, y: 0.1, z: 22.8 }, yaw: 0, team: 'red', label: '物理实验楼 102' },

    // ========================================================================
    // FFA SPAWN POINTS (10 varied tactical positions around campus & interiors)
    // ========================================================================
    { pos: { x: -27.0, y: 0.1, z: -4.0 }, yaw: -Math.PI * 0.5, team: 'ffa', label: '樱花大道中段' },
    { pos: { x: 35.0, y: 0.1, z: 0.0 }, yaw: Math.PI * 0.5, team: 'ffa', label: '东区校门大道' },
    { pos: { x: -13.0, y: 0.1, z: -11.5 }, yaw: Math.PI * 0.78, team: 'ffa', label: '郭沫若广场西北' },
    { pos: { x: 13.0, y: 0.1, z: -11.5 }, yaw: -Math.PI * 0.78, team: 'ffa', label: '郭沫若广场东北' },
    { pos: { x: -13.0, y: 0.1, z: 11.5 }, yaw: -Math.PI * 0.22, team: 'ffa', label: '郭沫若广场西南' },
    { pos: { x: 13.0, y: 0.1, z: 11.5 }, yaw: Math.PI * 0.22, team: 'ffa', label: '郭沫若广场东南' },
    { pos: { x: 29.0, y: 0.1, z: -12.0 }, yaw: Math.PI * 0.65, team: 'ffa', label: '共享单车棚' },
    { pos: { x: -27.0, y: 0.1, z: 18.0 }, yaw: -Math.PI * 0.35, team: 'ffa', label: '樱花大道南口' },
    { pos: { x: 0.0, y: 3.9, z: -21.8 }, yaw: Math.PI, team: 'ffa', label: '第一教学楼 2F' },
    { pos: { x: 0.0, y: 3.9, z: 15.7 }, yaw: 0, team: 'ffa', label: '物理实验楼 2F阳台' },
  ];
}
