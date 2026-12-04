# Sources for the auto-dealer pack

This pack was built from published sources, not from a dealership, and no
dealership has used it yet. Every source below was fetched and read on
**2026-12-03**. Most of the dealership sources are written by companies that sell
training, lead services or CRM software, so they have a reason to recommend more
process and more follow-up; read them with that in mind. The legal sources are
rule text, quoted for what the fields record, not legal advice.

Each entry says what the pack took from the source and what the source could not
confirm. "Re-read" means `docs/RESEARCH.md` cited it before this pass; "New"
means this pass added it.

## Sales process and pipeline (RESEARCH §4)

### 1. Proactive Training Solutions: "Sell More Cars: Alan Ram's Funnel-Stage Coaching Framework" (re-read)
- Link: <https://proactivetrainingsolutions.com/sell-more-cars-alan-rams-funnel-stage-coaching-framework/>
- Published 2026-10-18 (page metadata). A sales-training company.
- Taken: its ten-stage funnel, "lead received, contact attempted, conversation
  established, appointment set, appointment shown, vehicle selected, deal
  structured, sale completed, delivery completed, follow-up completed". The first
  five stages of the pipeline use these names. Also taken: a contact attempt that
  gets no reply is not a finished stage, and delivery is a step with its own
  standard (walkthrough, first service booked).
- Could not confirm: its statistics (J.D. Power, Strolid, Cox Automotive) are
  quoted second-hand; none of those reports was read.

### 2. Pinnacle Sales and Mail: "What a Sales BDC Training Curriculum Should Cover" (re-read)
- Link: <https://pinnaclesalesandmail.com/bdc-training/bdc-training-curriculum/>
- Published 2026-10-01, reviewed 2026-11-19 (on the page). A dealership
  marketing and training company.
- Taken: the order of the phone side of a sale (first response, discovery,
  appointment ask with two offered times, confirmation and re-booking a missed
  appointment, outbound follow-up on unsold traffic, CRM notes and handoff). This
  shaped the first-response, confirmation and missed-appointment templates.
- Could not confirm: it gives no pipeline stage list of its own.

### 3. LeadLocate: "What Is the Road to Sale?" (re-read)
- Link: <https://leadlocate.com/sales-leads/what-is-the-road-to-sale>
- No publication date on the page. A lead-generation and CRM vendor.
- Taken: the floor sequence "meet and greet, needs assessment, vehicle
  selection, walkaround, demo drive, trade appraisal, write up, negotiation,
  finance office, delivery, follow up", that stores run eight to twelve steps,
  that internet leads do the first three steps by phone and text, and that the
  appraisal comes before the write-up. Stages 6 to 10 of the pipeline come from
  this list.
- Correction: `docs/RESEARCH.md` summarised the floor steps as
  "desk/negotiation → F&I → delivery". The source has write-up, then
  negotiation, then the finance office, as separate steps.

### 4. VendorMotive: "How a Car Deal Works" (re-read: could not be read)
- Link: <https://www.vendormotive.com/insights/how-a-car-deal-works>
- The site answered HTTP 429 (too many requests) to both fetch attempts. Nothing
  was taken from it, and nothing in the pack depends on it.

## Lead and deal fields (RESEARCH §5)

### 5. ADF 1.0 specification, "Auto-lead Data Format: An Industry Standard Data Format for the Export and Import of Automotive Customer Leads using XML" (re-read)
- Link: <https://adfxml.info/adf_spec.pdf>
- Version 1.0, final document dated 2000-05-03 (revision history in the PDF).
- Taken: the field vocabulary. Vehicle `interest` (buy, lease, sell, trade-in,
  test-drive), vehicle `status` (new, used), `year`, `make`, `model`, `trim`,
  `vin`, `stock`, `price`, `odometer`, `condition` (excellent, good, fair, poor,
  unknown); `finance` with `method` (cash, finance, lease) and amounts by type
  (down payment, monthly, total); customer `timeframe` (description, earliest
  date, latest date) and `comments`; contact `phone` `time` (morning, afternoon,
  evening, no preference) and `preferredcontact`; the `provider` block that names
  where a lead came from. The deal fields `interest`, `vehicle_*`,
  `stock_number`, `vin`, `listed_price`, `trade_*`, `budget`, `budget_basis`,
  `timeframe`, `lead_provider` and the contact field `best_time_to_reach` follow
  these names.
- Correction: `docs/RESEARCH.md` gave "New, Used, Certified" as ADF vehicle
  status values. ADF 1.0 has only new and used. The pack still offers
  "Certified pre-owned" because the sales sources use it, but it is not an ADF
  value.
- Could not confirm: whether lead providers still send ADF 1.0 unchanged today
  (see source 7).

### 6. DealerTeam: "Inbound Auto-lead Data Format (ADF)" (re-read: could not be read)
- Link: <https://success.dealerteam.com/s/article/Inbound-Auto-lead-Data-Format-ADF>
- The page is drawn by JavaScript; the fetch returned only a loading shell.
  Nothing was taken from it.

### 7. Kelley Blue Book LeadDriver: "ADF Specifications" (new to this list; cited in RESEARCH §6)
- Link: <https://ldti.syndication.kbb.com/reference/adf_s.html>
- No date on the page. A lead provider's integration page.
- Taken: ADF 1.0 is the version a current lead provider points dealers to, and
  "the specification is not clear and even contradicts itself" in places, which
  is why the pack's fields are plain text and selects rather than an attempt to
  model every ADF attribute.

## Follow-up schedules (RESEARCH §7)

### 8. Pinnacle Sales and Mail: "Complete Roadmap to Starting a BDC from Scratch" (re-read)
- Link: <https://pinnaclesalesandmail.com/complete-roadmap-to-starting-bdc-from-scratch/>
- Published 2025-11-06 (page metadata).
- Taken: the under-five-minutes first-response benchmark; a multi-touch
  cadence by call, text and email; appointment confirmation "immediate,
  day-before, day-of"; CRM statuses "Attempted Contact", "Contact Made",
  "Appointment Set", "No-Show" (hence the `appointment_status` values and the
  appointment-reminder template); following up unsold showroom traffic.
- Correction: `docs/RESEARCH.md` cited this page for "Days 0–2: immediate
  multi-channel". The page says to respond in under five minutes across
  channels but gives no day-by-day schedule.

### 9. BDC.AI: "From Cold to Sold: The AI Follow-Up Sequence That Converts Long-Tail Dealer Leads" (re-read)
- Link: <https://www.bdc.ai/research/ai-dealer-follow-up-sequence-2026>
- Published 2026-05-31. Sells an automated BDC service.
- Taken: a touch schedule on days 0, 0 (two to four hours later), 2, 3, 5, 7,
  10, 14 and 21, then monthly; "8 to 12 touchpoints over a 14 to 21-day active
  period" before a lower-frequency nurture to day 90; every touch needs a reason
  beyond "checking in". The unsold templates for days 1, 2, 3, 7 and 14 follow
  this spacing.
- Could not confirm: its figures cite Fullpath research that was not read.

### 10. LeadLocate: "Automotive Lead Nurturing: Winning the Deals Everyone Else Abandons" (re-read)
- Link: <https://leadlocate.com/sales-leads/automotive-lead-nurturing>
- No publication date on the page.
- Taken: days 0 to 7, six or more attempts; days 8 to 14, two touches; days 15
  to 30, weekly; days 31 to 90, every two weeks; monthly after that "until they
  buy, opt out, or confirm they purchased elsewhere"; aged-lead messages should
  be shorter and calmer and carry new information rather than pressure; every
  text needs prior consent and instant opt-out handling. This set the tone of
  the day-30, day-60 and day-90 templates and the "Stopped" and "Paused"
  follow-up steps.
- Could not confirm: "industry research" on buying timelines is not named.

### 11. Customer Traac: "The 90-Day Buyer: Why Your Follow-Up Cadence Is Probably Too Short" (re-read)
- Link: <https://customertraac.com/blog/the-90-day-buyer-follow-up-cadence>
- Published 2026-04-14 (page metadata). Sells an outsourced BDC.
- Taken: that a 90-day window is a reasonable target and that most stores stop
  around day 14.
- Could not confirm: it gives no touch schedule and cites no data for "a large
  share of internet buyers take more than 30 days".

### 12. CDG News (DealershipGuy): "The 'Day 4 Cliff': Dealers are losing sales by ending lead follow-up too soon — study" (re-read)
- Link: <https://news.dealershipguy.com/p/the-day-4-cliff-dealers-are-losing-sales-by-ending-lead-follow-up-too-soon-study-2025-08-25>
- Published 2025-08-25. Reports a Foureyes study of more than eight million
  opportunities in the first half of 2025.
- Taken: 73.3% of sales happened in days 0 to 3 and 26.7% after; close rates of
  12.4% (days 0 to 3), 2.3% (4 to 7), 1.4% (8 to 14) and 1.0% (15 to 30). This
  supports front-loading the unsold schedule.
- Correction: `docs/RESEARCH.md` cited this article for a 90-day nurture. The
  study only covers the first 30 days and says nothing about days 31 to 90.

### 13. Dealer1 Solutions: "Post-Sale Follow-Up Checklist That Actually Works: A 90-Day Roadmap for Customer Retention" (re-read)
- Link: <https://www.dealer1solutions.com/blog/post-sale-follow-up-checklist-that-actually-works-a-90-day-roadmap-for-customer->
- Published 2026-04-16 (page metadata). Sells dealership software.
- Taken: day 1 thank-you text within four hours (with "Reply STOP to opt out")
  and email; days 3 to 5 a call from a person; day 7 a three-question survey;
  day 30 first-service scheduling; day 60 a relationship call, "not a sales
  call"; day 90 handing over to the service reminder cadence. The six sold
  templates follow this.
- Correction: `docs/RESEARCH.md` listed days 1, 7, 30 and 90 only. The source
  also has the days 3 to 5 call and the day 60 call.

## Consent and customer data (RESEARCH §8)

### 14. 16 CFR Part 314, Standards for Safeguarding Customer Information (the FTC Safeguards Rule), eCFR (new)
- Link (the eCFR API request that was read; text up to date as of 2026-12-02):
  <https://www.ecfr.gov/api/versioner/v1/full/2026-12-02/title-16.xml?part=314>
- Taken: §314.2(h)(2)(ii) gives as an example of a financial institution "an
  automobile dealership that, as a usual part of its business, leases
  automobiles on a nonoperating basis for longer than 90 days"; §314.2(o)
  counts as customer financial information what a consumer puts on a loan
  application, and even "the fact that an individual is or has been one of your
  customers"; §314.4(c)(3) requires encrypting customer information at rest and
  in transit. This is why the pack holds a financing status and never an
  application, a Social Security number, an ID number or bank details, and why
  the README asks whoever hosts it to protect the whole install.
- Could not confirm: the FTC's own dealer FAQ and plain-language guide that
  `docs/RESEARCH.md` cites. ftc.gov answered 404 to every automated request,
  including its home page, so whether those pages still exist was not checked.

### 15. 47 CFR §64.1200, Delivery restrictions (the FCC's TCPA rules), eCFR (new)
- Link (the eCFR API request that was read; text current as of 2026-12-02):
  <https://www.ecfr.gov/api/versioner/v1/full/2026-12-02/title-47.xml?part=64&section=64.1200>
- Taken: the definition of prior express written consent (a signed written
  agreement naming the seller and the number); a consumer may revoke consent by
  replying "stop", "quit", "end", "revoke", "opt out", "cancel" or
  "unsubscribe"; revocations must be honoured "within a reasonable time not to
  exceed ten business days". Hence separate call and text consent fields, each
  with a date and a source, and "Reply STOP to opt out." on every text template.
- Could not confirm: the FCC's consumer and caller guidance pages
  (fcc.gov answered 403 to automated requests).

### 16. FCC: "One-to-One Consent Rule for TCPA Prior Express Written Consent: Frequently Asked Questions" (re-read)
- Link: <https://docs.fcc.gov/public/attachments/DOC-408396A1.txt>
- Taken: the FAQ says the one-to-one rule "takes effect on January 27, 2025",
  so a consent given on a comparison site covers one seller at a time. This is
  why the consent source field matters.
- Could not confirm: whether the rule took effect as written; no later FCC
  notice or court decision was read.

### 17. FCC 26-67, Report and Order on revoking consent (re-read)
- Link: <https://docs.fcc.gov/public/attachments/FCC-26-67A1.txt>
- Adopted 2026-09-30, released 2026-10-01.
- Taken: callers may designate an exclusive means to revoke consent, and a
  revocation may be read as applying only to the category of message it
  answered.
- Correction: `docs/RESEARCH.md` gave the effective date as 25 November 2026.
  The order says the amendments "become effective 30 days after Federal Register
  publication" and that a Public Notice will give the date; the publication
  date was not checked.
