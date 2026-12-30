# Research notes

Gathered 2026-11-28 by a web-research model working from a written brief, then
spot-checked against primary sources. Treat anything not listed under
"Checked independently" as a lead with a source link, not as established fact:
follow the link before relying on it. Prices, limits and version numbers go stale.

## Checked independently

- Rails 8.1.4.1 is the current release, published 2026-11-04 (GitHub and RubyGems).
- The `mcp` gem is at 1.12.0, from `modelcontextprotocol/ruby-sdk`, released 2026-11-28 (GitHub and RubyGems).
- Fat Free CRM is maintained: release v0.28.0 on 2026-04-19, repository pushed 2026-11-19, gem 0.28.0 on RubyGems.
- Twenty and Krayin are active with November 2026 releases (GitHub API).

## Not checked

- Every licence in section 1: GitHub's API reported no detected licence for these repositories, so read each licence file.
- HubSpot and Salesforce prices and limits.
- Section 3 and section 6 beyond the ADF specification itself. Sections 4, 5 and 7 were re-read against their sources on 2026-12-03 for M6; corrections are marked below and the details are in `packs/auto-dealer/SOURCES.md`. The sources are still vendor blogs and sales-training companies, which have something to sell, and nobody who works in a dealership has reviewed the stage list, the fields or the cadences.
- The example XML in section 6. (The ADF 1.0 PDF itself was read on 2026-12-03.)
- The legal summaries in section 8 are a pointer, not legal advice. On 2026-12-03 the rule text (16 CFR Part 314 and 47 CFR §64.1200 on eCFR) and the two FCC documents were read; the FTC and FCC web pages refused automated fetches and were not.
- The Rails details beyond the version number: `create_virtual_table`, the authentication generator's contents and the Dockerfile notes.

---

## Industry-pack CRM research (2026-11-28)

## 1. Open-source CRMs

**Twenty** — Mostly AGPLv3, with files marked `@license Enterprise` under a commercial licence and SDK/app packages under MIT ([LICENSE](https://github.com/twentyhq/twenty/blob/main/LICENSE)). Stack: TypeScript, NestJS, React, PostgreSQL, Redis ([README](https://github.com/twentyhq/twenty)). Custom fields/objects via Settings UI or TypeScript apps (`defineObject` / FieldType) ([README](https://github.com/twentyhq/twenty)). Closest to an “industry pack”: installable apps that define objects, fields, views and logic; the Application Exception lets those apps use non-AGPL terms ([LICENSE](https://github.com/twentyhq/twenty/blob/main/LICENSE)). No car-dealership pack found.

**EspoCRM** — AGPLv3 ([download page](https://www.espocrm.com/download/), latest listed EspoCRM 10.1.4, 19 Nov 2026). Stack: PHP 8.3–8.5; MySQL 8+, MariaDB 10.6+, or PostgreSQL 15+ ([download page](https://www.espocrm.com/download/)). Custom fields via Entity Manager (20+ field types) ([Espo blog, 3 Nov 2026](https://www.espocrm.com/blog/highly-customizable-crm/)). Extensions include a free **Real Estate** pack (Properties, Requests) and paid Sales/Advanced packs — feature packs, not a car-dealership industry template ([extensions page](https://www.espocrm.com/extensions/)).

**SuiteCRM** — AGPL v3 ([LICENSE.txt](https://raw.githubusercontent.com/suitecrm/SuiteCRM/develop/LICENSE.txt); GitHub topics list AGPLv3). Stack: PHP (8.1–8.4 on SuiteCRM 8.x), Apache, MySQL/MariaDB ([compatibility matrix](https://docs.suitecrm.com/8.x/admin/compatibility-matrix/); [architecture](https://docs.suitecrm.com/developer/core-framework/architecture/)). Custom fields via Studio or Vardefs / Module Installer packages ([custom fields docs](https://docs.suitecrm.com/developer/core-framework/custom-fields/); [Module Installer](https://docs.suitecrm.com/developer/module-installer)). Packages can ship custom fields and modules; no official automotive industry pack verified.

**Krayin** — MIT ([GitHub licence](https://github.com/krayin/laravel-crm); [LICENSE text](https://github.com/krayin/laravel-crm?tab=MIT-1-ov-file)). Stack: Laravel, Vue, PHP, MySQL ([README](https://github.com/krayin/laravel-crm)). Custom Attributes package: text, number, date, boolean, dropdown, etc. on Leads, Persons, Organizations, Products, Quotes ([docs packages.md](https://github.com/krayin/krayin-docs/blob/master/docs/2.2/architecture/packages.md)). Modular packages; industry-specific packs possible via custom packages ([knowledge base, 11 Feb 2026](https://krayincrm.com/knowledgebase/can-we-extend-krayin-crm-modules/)). No published car-dealership pack verified.

**Monica** — AGPL-3.0 ([monicahq.com](https://www.monicahq.com/en/); [README](https://raw.githubusercontent.com/monicahq/monica/main/README.md)). Stack: PHP/Laravel. Personal CRM (not sales): contact templates with text/date/number/choice fields; templates exportable ([templates feature](https://www.monicahq.com/en/features/templates/)). Explicitly “Nobody here has a pipeline” ([homepage](https://www.monicahq.com/en/)). No industry sales packs.

**Fat Free CRM** — MIT ([MIT-LICENSE](https://raw.githubusercontent.com/fatfreecrm/fat_free_crm/master/MIT-LICENSE); README). Stack: Ruby on Rails; MySQL, PostgreSQL, or SQLite ([product reviews citing repo, Oct 2026](https://www.positioniseverything.net/tools/fat-free-crm/)). Custom fields on core models; plugins can register new field types ([wiki: Creating custom field plugins](https://github.com/fatfreecrm/fat_free_crm/wiki/Creating-Custom-Field-Plugins); [Available Plugins](https://github.com/fatfreecrm/fat_free_crm/wiki/Available-Plugins)). **Still maintained:** gem `0.28.0` released 19 Apr 2026 (Solid Queue, UI overhaul) ([releases](https://github.com/fatfreecrm/fat_free_crm/releases); [rubygems](https://rubygems.org/gems/fat_free_crm/versions)); org activity through Nov 2026 ([org page](https://github.com/fatfreecrm)). No industry template/pack system found.

## 2. HubSpot and Salesforce pricing

**HubSpot free CRM** (Knowledge Base, last updated 19 Nov 2026): new free accounts limited to **1,000 contacts** and **2 users**; free forever with paid upgrades for more capacity/features ([FAQ](https://knowledge.hubspot.com/getting-started/frequently-asked-questions)).

**HubSpot smallest paid team plan:** Product & Services Catalog lists **Starter Core Seats at $20/month per seat** ([catalog](https://legal.hubspot.com/hubspot-product-and-services-catalog)). Sales Hub pricing page (scraped in secondary sources citing HubSpot, Nov 2026) also shows a new-customer Starter offer around **$7/mo/seat billed annually** vs list near **$20/mo/seat** — treat the catalog $20 as the durable list price; promotional figures change ([HubSpot Sales pricing](https://www.hubspot.com/pricing/sales); [spotsaas summary, updated Nov 2026](https://www.spotsaas.com/blog/hubspot-pricing)).

**Salesforce smallest paid team plan:** official Sales Cloud / small-business pricing lists **Starter Suite at $25 per user/month** (monthly or annual) and **Pro Suite at $100 per user/month** (annual) ([Salesforce Sales pricing](https://www.salesforce.com/editions-pricing/sales-cloud/); [small-business pricing](https://www.salesforce.com/small-business/pricing/?bc=OTH)). Page states figures are informational and subject to change.

## 3. Car dealership CRMs

Main commercial products repeatedly named in 2026 dealer-industry comparisons: **VinSolutions (Cox Automotive)**, **DriveCentric**, **Elead / ELEAD (CDK Global)**, **DealerSocket**, plus **Tekion** CRM and occasionally Salesforce Automotive Cloud for large groups ([Kurums, 19 Nov 2026](https://kurums.com/best-automotive-crm-dealerships/); [VendorMotive](https://www.vendormotive.com/insights/best-dealership-crm-software-2026); [DealerInt comparison, 2026](https://www.dealerint.com/blog/automotive-crm-comparison-guide-2026)).

**In common (vendor/industry sources):** internet and phone lead capture and routing; multi-channel outreach (call, SMS, email, often video); appointment setting and confirmation; DMS and inventory integration; follow-up task/automation workflows; sales and often service-to-sales pipelines; desking/F&I-adjacent deal tools (core or add-on); equity mining / past-customer reactivation; multi-rooftop reporting for groups; OEM certification/compliance reporting. Pricing is quote-based, not public list ([same sources](https://kurums.com/best-automotive-crm-dealerships/)).

## 4. Dealership sales process and recommended pipeline

Published “road to sale” / funnel language (dealer-training and CRM-adjacent blogs, bias: trainers sell process discipline):

- BDC/internet: lead received → contact attempted → conversation → **appointment set** → **appointment shown** ([Alan Ram / Proactive Training, 18 Oct 2026](https://proactivetrainingsolutions.com/sell-more-cars-alan-rams-funnel-stage-coaching-framework/); [Pinnacle BDC curriculum, 1 Oct 2026](https://pinnaclesalesandmail.com/bdc-training/bdc-training-curriculum/)).
- Floor: meet and greet → needs assessment → vehicle selection → walkaround → **demo drive** → trade appraisal → **write-up** → negotiation → **finance office** → **delivery** → follow-up (the VendorMotive page refused automated fetches on 2026-12-03 and was not re-read) ([LeadLocate “road to sale”](https://leadlocate.com/sales-leads/what-is-the-road-to-sale); [VendorMotive deal walkthrough, 13 Apr 2026](https://www.vendormotive.com/insights/how-a-car-deal-works)).

**Recommended pipeline stages** (new and used). *Corrected 2026-12-03:* the first
draft counted Sold and Lost as stages, but in rapport won and lost are deal
statuses, and the sources list write-up, negotiation and the finance office as
separate steps (LeadLocate). The ten open stages the auto-dealer pack uses:

1. Lead received  
2. Contact attempted  
3. Conversation  
4. Appointment set  
5. Appointment shown  
6. Demo drive  
7. Write-up  
8. Negotiation  
9. Finance office  
10. Pending delivery — then won (delivered) or lost (unsold, with a reason); the post-sale track is a follow-up schedule, not a stage

Same stage list works for new and used; use a **Vehicle status** field (New / Used / CPO) instead of separate pipelines unless reporting requires a split.

## 5. Recommended custom fields (sales lead / deal)

Grounded in ADF 1.0 categories and dealer CRM mapping ([ADF spec PDF](https://adfxml.info/adf_spec.pdf); [DealerTeam ADF mapping](https://success.dealerteam.com/s/article/Inbound-Auto-lead-Data-Format-ADF)):

| Field | Type | Options / notes |
| --- | --- | --- |
| Vehicle interest | single-select | Buy, Lease, Trade-in, Test drive |
| Vehicle status | single-select | New, Used (ADF 1.0 has only these two; *corrected 2026-12-03*). Certified pre-owned is a sales term, not an ADF value |
| Year of interest | number | |
| Make | text | |
| Model | text | |
| Trim | text | |
| Stock number | text | |
| VIN (desired) | text | |
| Asking / listed price | number | |
| Trade year / make / model | text | or nested trade group |
| Trade VIN | text | |
| Trade odometer | number | |
| Trade comments | text | |
| Lead source / provider | text or single-select | Website, Autotrader, Cars.com, CarGurus, OEM site, Walk-in, Phone-up, Referral, Service drive |
| Salesperson | single-select / user ref | |
| BDC agent | user ref | |
| Preferred contact | single-select | Call, Text, Email |
| Financing interest | single-select | Cash, Finance, Lease, Unsure |
| ~~Credit application status~~ | | *Dropped 2026-12-03:* the pack keeps one financing status (not discussed, cash, outside lender, submitted elsewhere, approved, declined) and never refers to an application held in the CRM (PLAN §3 row 20b) |
| Appointment at | date/time | |
| Timeframe to buy | single-select | Today, This week, This month, 30–90 days, Just researching |
| Comments | text | shopper free text |
| TCPA call consent | single-select | Yes, No, Unknown |
| TCPA SMS consent | single-select | Yes, No, Unknown |
| Consent captured at | date/time | |

## 6. ADF (Auto-lead Data Format) XML

ADF is an open XML format for automotive customer leads (prospect, vehicle, customer, vendor, provider). Spec **ADF Version 1.0**, final document **3 May 2000**, after industry drafts reviewed by Reynolds & Reynolds, Cobalt, Microsoft, Cars.com, Kelley Blue Book and others ([adf_spec.pdf](https://adfxml.info/adf_spec.pdf)). There is no active standards body “maintaining” new ADF versions in the same sense as a living W3C spec; the 1.0 PDF remains the reference, and providers still send 1.0-shaped XML in 2026 ([KBB LeadDriver ADF page](https://ldti.syndication.kbb.com/reference/adf_s.html); [Shiftix, 27 Oct 2026](https://www.shiftixcloud.com/resources/what-is-adf-xml)).

Dealers usually receive ADF as **email body or `.xml` attachment** to a CRM lead inbox; HTTP POST also appears in the ecosystem ([IOI glossary, 19 Oct 2026](https://www.ioisolutions.com/glossary/adf-xml/); [cardog/adf README](https://github.com/cardog-ai/adf)). Spec itself describes appending to email leads so they are human- and machine-readable ([adf_spec.pdf](https://adfxml.info/adf_spec.pdf)).

Minimal example (structure from the spec / common practice):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<?adf version="1.0"?>
<adf>
  <prospect status="new">
    <requestdate>2026-11-28T14:00:00-05:00</requestdate>
    <vehicle interest="buy" status="used">
      <year>2022</year><make>Toyota</make><model>RAV4</model>
    </vehicle>
    <customer>
      <contact>
        <name part="full">Jordan Sample</name>
        <email>jordan@example.com</email>
        <phone type="cellphone">555-0100</phone>
      </contact>
    </customer>
    <vendor><vendorname>Example Motors</vendorname></vendor>
  </prospect>
</adf>
```

**Import realism for an open-source CRM:** Yes. Parsing is ordinary XML; free parsers exist; Action Mailbox (or IMAP polling) can ingest the common email path. Expect provider quirks (spec ambiguities noted by KBB) and map into the custom fields above — no paid service required.

## 7. Follow-up cadences (task templates)

**Unsold lead** (BDC/CRM vendor and training blogs — bias toward more touches):

- Days 0–2: immediate multi-channel (call + text + email), often within minutes of lead ([Pinnacle](https://pinnaclesalesandmail.com/complete-roadmap-to-starting-bdc-from-scratch/) gives the under-five-minute response but no day-by-day schedule; [BDC.AI, 31 May 2026](https://www.bdc.ai/research/ai-dealer-follow-up-sequence-2026) gives touches on days 0, 2, 3, 5, 7, 10, 14 and 21).
- Days 3–14: continued appointment asks; ~8–12 touches over ~14–21 days is a common “active” band ([BDC.AI](https://www.bdc.ai/research/ai-dealer-follow-up-sequence-2026); [LeadLocate nurturing](https://leadlocate.com/sales-leads/automotive-lead-nurturing)).
- Days 15–90: weekly then biweekly value touches (inventory, incentive, trade); vendor sources urge a **90-day** nurture ([Customer Traac, 14 Apr 2026](https://customertraac.com/blog/the-90-day-buyer-follow-up-cadence), which cites no data for it). *Corrected 2026-12-03:* the [Foureyes study reported by DealershipGuy, 25 Aug 2025](https://news.dealershipguy.com/p/the-day-4-cliff-dealers-are-losing-sales-by-ending-lead-follow-up-too-soon-study-2025-08-25) covers only 30 days: 73.3% of sales in days 0–3, close rates falling from 12.4% to 1.0% by days 15–30. It supports front-loading, not 90 days.

**Sold customer, first 90 days** ([Dealer1 Solutions post-sale checklist, 16 Apr 2026](https://www.dealer1solutions.com/blog/post-sale-follow-up-checklist-that-actually-works-a-90-day-roadmap-for-customer-)):

- Day 1: thank-you text and email  
- Days 3–5: a check-in call from a person (*added 2026-12-03*)  
- Day 7: short CSI/NPS survey  
- Day 30: first-service scheduling offer  
- Day 60: relationship call, not a sales call (*added 2026-12-03*)  
- Day 90: loyalty / long-term service relationship handoff  

Stop or pause on explicit opt-out or “bought elsewhere.”

## 8. US rules a dealership CRM must be aware of

**FTC Safeguards Rule.** Dealers that finance, arrange financing, or lease vehicles (leases >90 days; the lease example is in 16 CFR §314.2(h)(2)(ii), read 2026-12-03) are “financial institutions” under the Gramm-Leach-Bliley Act and must maintain a written information security program protecting customer information (risk assessment, access controls, encryption, MFA, training, vendor oversight, incident response, etc.). Official dealer FAQs: [Automobile Dealers and the FTC’s Safeguards Rule FAQs](https://www.ftc.gov/business-guidance/resources/automobile-dealers-ftcs-safeguards-rule-frequently-asked-questions) (FTC staff, published 16 Jun 2025); general explainer [FTC Safeguards Rule: What Your Business Needs to Know](https://www.ftc.gov/business-guidance/resources/ftc-safeguards-rule-what-your-business-needs-know). A self-hosted CRM holding SSNs, credit apps, and IDs is in scope for those safeguards and for service-provider oversight when hosted for the dealer.

**TCPA consent for calls and texts.** Under the Telephone Consumer Protection Act and FCC rules, autodialed or prerecorded/artificial-voice calls and autodialed texts to wireless numbers generally need prior consent; **telemarketing** autodialed/prerecorded calls and robotexts need **prior express written consent** that identifies the seller, authorizes automated marketing, and names the number ([FCC robocalls rules for callers](https://www.fcc.gov/robocalls-rules-callers); [Stop Unwanted Robocalls and Texts](https://www.fcc.gov/consumers/guides/stop-unwanted-robocalls-and-texts); 47 CFR §64.1200). One-to-one consent limits (one seller per written consent for marketing robocalls/texts) took effect 27 Jan 2025 ([FCC FAQ DOC-408396](https://docs.fcc.gov/public/attachments/DOC-408396A1.txt)). A dealership CRM should store consent status, channel, timestamp, and honor opt-outs promptly: 47 CFR §64.1200(a)(10)–(11) lists "stop", "quit", "end", "revoke", "opt out", "cancel" and "unsubscribe" and requires honouring a revocation within ten business days. [FCC 26-67](https://docs.fcc.gov/public/attachments/FCC-26-67A1.txt) (adopted 30 Sep 2026) revises the revocation rules; *corrected 2026-12-03:* it takes effect 30 days after Federal Register publication, not on a fixed 25 Nov 2026 date, and the publication date was not checked.

## 9. Rails specifics

- **Current stable line:** Rails **8.1.0** released **22 Oct 2025**; latest security patch noted **8.1.4.1** on **3 Nov 2026** ([guides CHANGELOG 8-1-stable](https://github.com/rails/rails/blob/8-1-stable/guides/CHANGELOG.md); [This Week in Rails, 6 Nov 2026](https://rubyonrails.org/2026/11/6/this-week-in-rails)). Rails **8.0.0** shipped **7 Nov 2024** ([Rails blog](https://rubyonrails.org/2024/11/7/rails-8-no-paas-required)). Prefer 8.1.x for a new project (8.0 security support ends ~7 Nov 2026 per community upgrade guides citing Rails maintenance).
- **Authentication generator:** `bin/rails generate authentication` creates session-based login with `User`/`Session` models, sessions and passwords controllers, password-reset mailer, and views — starting point, not full signup/OAuth ([8.0 release notes](https://guides.rubyonrails.org/8_0_release_notes.html); [Rails blog 7 Nov 2024](https://rubyonrails.org/2024/11/7/rails-8-no-paas-required)).
- **SQLite in production with Solid\*:** Official 8.0 notes: Solid Queue, Solid Cache, and Solid Cable use the relational DB (including SQLite) so Redis is optional for jobs, cache, and Action Cable pub/sub; Solid Queue “also works with SQLite” ([8.0 release notes](https://guides.rubyonrails.org/8_0_release_notes.html)). Rails 8 blog positions SQLite as production-capable with WAL/IMMEDIATE defaults ([Rails 8 announcement](https://rubyonrails.org/2024/11/7/rails-8-no-paas-required)).
- **SQLite FTS5 from Rails:** Use `create_virtual_table :name, :fts5, ["col1", "col2"]` in a migration (Rails 8+), then `MATCH` / `bm25` queries via Active Record ([Telos Labs, 14 Oct 2024](https://www.teloslabs.co/post/full-text-search-with-rails-and-sqlite/); SQLite FTS5 docs [sqlite.org/fts5.html](https://www.sqlite.org/fts5.html)).
- **Official Ruby MCP SDK:** gem **`mcp`**, repo [modelcontextprotocol/ruby-sdk](https://github.com/modelcontextprotocol/ruby-sdk); reached 1.0 (27 Jul 2026) ([MCP blog](https://blog.modelcontextprotocol.io/posts/ruby-sdk-1-0/)); actively maintained (v1.12.0 released 28 Nov 2026) ([releases](https://github.com/modelcontextprotocol/ruby-sdk/releases)).
- **Dockerfile without Kamal:** Generated Dockerfile comments say use with Kamal **or** `docker build -t app .` then `docker run -d -p 80:80 -e RAILS_MASTER_KEY=... --name app app`; default CMD is Thruster + Puma (`./bin/thrust ./bin/rails server`) ([Dockerfile.tt](https://github.com/rails/rails/blob/main/railties/lib/rails/generators/rails/app/templates/Dockerfile.tt); [Docker Docs Rails guide](https://docs.docker.com/guides/ruby/containerize/)).

## What this means for the plan

- Industry packs as plain files are a real gap: Twenty apps and SuiteCRM/Espo packages are closest analogues; none ship a car-dealership pack you can copy.
- Price wedge vs HubSpot Starter (~$20/seat) and Salesforce Starter ($25/user) is clear for multi-user self-host; HubSpot free (2 users / 1k contacts) is the comparison for tiny teams.
- First pack should encode the ten-stage pipeline, ADF-aligned custom fields, unsold 90-day and sold 90-day task templates, and TCPA consent fields — sourced from training/vendor docs above, not tribal knowledge.
- ADF email import is a realistic v1 differentiator and needs no paid API.
- Prefer Rails **8.1.x**, built-in authentication generator, SQLite + Solid Queue/Cache/Cable, FTS5 for contact search, and the official `mcp` gem.
- Ship a production Dockerfile runnable with plain `docker build`/`docker run` (Thruster), with Kamal optional.
- Treat FTC Safeguards expectations (encryption, access control, auditability) as product requirements when the CRM holds financing/PII data.
- Fat Free CRM proves a maintained Rails CRM exists under MIT, but lacks the pack model — validating a greenfield “core + packs” product rather than forking it.

## The install guide: not verified, not covered

Moved here from `docs/DEPLOY.md` on 2026-12-30.

### Not verified

The maintainers ran every command in `docs/DEPLOY.md` on Linux with Docker Engine,
with Caddy (`tls internal`) standing in for the HTTPS front. These parts were
not run:

- the Cloudflare dashboard steps and a real tunnel (§4);
- whether the tunnel passes the original `Host` header through to the app
  unchanged (if it does not, `RAPPORT_HOSTS` refuses the request with 403;
  set the public hostname's "HTTP Host Header" option to your hostname);
- the nginx configuration (§6);
- Docker Desktop on macOS and Windows.

### Not covered

- Kamal, Kubernetes and other orchestrators.
- Off-site or scheduled backups inside the app, and encrypted backup files:
  use cron and your own storage as in §8.
- Postgres or any database other than SQLite.
- Publishing the image to a registry; build it from the clone as in §2.
