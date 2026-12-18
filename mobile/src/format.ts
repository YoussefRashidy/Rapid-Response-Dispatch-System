import type { Route } from '@dispatch/shared';

/** The time, with the date when it is not today. */
export function clock(at: string, now = new Date()): string {
  const date = new Date(at);
  const time = date.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  if (date.toDateString() === now.toDateString()) return time;
  return `${date.toLocaleDateString([], { day: 'numeric', month: 'short' })}, ${time}`;
}

export function minutes(route: Pick<Route, 'etaSeconds' | 'approximate'>): string {
  return `${route.approximate ? 'about ' : ''}${Math.max(1, Math.ceil(route.etaSeconds / 60))} min`;
}

export const eta = (route: Pick<Route, 'etaSeconds' | 'approximate'>) => `ETA: ${minutes(route)}`;

export function distance(meters: number): string {
  return meters < 1000 ? `${Math.round(meters / 10) * 10} m` : `${(meters / 1000).toFixed(1)} km`;
}

export function coordinates(latitude: number, longitude: number): string {
  return `${Math.abs(latitude).toFixed(4)}° ${latitude < 0 ? 'S' : 'N'}, ${Math.abs(longitude).toFixed(4)}° ${longitude < 0 ? 'W' : 'E'}`;
}
