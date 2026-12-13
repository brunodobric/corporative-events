import type { Jezik } from './i18n';

// Blokovi microsita (migracije 002 i 004). Sadržaj je JSON; tekstovi su po jeziku ({hr, en}).
export const VRSTE = {
  naslovna: 'Naslovna (slika, naslov, podnaslov)',
  tekst: 'Tekst (naslov i odlomci)',
  detalji: 'Kada i gdje (iz postavki eventa)',
  agenda: 'Agenda (program po satima)',
  govornici: 'Govornici',
  faq: 'Česta pitanja',
  galerija: 'Galerija slika',
  registracija: 'Registracija / potvrda dolaska',
} as const;
export type Vrsta = keyof typeof VRSTE;
export const jeVrsta = (v: unknown): v is Vrsta => typeof v === 'string' && v in VRSTE;

export type Tekst = Partial<Record<Jezik, string>>;
// Stavka liste (agenda, govornici, FAQ, galerija): tekstovi po jeziku ili obični tekst (vrijeme, ime, slika).
export type Stavka = Record<string, Tekst | string>;
export type Sadrzaj = {
  naslov?: Tekst;
  podnaslov?: Tekst;
  tekst?: Tekst;
  slika_url?: string;
  stavke?: Stavka[];
};
export type Blok = { vrsta: Vrsta; sadrzaj: Sadrzaj };

// Koja polja ima koja vrsta bloka (za uređivač).
export const POLJA: Record<Vrsta, { tekstovi: ('naslov' | 'podnaslov' | 'tekst')[]; slika: boolean }> = {
  naslovna: { tekstovi: ['naslov', 'podnaslov'], slika: true },
  tekst: { tekstovi: ['naslov', 'tekst'], slika: false },
  detalji: { tekstovi: ['naslov'], slika: false },
  agenda: { tekstovi: ['naslov'], slika: false },
  govornici: { tekstovi: ['naslov'], slika: false },
  faq: { tekstovi: ['naslov'], slika: false },
  galerija: { tekstovi: ['naslov'], slika: false },
  registracija: { tekstovi: ['naslov', 'tekst'], slika: false },
};
export const NAZIV_POLJA = { naslov: 'Naslov', podnaslov: 'Podnaslov', tekst: 'Tekst' } as const;

// Polja stavki po vrsti. jezik: tekst po jeziku; dugo: više redaka; slika: adresa slike ili učitavanje.
export type PoljeStavke = { kljuc: string; naziv: string; jezik: boolean; dugo?: boolean; slika?: boolean; max: number };
export const STAVKE: Partial<Record<Vrsta, { naziv: string; polja: PoljeStavke[] }>> = {
  agenda: {
    naziv: 'Točka programa',
    polja: [
      { kljuc: 'vrijeme', naziv: 'Vrijeme (npr. 9:00 ili 9:00 do 9:30)', jezik: false, max: 40 },
      { kljuc: 'naslov', naziv: 'Naslov', jezik: true, max: 300 },
      { kljuc: 'opis', naziv: 'Opis', jezik: true, dugo: true, max: 1000 },
    ],
  },
  govornici: {
    naziv: 'Govornik',
    polja: [
      { kljuc: 'ime', naziv: 'Ime i prezime', jezik: false, max: 120 },
      { kljuc: 'uloga', naziv: 'Funkcija i tvrtka', jezik: true, max: 200 },
      { kljuc: 'opis', naziv: 'Kratka biografija', jezik: true, dugo: true, max: 1000 },
      { kljuc: 'slika', naziv: 'Fotografija', jezik: false, slika: true, max: 1000 },
    ],
  },
  faq: {
    naziv: 'Pitanje',
    polja: [
      { kljuc: 'pitanje', naziv: 'Pitanje', jezik: true, max: 300 },
      { kljuc: 'odgovor', naziv: 'Odgovor', jezik: true, dugo: true, max: 2000 },
    ],
  },
  galerija: {
    naziv: 'Slika',
    polja: [
      { kljuc: 'slika', naziv: 'Slika', jezik: false, slika: true, max: 1000 },
      { kljuc: 'opis', naziv: 'Opis slike (za čitače ekrana i potpis)', jezik: true, max: 200 },
    ],
  },
};
export const NAJVISE_STAVKI = 40;

// Učitavanje slike: vraća adresu spremljene slike, null ako datoteke nema, ili baca grešku s porukom.
export type SpremiSliku = (f: File) => Promise<string | null>;

// Početni blokovi novog eventa.
export const POCETNI: Vrsta[] = ['naslovna', 'detalji', 'tekst', 'registracija'];

// Sadržaj bloka iz obrasca (polja <polje>_<jezik>, slika_url, slika_datoteka i stavke st_<i>_<polje>[_<jezik>]).
export async function sadrzajIzObrasca(f: FormData, vrsta: Vrsta, spremiSliku: SpremiSliku): Promise<Sadrzaj> {
  const s: Sadrzaj = {};
  const tx = (k: string, max: number) => String(f.get(k) ?? '').trim().slice(0, max);
  for (const p of POLJA[vrsta].tekstovi) {
    const t: Tekst = {};
    for (const j of ['hr', 'en'] as const) {
      const v = tx(`${p}_${j}`, p === 'tekst' ? 5000 : 300);
      if (v) t[j] = v;
    }
    if (Object.keys(t).length) s[p] = t;
  }
  const slika = async (kljucUrl: string, kljucDatoteke: string) => {
    const d = f.get(kljucDatoteke);
    const nova = d instanceof File && d.size > 0 ? await spremiSliku(d) : null;
    return nova ?? tx(kljucUrl, 1000);
  };
  if (POLJA[vrsta].slika) {
    const url = await slika('slika_url', 'slika_datoteka');
    if (url) s.slika_url = url;
  }
  const opis = STAVKE[vrsta];
  if (opis) {
    const broj = Math.min(Number(f.get('broj_stavki')) || 0, NAJVISE_STAVKI + 5);
    const stavke: Stavka[] = [];
    for (let i = 0; i < broj && stavke.length < NAJVISE_STAVKI; i++) {
      if (f.get(`st_${i}_obrisi`)) continue;
      const st: Stavka = {};
      for (const p of opis.polja) {
        const k = `st_${i}_${p.kljuc}`;
        if (p.slika) {
          const url = await slika(k, `${k}_datoteka`);
          if (url) st[p.kljuc] = url;
        } else if (p.jezik) {
          const t: Tekst = {};
          for (const j of ['hr', 'en'] as const) {
            const v = tx(`${k}_${j}`, p.max);
            if (v) t[j] = v;
          }
          if (Object.keys(t).length) st[p.kljuc] = t;
        } else {
          const v = tx(k, p.max);
          if (v) st[p.kljuc] = v;
        }
      }
      if (Object.keys(st).length) stavke.push(st);
    }
    // Galerija: više slika odjednom.
    if (vrsta === 'galerija') {
      for (const d of f.getAll('vise_slika')) {
        if (stavke.length >= NAJVISE_STAVKI) break;
        const url = d instanceof File && d.size > 0 ? await spremiSliku(d) : null;
        if (url) stavke.push({ slika: url });
      }
    }
    s.stavke = stavke;
  }
  return s;
}

// Tekst stavke na jeziku (ili prvi koji postoji) i obični tekst stavke.
export function tekstStavke(st: Stavka, kljuc: string, j: Jezik): string {
  const v = st[kljuc];
  if (typeof v === 'string') return v;
  return v?.[j] || v?.hr || v?.en || '';
}
