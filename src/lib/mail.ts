import { procitaj } from './env';
import type { Jezik } from './i18n';

// Slanje e-pošte preko Resenda (bez biblioteke). Varijable: RESEND_API_KEY, MAIL_FROM
// (npr. "Ime proizvoda <prijave@domena.hr>", domena mora biti potvrđena u Resendu).
// Bez njih se mail ne šalje, nego se poveznica zapiše u log (korisno lokalno).
export async function posaljiMail(m: { to: string; subject: string; text: string; html: string; kljuc?: string }): Promise<boolean> {
  const kljuc = procitaj('RESEND_API_KEY');
  const from = procitaj('MAIL_FROM');
  if (!kljuc || !from) {
    console.log('mail nije postavljen, preskačem slanje', { to: m.to, subject: m.subject, text: m.text });
    return false;
  }
  const r = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${kljuc}`,
      'Content-Type': 'application/json',
      ...(m.kljuc ? { 'Idempotency-Key': m.kljuc } : {}),
    },
    body: JSON.stringify({ from, to: [m.to], subject: m.subject, text: m.text, html: m.html }),
  });
  if (!r.ok) console.error('resend', r.status, await r.text());
  return r.ok;
}

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

// Mail s osobnom poveznicom nakon registracije na event.
export function mailPoveznica(jezik: Jezik, nazivEventa: string, poveznica: string) {
  const hr = jezik === 'hr';
  const subject = hr ? `Vaša prijava: ${nazivEventa}` : `Your registration: ${nazivEventa}`;
  const uvod = hr
    ? `Primili smo vašu prijavu za event ${nazivEventa}. Preko ove poveznice potvrđujete e-mail i možete promijeniti prijavu:`
    : `We have received your registration for ${nazivEventa}. Use this link to confirm your email and change your registration:`;
  const kraj = hr
    ? 'Ako se niste prijavili, zanemarite ovaj e-mail.'
    : 'If you did not register, you can ignore this email.';
  return {
    subject,
    text: `${uvod}\n\n${poveznica}\n\n${kraj}`,
    html: `<p>${esc(uvod)}</p><p><a href="${esc(poveznica)}">${esc(poveznica)}</a></p><p style="color:#666">${esc(kraj)}</p>`,
  };
}

// Pozivnica agenciji ili klijentu za pregled gostiju i odgovora (pristupi, migracija 002).
export function mailPristup(sto: string, poveznica: string) {
  const subject = `Pristup pregledu: ${sto}`;
  const uvod = `Dobili ste pristup pregledu gostiju i odgovora za: ${sto}. Prijavite se ovom adresom e-pošte, na stranici prijave odaberite slanje poveznice za prijavu:`;
  return {
    subject,
    text: `${uvod}\n\n${poveznica}`,
    html: `<p>${esc(uvod)}</p><p><a href="${esc(poveznica)}">${esc(poveznica)}</a></p>`,
  };
}
