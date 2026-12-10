import { env } from 'cloudflare:workers';

const vars = () => env as unknown as Record<string, unknown>;
const read = (name: string) => {
  const v = vars()[name];
  return typeof v === 'string' ? v.trim() : '';
};

// Javni ključ za widget. Ako nije postavljen, widget se ne prikazuje.
export function turnstileSiteKey(): string {
  return read('TURNSTILE_SITE_KEY');
}

// Provjera tokena na serveru. Ako TURNSTILE_SECRET_KEY nije postavljen, provjera se preskače
// (aplikacija radi i prije postavljanja Turnstilea), ali tada nema zaštite od botova.
export async function verifyTurnstile(
  token: string,
  ip: string | null,
): Promise<{ ok: boolean; skipped: boolean }> {
  const secret = read('TURNSTILE_SECRET_KEY');
  if (!secret) return { ok: true, skipped: true };
  if (!token) return { ok: false, skipped: false };

  const body = new URLSearchParams({ secret, response: token });
  if (ip) body.set('remoteip', ip);
  try {
    const r = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', {
      method: 'POST',
      body,
    });
    const j = (await r.json()) as { success?: boolean };
    return { ok: j.success === true, skipped: false };
  } catch {
    return { ok: false, skipped: false };
  }
}
