-- Shared sample data. Every row is fictional and flagged is_sample = true.
-- Real tender listings arrive through the tender-feed Edge Function.

insert into public.tender_listings (ref, title, buyer, province, category, closes_at, briefing_at, briefing_compulsory, source, url, is_sample) values
 ('TEM/118/2026','Cleaning services for four primary schools, Tembisa','Sample District Education Office (fictional)','Gauteng','Cleaning & hygiene', now()+interval '20 days', null, false,'gauteng','https://etenders.gauteng.gov.za/', true),
 ('PPE/31/2026','Supply and delivery of PPE and staff uniforms','Sample Provincial Health Depot (fictional)','Limpopo','Supply & delivery', now()+interval '6 days', null, false,'etenders','https://www.etenders.gov.za', true),
 ('CAT/07/2026','Catering for youth skills workshops, 6 months','Sample Skills Agency (fictional)','Gauteng','Catering', now()+interval '10 days', null, false,'gpw','https://www.gpwonline.co.za', true),
 ('GAR/15/2026','Garden and grounds maintenance, regional office, Pretoria','Sample Public Works Office (fictional)','Gauteng','Landscaping', now()+interval '24 days', now()+interval '11 days', true,'etenders','https://www.etenders.gov.za', true),
 ('KZN/22/2026','Office cleaning, regional office, Durban','Sample Coastal Water Board (fictional)','KwaZulu-Natal','Cleaning & hygiene', now()+interval '48 days', now()+interval '12 days', true,'etenders','https://www.etenders.gov.za', true);

insert into public.funding_options (name, provider, kind, amount, eligibility, documents, why_fit, to_confirm, stages, deadline, last_checked) values
 ('Contract finance for public tenders','Thrive Contract Finance (sample provider)','contract_finance','R50 000 to R2 million',
  array['Signed contract or purchase order from a public body','Trading for 12 months or more','Valid tax compliance status'],
  array['csd','tcs','cipc','bank','Award letter or signed contract'],
  'Pays wages and materials against a signed contract, which matches a gap caused by waiting for the first payment.',
  array['You can only apply once the contract is awarded','Fees, and whether repayment is taken from the buyer''s payments'],
  array['awarded','delivering'], null, current_date - 8),
 ('Working capital facility','Bokamoso Business Finance (sample provider)','working_capital','R100 000 to R1 million',
  array['Trading for 24 months or more','Annual turnover above R500 000'], array['cipc','tcs','bank','Annual financial statements'],
  'A revolving facility can cover several months of costs and can be arranged before the award.',
  array['Your turnover and trading history meet the minimum','Interest rate and security'], array['bidding','awarded','delivering'], null, current_date - 16),
 ('Women enterprise equipment grant','WomenRise Fund (sample provider)','grant','Up to R150 000',
  array['At least 51% women-owned','Annual turnover under R5 million'], array['cipc','bbbee','Business plan','Equipment quotes'],
  'Could pay for once-off equipment and PPE, which lowers your first-month cash need. Grants like this usually don''t pay wages.',
  array['Whether your equipment is an eligible cost','Turnaround time'], array['bidding','awarded','delivering'], current_date + 48, current_date - 10);

insert into public.mentors (name, specialties, availability, languages, years, bio) values
 ('Ayanda Mokoena', array['Procurement','Compliance'], 'This week', 'English, isiZulu', 14, 'Former municipal supply chain practitioner. Helps first-time bidders read tender documents and avoid disqualification.'),
 ('Priya Naidoo', array['Pricing','Finance'], 'Next week', 'English', 11, 'Accountant who works with service businesses on pricing, cash flow and funding applications.'),
 ('Lindiwe Sithole', array['Business growth','Procurement'], 'Evenings', 'English, isiXhosa', 9, 'Runs a facilities company that grew through public contracts and joint ventures.'),
 ('Karabo Molefe', array['Compliance'], 'This week', 'English, Sesotho, Setswana', 7, 'Labour and compliance adviser: COIDA, UIF and site health and safety plans.'),
 ('Elsa van Wyk', array['Finance','Business growth'], 'Next week', 'English, Afrikaans', 18, 'Former small-business banker. Helps owners prepare for working capital and contract finance.');

insert into public.directory (name, sector, province, services, offers, seeking, women_owned_pct, is_sample) values
 ('Lerato Hygiene Supplies','Supplier','Gauteng', array['Cleaning chemicals','Paper and soap','Bulk delivery'], 'Bulk cleaning chemicals and hygiene consumables with 30-day accounts.', 'Cleaning companies with public contracts that need monthly supply.', 100, true),
 ('Ndlovu Pest Solutions','Subcontractor','Gauteng', array['Pest control','Deep cleaning'], 'Registered pest control operators with quarterly site visits.', 'Subcontract work on clinic and school cleaning contracts.', 60, true),
 ('Zanele Uniforms & PPE','Supplier','Gauteng', array['Uniforms','PPE'], 'Branded uniforms and PPE packs with a 10-day turnaround.', 'Small contractors who need staff kits.', 100, true),
 ('Amahle Facilities','Joint venture partner','KwaZulu-Natal', array['Facilities management','Cleaning'], 'Facilities company with public sector experience.', 'Gauteng JV partners for multi-site cleaning tenders.', 51, true);

insert into public.posts (author, author_name, topic, title, body, is_sample) values
 (null,'Nomsa K. (sample)','First Bid','What does “compulsory briefing” mean if I can’t make it?','The briefing is on a weekday morning and I have a site to run. Can someone else go for my company?', true),
 (null,'Refilwe D. (sample)','Pricing','Do you put contingency in your price or keep it separate?','First municipal bid. I keep seeing 5 to 10% contingency. Is that normal for cleaning?', true),
 (null,'Busi N. (sample)','Funding','Waiting 60+ days for my first payment','Wages are due every month but my first payment took 70 days last time. How did you bridge it?', true),
 (null,'Atleha Mosali team (sample)','Workshops','Online workshop: filling in SBD 6.1','One hour, plain English, with time for questions.', true);
