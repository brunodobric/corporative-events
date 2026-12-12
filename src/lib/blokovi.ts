import type { Jezik } from './i18n';

// Blokovi microsita (migracija 002). Sadržaj je JSON; tekstovi su po jeziku ({hr, en}).
export const VRSTE = {
  naslovna: 'Naslovna (slika, naslov, podnaslov)',
  tekst: 'Tekst (naslov i odlomci)',
  detalji: 'Kada i gdje (iz postavki eventa)',
  registracija: 'Registracija / potvrda dolaska',
} as const;
export type Vrsta = keyof typeof VRSTE;
export const jeVrsta = (v: unknown): v is Vrsta => typeof v === 'string' && v in VRSTE;

export type Tekst = Partial<Record<Jezik, string>>;
export type Sadrzaj = {
  naslov?: Tekst;
  podnaslov?: Tekst;
  tekst?: Tekst;
  slika_url?: string;
};
export type Blok = { vrsta: Vrsta; sadrzaj: Sadrzaj };

// Koja polja ima koja vrsta bloka (za uređivač).
export const POLJA: Record<Vrsta, { tekstovi: ('naslov' | 'podnaslov' | 'tekst')[]; slika: boolean }> = {
  naslovna: { tekstovi: ['naslov', 'podnaslov'], slika: true },
  tekst: { tekstovi: ['naslov', 'tekst'], slika: false },
  detalji: { tekstovi: ['naslov'], slika: false },
  registracija: { tekstovi: ['naslov', 'tekst'], slika: false },
};
export const NAZIV_POLJA = { naslov: 'Naslov', podnaslov: 'Podnaslov', tekst: 'Tekst' } as const;

// Početni blokovi novog eventa.
export const POCETNI: Vrsta[] = ['naslovna', 'detalji', 'tekst', 'registracija'];

// Sadržaj bloka iz obrasca uređivača (polja <polje>_hr, <polje>_en, slika_url).
export function sadrzajIzObrasca(f: FormData, vrsta: Vrsta): Sadrzaj {
  const s: Sadrzaj = {};
  for (const p of POLJA[vrsta].tekstovi) {
    const t: Tekst = {};
    for (const j of ['hr', 'en'] as const) {
      const v = String(f.get(`${p}_${j}`) ?? '').trim().slice(0, p === 'tekst' ? 5000 : 300);
      if (v) t[j] = v;
    }
    if (Object.keys(t).length) s[p] = t;
  }
  if (POLJA[vrsta].slika) {
    const url = String(f.get('slika_url') ?? '').trim();
    if (url) s.slika_url = url.slice(0, 1000);
  }
  return s;
}
