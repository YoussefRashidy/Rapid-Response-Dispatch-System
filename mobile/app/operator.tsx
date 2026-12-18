import { StyleSheet, View } from 'react-native';
import { useSession, useUser } from '../src/session';
import { Button, Text } from '../src/ui';

// Replaced by the duty and mission screens in feat/p2-mobile-operator
export default function Operator() {
  const { signOut } = useSession();
  const { fullName } = useUser();
  return (
    <View style={styles.screen}>
      <Text type="headline">Hello, {fullName}</Text>
      <Text>The operator screens are not ready yet.</Text>
      <Button label="Log out" icon="logout" onPress={() => signOut()} />
    </View>
  );
}

const styles = StyleSheet.create({ screen: { flex: 1, justifyContent: 'center', padding: 24, gap: 16 } });
