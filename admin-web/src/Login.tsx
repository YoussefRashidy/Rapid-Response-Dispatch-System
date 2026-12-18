import { useState, type FormEvent } from 'react';
import { ApiError, type Session } from '@dispatch/shared';
import { api } from './config';
import { EmergencyIcon } from './EmergencyIcon';

interface Props {
  notice: string | null;
  onLogin(session: Session): void;
}

export function Login({ notice, onLogin }: Props) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [visible, setVisible] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(notice);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!email.trim() || !password) {
      setError('Enter your email and password.');
      return;
    }
    setBusy(true);
    setError(null);
    try {
      const session = await api.login(email.trim(), password);
      if (session.role === 'ADMIN') {
        onLogin(session);
        return;
      }
      setError('This account is not an administrator. Citizens and operators use the mobile app.');
    } catch (failure) {
      setError(failure instanceof ApiError ? `${failure.message}.` : 'Something went wrong. Try again.');
    }
    setBusy(false);
  }

  return (
    <div className="login">
      <header>
        <span className="logo"><EmergencyIcon /></span>
        <h1>Rapid Response Dispatch</h1>
        <p>Administrator Console • Alexandria Sector</p>
      </header>
      <main>
        <h2>Admin Sign In</h2>
        <p>Sign in with your dispatcher credentials to open the live map.</p>
        <form onSubmit={(event) => void submit(event)} noValidate>
          <label>
            Admin Email
            <input type="email" autoComplete="email" autoFocus value={email} onChange={(event) => setEmail(event.target.value)} />
          </label>
          <label htmlFor="password">Password</label>
          <div className="password">
            <input id="password" type={visible ? 'text' : 'password'} autoComplete="current-password"
              value={password} onChange={(event) => setPassword(event.target.value)} />
            <button type="button" aria-label={visible ? 'Hide password' : 'Show password'} onClick={() => setVisible(!visible)}>
              {visible ? 'Hide' : 'Show'}
            </button>
          </div>
          {error && <p className="error" role="alert">{error}</p>}
          <button type="submit" className="primary" disabled={busy}>{busy ? 'Signing in…' : 'Sign In to Dispatch'}</button>
        </form>
      </main>
    </div>
  );
}
