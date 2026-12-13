import { defineMiddleware } from 'astro:middleware';
import { createServerClient, parseCookieHeader } from '@supabase/ssr';
import { procitaj, supabaseUrl } from './lib/env';
import { jezikZahtjeva, KOLACIC_JEZIK } from './lib/i18n';

// Stranice za goste: bez provjere prijave i nikad u tražilicama (imena, e-mailovi).
// /auth/ (povratak s poveznice za prijavu) također ne treba prijavu.
//   /e/<slug>   javna registracija na event
//   /s/<token>  osobna poveznica gosta (odgovor, promjena prijave)
const ZA_GOSTE = /^\/(e|s)\//;
const BEZ_PRIJAVE = /^\/auth\//;

export const onRequest = defineMiddleware(async (context, next) => {
  const SUPABASE_URL = supabaseUrl();
  const SUPABASE_ANON_KEY = procitaj('SUPABASE_ANON_KEY');

  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
    const missing = [!SUPABASE_URL && 'SUPABASE_URL', !SUPABASE_ANON_KEY && 'SUPABASE_ANON_KEY'].filter(Boolean).join(', ');
    return new Response(`Aplikacija nije postavljena: nedostaje ${missing}.`, {
      status: 500,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' },
    });
  }

  const supabase = createServerClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    cookies: {
      getAll() {
        return parseCookieHeader(context.request.headers.get('Cookie') ?? '').flatMap((c) =>
          c.value === undefined ? [] : [{ name: c.name, value: c.value }],
        );
      },
      setAll(list) {
        for (const { name, value, options } of list) {
          // Sesija se čita samo na serveru, pa je kolačić httpOnly (JavaScript na stranici ga ne vidi).
          context.cookies.set(name, value, { ...options, httpOnly: true, secure: true, sameSite: 'lax', path: '/' });
        }
      },
    },
  });

  context.locals.supabase = supabase;
  context.locals.user = null;
  context.locals.admin = false;

  const path = context.url.pathname;
  const zaGoste = ZA_GOSTE.test(path);

  // Jezik: ?lang= se pamti u kolačiću, da ostane i na sljedećoj stranici.
  const jezik = jezikZahtjeva(context.url, context.cookies.get(KOLACIC_JEZIK)?.value, context.request.headers.get('Accept-Language'));
  context.locals.jezik = jezik;
  if (context.url.searchParams.has('lang')) {
    context.cookies.set(KOLACIC_JEZIK, jezik, { path: '/', maxAge: 365 * 86400, secure: true, sameSite: 'lax' });
  }

  if (!zaGoste && !BEZ_PRIJAVE.test(path)) {
    const { data } = await supabase.auth.getUser();
    context.locals.user = data.user ?? null;
    if (context.locals.user && path.startsWith('/nadzorna')) {
      const { data: admin } = await supabase.rpc('je_admin');
      context.locals.admin = admin === true;
    }
  }

  if (path.startsWith('/nadzorna') && !context.locals.user) {
    return context.redirect(path === '/nadzorna' ? '/prijava' : `/prijava?dalje=${encodeURIComponent(path + context.url.search)}`);
  }

  const response = await next();

  // Sigurnosna zaglavlja. Kopiramo odgovor jer njegova zaglavlja mogu biti nepromjenjiva.
  const res = new Response(response.body, response);
  const csp = [
    "default-src 'self'",
    "base-uri 'self'",
    "object-src 'none'",
    "frame-ancestors 'none'",
    "form-action 'self'",
    // Astro ubacuje male inline skripte; Turnstile učitava skriptu i okvir s Cloudflarea.
    "script-src 'self' 'unsafe-inline' https://challenges.cloudflare.com",
    'frame-src https://challenges.cloudflare.com',
    "connect-src 'self' https://challenges.cloudflare.com",
    "style-src 'self' 'unsafe-inline'",
    // Logo i slike brenda mogu biti na bilo kojoj https adresi (CDN klijenta, Supabase Storage).
    "img-src 'self' data: blob: https:",
  ].join('; ');
  res.headers.set('Content-Security-Policy', csp);
  res.headers.set('X-Content-Type-Options', 'nosniff');
  res.headers.set('X-Frame-Options', 'DENY');
  res.headers.set('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.headers.set('Permissions-Policy', 'camera=(), microphone=(), geolocation=(), payment=()');
  res.headers.set('Strict-Transport-Security', 'max-age=31536000');
  // Dok proizvod nema ime i vlastitu domenu, ništa ne ide u tražilice (INDEKSIRANJE=da tek tada;
  // SITE_URL je samo adresa za poveznice). Stranice za goste, nadzorna ploča i *.workers.dev ostaju noindex.
  if (zaGoste || path.startsWith('/nadzorna') || procitaj('INDEKSIRANJE') !== 'da' || context.url.hostname.endsWith('.workers.dev')) {
    res.headers.set('X-Robots-Tag', 'noindex, nofollow');
  }
  return res;
});
