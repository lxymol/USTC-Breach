export { DestructionSystem, type EntityLookupFn } from './DestructionSystem';
export {
  TreeSystem,
  DEFAULT_CAMPUS_TREES,
  type TreeSpecies,
  type TreeSpec,
} from './TreeSystem';
export {
  buildFirstTeachingBuilding,
  FIRST_TEACH_BOUNDS,
  type BuiltBuildingResult,
} from './BuildingFirstTeach';
export {
  buildPhysicsLabBuilding,
  PHYSICS_LAB_BOUNDS,
} from './BuildingPhysicsLab';
export {
  buildCampusNavNodes,
  buildCampusSpawnPoints,
  validateNavGraph,
} from './NavData';
export {
  CampusBuilder,
  getLocationName,
  type ExtendedCampusWorld,
} from './CampusBuilder';
