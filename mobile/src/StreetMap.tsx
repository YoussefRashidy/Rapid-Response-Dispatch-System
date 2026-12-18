import { Map, type CameraRef, type MapProps } from '@maplibre/maplibre-react-native';
import { useEffect, useRef, useState, type DependencyList } from 'react';
import { StyleSheet, View } from 'react-native';
import { DEFAULT_MAP_STYLE_URL, emptyMapStyle, recolorMapStyle, type MapStyle } from '@dispatch/shared';
import { colors, Text } from './ui';

const styleUrl = process.env.EXPO_PUBLIC_MAP_STYLE_URL || DEFAULT_MAP_STYLE_URL;
let loadedStyle: MapStyle | null = null; // shared by all screens

async function loadStyle(): Promise<MapStyle> {
  const response = await fetch(styleUrl);
  if (!response.ok) throw new Error(`Map style: ${response.status}`);
  return recolorMapStyle((await response.json()) as MapStyle);
}

/** Moves the map with `show` when something in `changes` changes, until the user moves it themselves. */
export function useMapCamera(show: (camera: CameraRef) => void, changes: DependencyList) {
  const camera = useRef<CameraRef>(null);
  const loaded = useRef(false); // the camera cannot move before that
  const moved = useRef(false);

  function follow() {
    if (loaded.current && !moved.current && camera.current) show(camera.current);
  }
  useEffect(follow, changes);

  const mapProps: Pick<MapProps, 'onDidFinishLoadingMap' | 'onRegionWillChange'> = {
    onDidFinishLoadingMap() {
      loaded.current = true;
      follow();
    },
    onRegionWillChange(event) {
      if (event.nativeEvent.userInteraction) moved.current = true;
    },
  };
  function recenter() {
    moved.current = false;
    follow();
  }
  return { camera, mapProps, recenter };
}

/** The recoloured street map. Without internet it stays empty, and pins still work. */
export function StreetMap({ children, ...props }: Omit<MapProps, 'mapStyle'>) {
  const [style, setStyle] = useState(loadedStyle);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (loadedStyle) return;
    let stopped = false;
    loadStyle()
      .then((next) => {
        loadedStyle = next;
        if (!stopped) setStyle(next);
      })
      .catch((error) => {
        console.warn('Using an empty map', error);
        if (!stopped) setFailed(true);
      });
    return () => {
      stopped = true;
    };
  }, []);

  if (!style && !failed) return <View style={styles.map} />;
  return (
    <View style={styles.map}>
      <Map
        mapStyle={(style ?? emptyMapStyle) as unknown as Exclude<MapProps['mapStyle'], string>}
        androidView="texture"
        touchRotate={false}
        touchPitch={false}
        compass={false}
        logo={false}
        attribution={false}
        {...props}
      >
        {children}
      </Map>
      {failed && <Text type="small" style={styles.failed}>Street map not available</Text>}
      <Text type="small" color={colors.muted} style={styles.credit}>OpenFreeMap © OpenMapTiles © OpenStreetMap</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  map: { flex: 1, backgroundColor: '#F1F5F9', overflow: 'hidden' },
  credit: { position: 'absolute', left: 4, bottom: 4, paddingHorizontal: 6, borderRadius: 4, fontSize: 10, backgroundColor: 'rgba(255,255,255,0.85)' },
  failed: { position: 'absolute', alignSelf: 'center', top: '30%', padding: 8, borderRadius: 8, backgroundColor: colors.amberContainer },
});
