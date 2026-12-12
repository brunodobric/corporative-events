import type { APIRoute } from 'astro';
import { STATUS, ucitajEvent } from '../../../lib/nadzorna';

// Izvoz gostiju u CSV (Excel ga otvara ispravno zbog BOM-a i točke-zareza). Isti filtri kao na popisu.
export const GET: APIRoute = async ({ params, locals, url }) => {
  const event = await ucitajEvent(locals.supabase, params.id ?? '');
  if (!event) return new Response('Nema eventa.', { status: 404 });

  let upit = locals.supabase
    .from('sudionici')
    .select('ime, prezime, tvrtka, email, jezik, izvor, status, odgovori, napomena, odgovoreno_at')
    .eq('event_id', event.id)
    .order('created_at');
  const status = url.searchParams.get('status') ?? '';
  if (status in STATUS) upit = upit.eq('status', status);
  const { data } = await upit;

  const pitanja = (event.pitanja as { id: string; pitanje?: { hr?: string } }[]).filter((p) => p && typeof p.id === 'string');
  const polje = (v: unknown) => {
    const s = v == null ? '' : String(v);
    // Ćelije koje počinju s = + - @ Excel bi izvršio kao formulu.
    const sigurno = /^[=+\-@]/.test(s) ? `'${s}` : s;
    return `"${sigurno.replace(/"/g, '""')}"`;
  };
  const zaglavlje = ['Ime', 'Prezime', 'Tvrtka', 'E-mail', 'Jezik', 'Izvor', 'Stanje', ...pitanja.map((p) => p.pitanje?.hr || p.id), 'Napomena', 'Odgovoreno'];
  const redovi = (data ?? []).map((s) => {
    const o = (s.odgovori ?? {}) as Record<string, string>;
    return [s.ime, s.prezime, s.tvrtka, s.email, s.jezik, s.izvor, STATUS[s.status] ?? s.status, ...pitanja.map((p) => o[p.id] ?? ''), s.napomena, s.odgovoreno_at ?? ''];
  });
  const csv = '﻿' + [zaglavlje, ...redovi].map((r) => r.map(polje).join(';')).join('\r\n');
  return new Response(csv, {
    headers: {
      'Content-Type': 'text/csv; charset=utf-8',
      'Content-Disposition': `attachment; filename="gosti-${event.slug}.csv"`,
      'Cache-Control': 'no-store',
    },
  });
};
