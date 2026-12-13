// QR kod kao SVG (biblioteka qrcode-generator, MIT). Crta se na poslužitelju, bez skripte u pregledniku.
import qrcode from 'qrcode-generator';

export function qrSvg(tekst: string, opis: string): string {
  const qr = qrcode(0, 'M');
  qr.addData(tekst);
  qr.make();
  const n = qr.getModuleCount();
  const rub = 4;
  let put = '';
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (qr.isDark(r, c)) put += `M${c + rub} ${r + rub}h1v1h-1z`;
  const v = n + rub * 2;
  const naslov = opis.replace(/[&<>"]/g, (z) => `&#${z.charCodeAt(0)};`);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${v} ${v}" shape-rendering="crispEdges" role="img" aria-label="${naslov}"><rect width="100%" height="100%" fill="#fff"/><path d="${put}" fill="#000"/></svg>`;
}

// Adresa u QR kodu: otvara se kamerom mobitela i vodi na potvrdu ulaza u nadzornoj ploči.
export const checkinAdresa = (osnova: string, kod: string) => `${osnova}/nadzorna/ulaz/${kod}`;
