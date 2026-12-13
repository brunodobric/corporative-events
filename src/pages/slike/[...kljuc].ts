import type { APIRoute } from 'astro';
import { bucket } from '../../lib/slike';

// Slike evenata iz R2. Ključ je slučajan, pa se slike ne mogu pogađati; dugo se čuvaju u pregledniku.
export const GET: APIRoute = async ({ params }) => {
  const kljuc = params.kljuc ?? '';
  const b = bucket();
  if (!b || !/^e\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.(jpg|png|gif|webp)$/.test(kljuc)) return new Response('Nema slike', { status: 404 });
  const o = await b.get(kljuc);
  if (!o) return new Response('Nema slike', { status: 404 });
  return new Response(o.body, {
    headers: {
      'Content-Type': o.httpMetadata?.contentType ?? 'application/octet-stream',
      'Cache-Control': 'public, max-age=31536000, immutable',
      ETag: o.httpEtag,
      'X-Content-Type-Options': 'nosniff',
    },
  });
};
