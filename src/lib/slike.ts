// Slike za stranice evenata u Cloudflare R2 (binding SLIKE u wrangler.jsonc).
// Spremaju se pod e/<id eventa>/<uuid>.<nastavak> i poslužuju na /slike/<ključ>.
import { env } from 'cloudflare:workers';
import type { SpremiSliku } from './blokovi';

type R2Objekt = { body: ReadableStream; httpMetadata?: { contentType?: string }; httpEtag: string };
type R2Bucket = {
  put(kljuc: string, podaci: ArrayBuffer, o?: { httpMetadata?: { contentType?: string } }): Promise<unknown>;
  get(kljuc: string): Promise<R2Objekt | null>;
};

export function bucket(): R2Bucket | null {
  const b = (env as unknown as Record<string, unknown>).SLIKE;
  return b && typeof b === 'object' && 'put' in b ? (b as R2Bucket) : null;
}

export const NAJVECA_SLIKA = 5 * 1024 * 1024;

// Vrsta slike prema prvim bajtovima (ne vjerujemo imenu datoteke ni pregledniku).
function vrstaSlike(b: Uint8Array): { tip: string; nastavak: string } | null {
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return { tip: 'image/jpeg', nastavak: 'jpg' };
  if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return { tip: 'image/png', nastavak: 'png' };
  if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) return { tip: 'image/gif', nastavak: 'gif' };
  if (String.fromCharCode(...b.subarray(0, 4)) === 'RIFF' && String.fromCharCode(...b.subarray(8, 12)) === 'WEBP') return { tip: 'image/webp', nastavak: 'webp' };
  return null;
}

export class GreskaSlike extends Error {}

// Funkcija za uređivač: sprema sliku eventa i vraća njezinu adresu.
export function spremacSlika(eventId: string): SpremiSliku {
  return async (f: File) => {
    const b = bucket();
    if (!b) throw new GreskaSlike('Spremište slika (R2) nije povezano s Workerom.');
    if (f.size > NAJVECA_SLIKA) throw new GreskaSlike(`Slika „${f.name}“ je veća od 5 MB.`);
    const podaci = await f.arrayBuffer();
    const vrsta = vrstaSlike(new Uint8Array(podaci.slice(0, 12)));
    if (!vrsta) throw new GreskaSlike(`„${f.name}“ nije slika u formatu JPG, PNG, WebP ili GIF.`);
    const kljuc = `e/${eventId}/${crypto.randomUUID()}.${vrsta.nastavak}`;
    await b.put(kljuc, podaci, { httpMetadata: { contentType: vrsta.tip } });
    return `/slike/${kljuc}`;
  };
}
