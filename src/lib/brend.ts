// Brend eventa (migracija 002): logo, boje i font. Na stranicama za goste postaje skup CSS varijabli,
// pa svaki event izgleda kao stranica klijenta bez posebnog koda.
export type Brend = {
  naziv: string;
  logo_url: string;
  boja_primarna: string;
  boja_pozadina: string;
  boja_tekst: string;
  font: 'sans' | 'serif' | 'mono';
};

export const FONTOVI: Record<Brend['font'], { naziv: string; css: string }> = {
  sans: { naziv: 'Bez serifa (moderni)', css: "system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif" },
  serif: { naziv: 'Serifni (klasični)', css: "Georgia, 'Times New Roman', serif" },
  mono: { naziv: 'Tehnički (monospace)', css: "ui-monospace, 'SF Mono', Menlo, Consolas, monospace" },
};

const HEX = /^#[0-9a-fA-F]{6}$/;
export const jeBoja = (v: string) => HEX.test(v);

// Malo tamnija nijansa primarne boje za hover.
function tamnije(hex: string, udio = 0.15): string {
  const n = parseInt(hex.slice(1), 16);
  const k = (c: number) => Math.max(0, Math.round(c * (1 - udio)));
  const r = k((n >> 16) & 255), g = k((n >> 8) & 255), b = k(n & 255);
  return `#${((1 << 24) | (r << 16) | (g << 8) | b).toString(16).slice(1)}`;
}

// Inline stil za <body>. Vrijednosti su provjerene (baza ih dopušta samo u obliku #rrggbb).
export function stilBrenda(b: Brend | null | undefined): string | undefined {
  if (!b) return undefined;
  const dijelovi: string[] = [];
  if (jeBoja(b.boja_primarna)) dijelovi.push(`--boja:${b.boja_primarna}`, `--boja-hover:${tamnije(b.boja_primarna)}`);
  if (jeBoja(b.boja_pozadina)) dijelovi.push(`--pozadina:${b.boja_pozadina}`);
  if (jeBoja(b.boja_tekst)) dijelovi.push(`--tekst:${b.boja_tekst}`);
  dijelovi.push(`--font:${(FONTOVI[b.font] ?? FONTOVI.sans).css}`);
  return dijelovi.join(';');
}

// Samo https adrese slika (logo, naslovna slika).
export function sigurnaSlika(url: unknown): string {
  const s = typeof url === 'string' ? url.trim() : '';
  // Vanjska https adresa ili slika učitana u naše spremište (/slike/...).
  return (/^https:\/\/[^\s"'<>]+$/.test(s) || /^\/slike\/[A-Za-z0-9/._-]+$/.test(s)) && s.length <= 1000 ? s : '';
}
