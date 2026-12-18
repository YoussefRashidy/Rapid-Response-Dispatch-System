import { PermissionsAndroid, Platform, type Permission } from 'react-native';

const ACCESS_LOCAL_NETWORK = 'android.permission.ACCESS_LOCAL_NETWORK' as Permission;

/** Android 17 and newer ask the user before an app may reach other devices on the network, such as our server. */
export async function allowLocalNetwork(): Promise<boolean> {
  if (Platform.OS !== 'android' || Platform.Version < 37) return true;
  return (await PermissionsAndroid.request(ACCESS_LOCAL_NETWORK)) === PermissionsAndroid.RESULTS.GRANTED;
}
