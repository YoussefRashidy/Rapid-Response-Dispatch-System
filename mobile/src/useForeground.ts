import { useEffect, useState } from 'react';
import { AppState } from 'react-native';

/** False while the app is in the background. */
export function useForeground(): boolean {
  const [foreground, setForeground] = useState(AppState.currentState !== 'background');
  useEffect(() => {
    const subscription = AppState.addEventListener('change', (state) => setForeground(state !== 'background'));
    return () => subscription.remove();
  }, []);
  return foreground;
}
