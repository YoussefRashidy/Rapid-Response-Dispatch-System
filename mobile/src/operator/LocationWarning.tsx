import { Linking, Pressable } from 'react-native';
import { Message } from '../ui';

/** On duty, but dispatch does not know where the unit is. */
export function LocationWarning() {
  return (
    <Pressable accessibilityRole="button" onPress={() => void Linking.openSettings()}>
      <Message kind="error">Your location is not shared. Turn GPS on, or tap here to allow the location.</Message>
    </Pressable>
  );
}
