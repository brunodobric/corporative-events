// Polja datetime-local nemaju vremensku zonu; eventi su u Hrvatskoj (Europe/Zagreb).

// Pomak Zagreba prema UTC za zadani lokalni datum (+01:00 zimi, +02:00 ljeti).
function zagrebOffset(lokalno: string): string {
  const d = new Date(`${lokalno}:00Z`);
  const ime = new Intl.DateTimeFormat('en-US', { timeZone: 'Europe/Zagreb', timeZoneName: 'shortOffset' })
    .formatToParts(d)
    .find((p) => p.type === 'timeZoneName')?.value;
  const m = /GMT([+-]\d+)/.exec(ime ?? '');
  const h = m ? Number(m[1]) : 1;
  return `${h >= 0 ? '+' : '-'}${String(Math.abs(h)).padStart(2, '0')}:00`;
}

// "2027-03-14T09:30" (Zagreb) -> ISO u UTC, ili null.
export function izLokalnog(v: FormDataEntryValue | null): string | null {
  const s = String(v ?? '').trim();
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(s)) return null;
  const d = new Date(`${s}:00${zagrebOffset(s)}`);
  return Number.isNaN(d.getTime()) ? null : d.toISOString();
}

// ISO -> vrijednost za datetime-local (Zagreb).
export function uLokalno(iso: string | null): string {
  if (!iso) return '';
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Zagreb', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
      .formatToParts(new Date(iso))
      .map((x) => [x.type, x.value]),
  );
  return `${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}`;
}
