import type { APIRoute } from 'astro';
import { procitaj } from '../lib/env';

// Dok proizvod nema domenu (SITE_URL), cijela stranica je zatvorena za tražilice.
// Stranice za goste (/e/, /s/) i nadzorna ploča ostaju zatvorene i poslije.
export const GET: APIRoute = () => {
  const body = procitaj('SITE_URL')
    ? `User-agent: *
Allow: /
Disallow: /e/
Disallow: /s/
Disallow: /nadzorna
Disallow: /prijava
Disallow: /registracija
Disallow: /odjava
`
    : `User-agent: *
Disallow: /
`;
  return new Response(body, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
};
