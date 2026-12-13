import type { Jezik } from './i18n';
import type { Brend } from './brend';
import type { Blok } from './blokovi';

// Oblik podataka koje vraćaju funkcije event_javno i sudionik_po_tokenu (migracija 001).
export type Pitanje = {
  id: string;
  tip: 'tekst' | 'izbor' | 'da_ne';
  pitanje: Partial<Record<Jezik, string>>;
  opcije?: Partial<Record<Jezik, string>>[];
  obavezno?: boolean;
};

export type EventJavno = {
  slug: string;
  naziv: string;
  naziv_en: string;
  opis: string;
  opis_en: string;
  jezici: string[];
  pocetak: string | null;
  kraj: string | null;
  mjesto: string;
  adresa: string;
  pitanja: Pitanje[];
  registracija_otvorena: boolean;
  rok_prijave: string | null;
  rok_prosao: boolean;
  popunjeno: boolean;
  brend: Brend | null;
  // Samo u event_javno (microsite); na stranici gosta ih nema.
  blokovi?: Blok[];
};

export type Sudionik = {
  email: string;
  ime: string;
  prezime: string;
  tvrtka: string;
  jezik: Jezik;
  status: 'ceka' | 'dolazi' | 'ne_dolazi';
  odgovori: Record<string, string>;
  napomena: string;
  email_potvrden: boolean;
  // Od migracije 005.
  checkin_kod?: string;
  dosao?: boolean;
};

// Engleski tekst ako postoji, inače hrvatski.
export function naziv(e: EventJavno, j: Jezik): string {
  return (j === 'en' && e.naziv_en) || e.naziv;
}
export function opis(e: EventJavno, j: Jezik): string {
  return (j === 'en' && e.opis_en) || e.opis;
}
export function tekst(v: Partial<Record<Jezik, string>> | undefined, j: Jezik): string {
  return v?.[j] || v?.hr || v?.en || '';
}

// Odgovori na dodatna pitanja iz obrasca (polja q_<id>), samo za pitanja koja event ima.
export function odgovoriIzObrasca(f: FormData, pitanja: Pitanje[]): Record<string, string> {
  const o: Record<string, string> = {};
  for (const p of pitanja) {
    const v = String(f.get(`q_${p.id}`) ?? '').trim().slice(0, 1000);
    if (v) o[p.id] = v;
  }
  return o;
}

// Nedostaje li odgovor na obavezno pitanje.
export function nedostajeObavezno(o: Record<string, string>, pitanja: Pitanje[]): boolean {
  return pitanja.some((p) => p.obavezno && !o[p.id]);
}
