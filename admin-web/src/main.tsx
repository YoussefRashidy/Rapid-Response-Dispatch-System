import { StrictMode, useCallback, useState } from 'react';
import { createRoot } from 'react-dom/client';
import type { Session } from '@dispatch/shared';
import '@fontsource/instrument-sans/400.css';
import '@fontsource/instrument-sans/600.css';
import '@fontsource/red-hat-text/600.css';
import '@fontsource/red-hat-text/700.css';
import '@fontsource/spline-sans-mono/500.css';
import './styles.css';
import { sessionStore } from './config';
import { Dashboard } from './Dashboard';
import { Login } from './Login';

function App() {
  const [session, setSession] = useState(sessionStore.read);
  const [notice, setNotice] = useState<string | null>(null);

  const login = useCallback((next: Session) => {
    sessionStore.write(next);
    setSession(next);
  }, []);
  const logout = useCallback((reason?: string) => {
    sessionStore.write(null);
    setNotice(reason ?? null);
    setSession(null);
  }, []);

  return session ? <Dashboard key={session.token} session={session} onLogout={logout} /> : <Login notice={notice} onLogin={login} />;
}

createRoot(document.getElementById('root')!).render(<StrictMode><App /></StrictMode>);
