import { Location, LocationProfile } from 'expo-location/next';
import * as Notifications from 'expo-notifications';
import { AppState } from 'react-native';
import { severityLabels } from '@dispatch/shared';
import type { Phone } from './duty';

const CHANNEL = 'missions';
const SECONDS = 3;

let watcher: ReturnType<typeof Location.watchPosition> | null = null;

export const phone: Phone = {
  async startSharing(onPosition, onError) {
    // Without this permission the sharing still works, but the operator misses assignments while the screen is off
    await Location.requestNotificationPermissions();
    // Android only allows the location in the background with a visible notification
    await Location.ensureBackgroundSessionStarted({
      notificationTitle: 'On duty',
      notificationBody: `Sharing your location every ${SECONDS} seconds`,
    });
    watcher?.dispose();
    watcher = Location.watchPosition({
      profile: LocationProfile.AUTOMOTIVE_NAVIGATION, // the default one does not turn GPS on
      onPosition: ({ coordinates }) => onPosition(coordinates),
      onError: (error) => {
        console.warn('No position', error);
        onError();
      },
    });
    watcher.withInterval(SECONDS).restart();
  },

  async stopSharing() {
    watcher?.dispose();
    watcher = null;
    await Location.stopBackgroundSession();
  },

  inForeground: () => AppState.currentState === 'active',

  showAssignment({ severity, description }) {
    notify(`New assignment: Level ${severity}, ${severityLabels[severity]}`, description).catch((error: unknown) =>
      console.warn('Could not show the assignment', error),
    );
  },

  clearAssignments() {
    Notifications.dismissAllNotificationsAsync().catch((error: unknown) => console.warn('Could not clear notifications', error));
  },
};

async function notify(title: string, body: string) {
  await Notifications.setNotificationChannelAsync(CHANNEL, {
    name: 'New assignments',
    importance: Notifications.AndroidImportance.MAX,
    vibrationPattern: [0, 400, 200, 400],
    lockscreenVisibility: Notifications.AndroidNotificationVisibility.PUBLIC,
  });
  await Notifications.scheduleNotificationAsync({ content: { title, body, sound: true }, trigger: { channelId: CHANNEL } });
}
