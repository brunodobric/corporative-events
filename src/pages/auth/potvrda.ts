import type { APIRoute } from 'astro';
import type { EmailOtpType } from '@supabase/supabase-js';

// Povratak s poveznice za prijavu iz e-maila. Supabase šalje ili ?code= (PKCE, ista sesija preglednika)
// ili ?token_hash=&type= (ako je predložak maila prilagođen). U oba slučaja ovdje nastaje sesija.
export const GET: APIRoute = async ({ url, locals, redirect }) => {
  const daljeRaw = url.searchParams.get('dalje') ?? '';
  const dalje = /^\/nadzorna(\/[a-z0-9-]+)*$/.test(daljeRaw) ? daljeRaw : '/nadzorna';
  const code = url.searchParams.get('code');
  const tokenHash = url.searchParams.get('token_hash');
  const type = url.searchParams.get('type') as EmailOtpType | null;

  let ok = false;
  if (code) {
    const { error } = await locals.supabase.auth.exchangeCodeForSession(code);
    ok = !error;
  } else if (tokenHash && type) {
    const { error } = await locals.supabase.auth.verifyOtp({ token_hash: tokenHash, type });
    ok = !error;
  }
  return redirect(ok ? dalje : '/prijava?greska=poveznica');
};
