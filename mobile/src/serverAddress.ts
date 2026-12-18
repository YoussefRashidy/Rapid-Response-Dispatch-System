/** Accepts what people type, for example "192.168.1.5", and returns a full address, or null when it is not one. */
export function parseServerAddress(text: string): string | null {
  const match = /^(?:(https?):\/\/)?([a-z0-9.-]+)(?::(\d{1,5}))?\/*$/i.exec(text.trim());
  if (!match) return null;
  const [, scheme, host, port] = match;
  if (scheme?.toLowerCase() === 'https') return `https://${host}${port ? `:${port}` : ''}`;
  return `http://${host}:${port ?? 8080}`;
}

/** During development the server usually runs on the computer that also serves the app's code. */
export function addressFromDevServer(hostUri: string | undefined): string {
  const host = hostUri?.split(':')[0];
  if (!host) return '';
  // Inside the emulator, "localhost" is the emulator itself and 10.0.2.2 is the computer
  return `http://${host === 'localhost' || host === '127.0.0.1' ? '10.0.2.2' : host}:8080`;
}
