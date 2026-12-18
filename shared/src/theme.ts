import type { Severity, UnitStatus } from './types';

// From stitch_emergency_incident_reporting_app/resq_map_design_system.md

export const severityColors: Record<Severity, { fill: string; text: string }> = {
  1: { fill: '#22C55E', text: '#003915' },
  2: { fill: '#84CC16', text: '#1A2E05' },
  3: { fill: '#F59E0B', text: '#472A00' },
  4: { fill: '#F97316', text: '#431407' },
  5: { fill: '#EF4444', text: '#420006' },
};

export const unitColors: Record<UnitStatus, string> = {
  AVAILABLE: '#22C55E',
  BUSY: '#3B82F6',
  OFF_DUTY: '#76777D',
};

export const unitLabels: Record<UnitStatus, string> = {
  AVAILABLE: 'Available',
  BUSY: 'On mission',
  OFF_DUTY: 'Off duty',
};

export const mapColors = {
  land: '#F1F5F9',
  water: '#DBEAFE',
  park: '#DCFCE7',
  building: '#E2E8F0',
  road: '#FFFFFF',
  roadEdge: '#CBD5E1',
  mainRoad: '#FEF3C7',
  mainRoadEdge: '#EBC995',
  label: '#475569',
  waterLabel: '#1D4ED8',
};

/** Downtown Alexandria and the Eastern Harbour, as [longitude, latitude]. */
export const CITY_CENTER: [number, number] = [29.914, 31.2005];
export const CITY_ZOOM = 14;
