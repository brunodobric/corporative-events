// Ulazna točka Workera: stranice obrađuje Astro. Kad zatrebaju podsjetnici e-poštom ili čišćenje
// starih podataka, ovdje se dodaje `scheduled` i cron okidač u wrangler.jsonc.
import { handle } from '@astrojs/cloudflare/handler';

export default {
  fetch: handle,
};
