// POST /functions/v1/tender-feed   header: x-cron-secret: <CRON_SECRET>   body: { days?: number }
// Imports recently published tenders from National Treasury's eTenders open data (OCDS) into tender_listings.
// Run it on a schedule (see README). Field names follow OCDS; eTenders-specific extensions are read defensively,
// so check the first import in the table editor and adjust `mapRelease` if a field comes through empty.
import { handle, json, serviceClient, HttpError } from '../_shared/http.ts';

const API = Deno.env.get('ETENDERS_OCDS_API') ?? 'https://ocds-api.etenders.gov.za/api/OCDSReleases';
const PROVINCES = ['Eastern Cape', 'Free State', 'Gauteng', 'KwaZulu-Natal', 'Limpopo', 'Mpumalanga', 'North West', 'Northern Cape', 'Western Cape'];

// deno-lint-ignore no-explicit-any
type Any = any;

function findProvince(...vals: unknown[]): string {
  const text = vals.filter(Boolean).map(v => typeof v === 'string' ? v : JSON.stringify(v)).join(' ').toLowerCase();
  return PROVINCES.find(p => text.includes(p.toLowerCase()) || (p === 'KwaZulu-Natal' && text.includes('kwazulu'))) ?? '';
}

export function mapRelease(r: Any) {
  const t = r?.tender ?? {};
  const buyer = r?.buyer?.name ?? (r?.parties ?? []).find((p: Any) => (p.roles ?? []).includes('buyer'))?.name ?? '';
  const buyerParty = (r?.parties ?? []).find((p: Any) => (p.roles ?? []).includes('buyer'));
  const brief = t.briefingSession ?? {};
  return {
    ocid: String(r.ocid ?? ''),
    ref: String(t.id ?? ''),
    title: String(t.title || t.description || 'Untitled tender').slice(0, 500),
    buyer: String(buyer).slice(0, 300),
    province: t.province || findProvince(t.deliveryLocation, t.deliveryAddress, buyerParty?.address?.region),
    category: String(t.category ?? t.mainProcurementCategory ?? '').slice(0, 120),
    closes_at: t.tenderPeriod?.endDate ?? null,
    briefing_at: brief.date ?? null,
    briefing_compulsory: brief.compulsory === true || brief.isCompulsory === true,
    source: 'etenders',
    url: 'https://www.etenders.gov.za',
    published_at: r.date ?? new Date().toISOString(),
    status: String(t.status ?? ''),
  };
}

Deno.serve(handle(async (req) => {
  const secret = Deno.env.get('CRON_SECRET');
  if (!secret || req.headers.get('x-cron-secret') !== secret) throw new HttpError(401, 'Not allowed.');
  const body = await req.json().catch(() => ({}));
  const days = Math.min(14, Math.max(1, Number(body.days) || 2));
  const to = new Date(), from = new Date(Date.now() - days * 864e5);
  const ymd = (d: Date) => d.toISOString().slice(0, 10);
  const sb = serviceClient();
  let page = 1, imported = 0, seen = 0;
  while (page <= 20) {
    const url = `${API}?PageNumber=${page}&PageSize=100&dateFrom=${ymd(from)}&dateTo=${ymd(to)}`;
    const res = await fetch(url, { headers: { accept: 'application/json' } });
    if (!res.ok) throw new HttpError(502, `eTenders API returned ${res.status}`);
    const data = await res.json() as Any;
    const releases: Any[] = data?.releases ?? [];
    if (!releases.length) break;
    seen += releases.length;
    const rows = releases.map(mapRelease).filter(x => x.ocid && (!x.status || x.status === 'active') && (!x.closes_at || new Date(x.closes_at) > new Date()))
      .map(({ status: _s, ...row }) => row);
    if (rows.length) {
      const { error } = await sb.from('tender_listings').upsert(rows, { onConflict: 'ocid' });
      if (error) throw new HttpError(500, error.message);
      imported += rows.length;
    }
    if (releases.length < 100 || !data?.links?.next) break;
    page++;
  }
  return json({ seen, imported, from: ymd(from), to: ymd(to) });
}));
