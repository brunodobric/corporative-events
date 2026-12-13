// Uvoz popisa gostiju iz CSV-a ili Excela (.xlsx), bez biblioteka.
// .xlsx je ZIP s XML datotekama; raspakira se ugrađenim DecompressionStream('deflate-raw').

export type Tablica = string[][];

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

// Tekst datoteke: UTF-8, a ako nije ispravan UTF-8, Windows-1250 (stari Excel na hrvatskom).
export function dekodiraj(b: Uint8Array): string {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(b).replace(/^﻿/, '');
  } catch {
    try {
      return new TextDecoder('windows-1250').decode(b);
    } catch {
      return new TextDecoder('utf-8').decode(b);
    }
  }
}

// Razdjelnik: onaj od ; , tab koji se najčešće pojavljuje u prvom retku (izvan navodnika).
function razdjelnik(tekst: string): string {
  const prvi = tekst.split(/\r?\n/, 1)[0] ?? '';
  let najbolji = ',';
  let max = -1;
  for (const r of [';', ',', '\t']) {
    const n = prvi.split(r).length;
    if (n > max) {
      max = n;
      najbolji = r;
    }
  }
  return najbolji;
}

export function citajCsv(tekst: string): Tablica {
  const r = razdjelnik(tekst);
  const redovi: Tablica = [];
  let red: string[] = [];
  let polje = '';
  let uNavodnicima = false;
  for (let i = 0; i < tekst.length; i++) {
    const c = tekst[i];
    if (uNavodnicima) {
      if (c === '"' && tekst[i + 1] === '"') {
        polje += '"';
        i++;
      } else if (c === '"') uNavodnicima = false;
      else polje += c;
    } else if (c === '"' && polje === '') uNavodnicima = true;
    else if (c === r) {
      red.push(polje);
      polje = '';
    } else if (c === '\n' || c === '\r') {
      if (c === '\r' && tekst[i + 1] === '\n') i++;
      red.push(polje);
      redovi.push(red);
      red = [];
      polje = '';
    } else polje += c;
  }
  if (polje !== '' || red.length) {
    red.push(polje);
    redovi.push(red);
  }
  return redovi;
}

// ---------------------------------------------------------------------------
// XLSX (prvi list)
// ---------------------------------------------------------------------------

async function inflate(podaci: Uint8Array): Promise<Uint8Array> {
  const s = new Blob([new Uint8Array(podaci)]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
  return new Uint8Array(await new Response(s).arrayBuffer());
}

// Datoteke iz ZIP-a po imenu (središnji direktorij na kraju datoteke).
async function raspakiraj(zip: Uint8Array, trazene: (ime: string) => boolean): Promise<Map<string, string>> {
  const dv = new DataView(zip.buffer, zip.byteOffset, zip.byteLength);
  let kraj = -1;
  for (let i = zip.length - 22; i >= Math.max(0, zip.length - 65557); i--) {
    if (dv.getUint32(i, true) === 0x06054b50) {
      kraj = i;
      break;
    }
  }
  if (kraj < 0) throw new Error('zip');
  const broj = dv.getUint16(kraj + 10, true);
  let p = dv.getUint32(kraj + 16, true);
  const van = new Map<string, string>();
  const dek = new TextDecoder();
  for (let n = 0; n < broj; n++) {
    if (dv.getUint32(p, true) !== 0x02014b50) throw new Error('zip');
    const metoda = dv.getUint16(p + 10, true);
    const velicina = dv.getUint32(p + 20, true);
    const duljinaImena = dv.getUint16(p + 28, true);
    const extra = dv.getUint16(p + 30, true);
    const komentar = dv.getUint16(p + 32, true);
    const lokalni = dv.getUint32(p + 42, true);
    const ime = dek.decode(zip.subarray(p + 46, p + 46 + duljinaImena));
    p += 46 + duljinaImena + extra + komentar;
    if (!trazene(ime)) continue;
    const pocetak = lokalni + 30 + dv.getUint16(lokalni + 26, true) + dv.getUint16(lokalni + 28, true);
    const sirovo = zip.subarray(pocetak, pocetak + velicina);
    const bajtovi = metoda === 0 ? sirovo : metoda === 8 ? await inflate(sirovo) : null;
    if (bajtovi) van.set(ime, dek.decode(bajtovi));
  }
  return van;
}

const ENTITETI: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };
const odXml = (s: string) =>
  s.replace(/&(#x?[0-9a-fA-F]+|amp|lt|gt|quot|apos);/g, (_, e: string) =>
    e[0] === '#' ? String.fromCodePoint(e[1] === 'x' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10)) : ENTITETI[e],
  );
// Sav tekst iz <t> elemenata (bogati tekst ima više dijelova).
const tekstovi = (xml: string) => [...xml.matchAll(/<t(?:\s[^>]*)?>([\s\S]*?)<\/t>/g)].map((m) => odXml(m[1])).join('');

// Indeks stupca iz oznake ćelije (A1 → 0, AB7 → 27).
function stupac(ref: string): number {
  let n = 0;
  for (const c of ref.replace(/\d+$/, '')) n = n * 26 + (c.charCodeAt(0) - 64);
  return n - 1;
}

export async function citajXlsx(b: Uint8Array): Promise<Tablica> {
  const dat = await raspakiraj(b, (ime) => ime === 'xl/sharedStrings.xml' || ime === 'xl/workbook.xml' || ime === 'xl/_rels/workbook.xml.rels' || /^xl\/worksheets\/sheet\d+\.xml$/.test(ime));
  const zajednicki = [...(dat.get('xl/sharedStrings.xml') ?? '').matchAll(/<si>([\s\S]*?)<\/si>/g)].map((m) => tekstovi(m[1]));
  // Prvi list prema workbook.xml, inače sheet1.xml.
  let put = 'xl/worksheets/sheet1.xml';
  const rid = /<sheet\b[^>]*\br:id="([^"]+)"/.exec(dat.get('xl/workbook.xml') ?? '')?.[1];
  const cilj = rid && new RegExp(`<Relationship\\b[^>]*Id="${rid}"[^>]*Target="([^"]+)"`).exec(dat.get('xl/_rels/workbook.xml.rels') ?? '')?.[1];
  if (cilj) put = cilj.startsWith('/') ? cilj.slice(1) : `xl/${cilj}`;
  const list = dat.get(put) ?? [...dat.entries()].find(([k]) => k.startsWith('xl/worksheets/'))?.[1];
  if (!list) throw new Error('list');

  const redovi: Tablica = [];
  for (const r of list.matchAll(/<row\b[^>]*>([\s\S]*?)<\/row>/g)) {
    const red: string[] = [];
    for (const c of r[1].matchAll(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g)) {
      const atributi = c[1];
      const ref = /\br="([A-Z]+\d+)"/.exec(atributi)?.[1];
      const tip = /\bt="([^"]+)"/.exec(atributi)?.[1];
      const sadrzaj = c[2] ?? '';
      const v = /<v>([\s\S]*?)<\/v>/.exec(sadrzaj)?.[1];
      let vrijednost = '';
      if (tip === 's' && v !== undefined) vrijednost = zajednicki[Number(v)] ?? '';
      else if (tip === 'inlineStr') vrijednost = tekstovi(sadrzaj);
      else if (v !== undefined) vrijednost = odXml(v);
      const i = ref ? stupac(ref) : red.length;
      while (red.length < i) red.push('');
      red[i] = vrijednost.trim();
    }
    redovi.push(red);
  }
  return redovi;
}

export async function citajDatoteku(ime: string, b: Uint8Array): Promise<Tablica> {
  const jeZip = b[0] === 0x50 && b[1] === 0x4b;
  if (/\.xlsx$/i.test(ime) || jeZip) return citajXlsx(b);
  if (/\.xls$/i.test(ime) || (b[0] === 0xd0 && b[1] === 0xcf)) throw new Error('xls');
  return citajCsv(dekodiraj(b));
}

// ---------------------------------------------------------------------------
// Stupci i gosti
// ---------------------------------------------------------------------------

export const POLJA_UVOZA = {
  email: 'E-mail',
  ime: 'Ime',
  prezime: 'Prezime',
  ime_prezime: 'Ime i prezime (zajedno)',
  tvrtka: 'Tvrtka',
  jezik: 'Jezik (hr/en)',
} as const;
export type PoljeUvoza = keyof typeof POLJA_UVOZA;
export const jePoljeUvoza = (v: unknown): v is PoljeUvoza => typeof v === 'string' && v in POLJA_UVOZA;

const bezKvacica = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/đ/g, 'd').replace(/[^a-z]/g, '');
const NAZIVI: Record<PoljeUvoza, string[]> = {
  email: ['email', 'mail', 'emailadresa', 'adresa', 'emailaddress'],
  ime: ['ime', 'firstname', 'givenname', 'first'],
  prezime: ['prezime', 'lastname', 'surname', 'familyname', 'last'],
  ime_prezime: ['imeiprezime', 'imeprezime', 'name', 'fullname', 'naziv', 'gost', 'sudionik'],
  tvrtka: ['tvrtka', 'firma', 'poduzece', 'kompanija', 'company', 'organisation', 'organization', 'organizacija'],
  jezik: ['jezik', 'language', 'lang'],
};

export const jeEmail = (s: string) => s.length <= 254 && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s);

// Prepoznaje stupce prema zaglavlju; ako prvi redak nema zaglavlje (u njemu je već e-mail), vraća bezZaglavlja.
export function prepoznajStupce(t: Tablica): { mapa: (PoljeUvoza | '')[]; bezZaglavlja: boolean } {
  const prvi = t[0] ?? [];
  const sirina = Math.max(0, ...t.slice(0, 50).map((r) => r.length));
  const mapa: (PoljeUvoza | '')[] = Array(sirina).fill('');
  const bezZaglavlja = prvi.some((c) => jeEmail(c.trim()));
  if (!bezZaglavlja) {
    prvi.forEach((naslov, i) => {
      const k = bezKvacica(naslov);
      const polje = (Object.keys(NAZIVI) as PoljeUvoza[]).find((p) => !mapa.includes(p) && NAZIVI[p].includes(k));
      if (polje) mapa[i] = polje;
    });
  }
  // E-mail bez naslova: stupac u kojem je većina vrijednosti e-mail.
  if (!mapa.includes('email')) {
    const podaci = t.slice(bezZaglavlja ? 0 : 1, 51);
    for (let i = 0; i < sirina; i++) {
      if (mapa[i]) continue;
      const n = podaci.filter((r) => jeEmail((r[i] ?? '').trim())).length;
      if (podaci.length && n >= podaci.length / 2) {
        mapa[i] = 'email';
        break;
      }
    }
  }
  return { mapa, bezZaglavlja };
}

export type GostUvoz = { email: string; ime: string; prezime: string; tvrtka: string; jezik: 'hr' | 'en' };
export type Pregled = {
  novi: GostUvoz[];
  neispravni: { red: number; vrijednost: string }[];
  dupliUDatoteci: number;
  vecNaPopisu: number;
};

// Pretvara retke u goste prema mapi stupaca. postojeci: e-mailovi već na popisu (mala slova).
export function pripremiGoste(t: Tablica, mapa: (PoljeUvoza | '')[], bezZaglavlja: boolean, postojeci: Set<string>, zadaniJezik: 'hr' | 'en'): Pregled {
  const pregled: Pregled = { novi: [], neispravni: [], dupliUDatoteci: 0, vecNaPopisu: 0 };
  const vidjeni = new Set<string>();
  const uzmi = (r: string[], p: PoljeUvoza) => {
    const i = mapa.indexOf(p);
    return i < 0 ? '' : (r[i] ?? '').replace(/\s+/g, ' ').trim();
  };
  t.forEach((r, n) => {
    if (n === 0 && !bezZaglavlja) return;
    if (r.every((c) => !c.trim())) return;
    const email = uzmi(r, 'email').toLowerCase().replace(/^mailto:/, '');
    if (!jeEmail(email)) {
      pregled.neispravni.push({ red: n + 1, vrijednost: email || r.filter(Boolean).join(', ').slice(0, 80) });
      return;
    }
    if (vidjeni.has(email)) {
      pregled.dupliUDatoteci++;
      return;
    }
    vidjeni.add(email);
    if (postojeci.has(email)) {
      pregled.vecNaPopisu++;
      return;
    }
    let ime = uzmi(r, 'ime');
    let prezime = uzmi(r, 'prezime');
    const zajedno = uzmi(r, 'ime_prezime');
    if (zajedno && !ime && !prezime) {
      const dijelovi = zajedno.split(' ');
      prezime = dijelovi.length > 1 ? dijelovi.pop() ?? '' : '';
      ime = dijelovi.join(' ');
    }
    const j = uzmi(r, 'jezik').toLowerCase();
    const jezik = j.startsWith('en') || j === 'engleski' ? 'en' : j.startsWith('hr') || j === 'hrvatski' ? 'hr' : zadaniJezik;
    pregled.novi.push({ email, ime: ime.slice(0, 100), prezime: prezime.slice(0, 100), tvrtka: uzmi(r, 'tvrtka').slice(0, 200), jezik });
  });
  return pregled;
}
