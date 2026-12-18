import * as Location from 'expo-location';
import { useCallback, useEffect, useRef, useState } from 'react';
import { Linking } from 'react-native';
import { useForeground } from './useForeground';

export type GpsStatus = 'searching' | 'ready' | 'denied' | 'off';

/** Follows the phone's position while the screen is open. */
export function useGps(active: boolean) {
  const foreground = useForeground();
  const [status, setStatus] = useState<GpsStatus>('searching');
  const [position, setPosition] = useState<[number, number] | null>(null); // [longitude, latitude]
  const [attempt, setAttempt] = useState(0);
  const asked = useRef(false);

  useEffect(() => {
    if (!active || !foreground) return;
    let stopped = false;
    let subscription: Location.LocationSubscription | undefined;
    const update = ({ coords }: Location.LocationObject) => {
      if (stopped) return;
      setPosition([coords.longitude, coords.latitude]);
      setStatus('ready');
    };

    async function start() {
      // The permission window itself sends the app to the background, so ask once and afterwards only check
      const permission = asked.current
        ? await Location.getForegroundPermissionsAsync()
        : await Location.requestForegroundPermissionsAsync();
      asked.current = true;
      if (stopped) return;
      if (!permission.granted) return setStatus('denied');
      if (!(await Location.hasServicesEnabledAsync())) return setStatus('off');
      setStatus('searching');

      const recent = await Location.getLastKnownPositionAsync({ maxAge: 30_000, requiredAccuracy: 100 });
      if (recent) update(recent);
      const started = await Location.watchPositionAsync(
        { accuracy: Location.Accuracy.High, timeInterval: 2000, distanceInterval: 3, mayShowUserSettingsDialog: false },
        update,
      );
      if (stopped) started.remove();
      else subscription = started;
    }

    start().catch((error) => {
      console.warn('Location is not available', error);
      if (!stopped) setStatus('off');
    });
    return () => {
      stopped = true;
      subscription?.remove();
    };
  }, [active, foreground, attempt]);

  /** For the button: asks again, or opens the phone's settings when Android does not allow asking again. */
  const retry = useCallback(async () => {
    const permission = await Location.getForegroundPermissionsAsync();
    if (!permission.granted && !permission.canAskAgain) return Linking.openSettings();
    asked.current = false;
    setAttempt((count) => count + 1);
  }, []);

  return { status, position: status === 'ready' ? position : null, retry };
}
