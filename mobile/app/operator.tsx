import { useEffect } from 'react';
import { duty, useDuty } from '../src/operator';
import { Home } from '../src/operator/Home';
import { Mission } from '../src/operator/Mission';
import { SESSION_ENDED, useSession, useUser } from '../src/session';
import { useForeground } from '../src/useForeground';

/** Shows the mission while there is one, so a new assignment opens by itself. */
export default function Operator() {
  const { api, serverUrl, signOut } = useSession();
  const { token } = useUser();
  const foreground = useForeground();
  const { mission } = useDuty();

  // Not stopped when the screen closes: an operator on duty must stay reachable. Logging out stops it
  useEffect(() => {
    duty.start({ api, serverUrl, token, onSessionEnded: () => signOut(SESSION_ENDED) });
  }, [api, serverUrl, token, signOut]);
  useEffect(() => {
    if (foreground) duty.resume();
  }, [foreground]);

  return mission ? <Mission key={mission.id} mission={mission} /> : <Home />;
}
