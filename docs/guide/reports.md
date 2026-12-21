# Reports

**Reports**, in the sidebar, answers the questions a small team asks at the
end of the week: how much is in the pipeline, what is it likely to bring in,
what did we win and lose, why did we lose, and who has been busy. Every
member can open it. Archived deals are left out, as they are from every list.
Amounts are written in the workspace currency
([General settings](../reference/settings.md#in-the-app)).

## Choosing what to look at

- **Pipeline**: with more than one pipeline, the **Pipeline** select in the
  heading picks which one. The main pipeline is shown first.
- **Period**: **Last 30 days**, **Last 90 days** (the default),
  **Last 12 months** or **All time**. The period counts deals by the day they
  were won or lost, and activities by the day they happened. The open
  pipeline is always today's.

- **Deals of**: **Everyone** (the default), **Mine**, or one member. Every
  section, the summary included, then counts only that member's deals, and
  **Activity by member** only what they logged.

The address keeps all three (`/reports?pipeline=default&range=12m&owner=me`),
so a bookmark opens the same report.

## Opening the deals behind a number

Each row of **Open pipeline by stage**, **Forecast by expected close**,
**Won and lost by month** and **Why deals were lost** is a link. It opens the
deals list filtered to exactly the deals that row counts: the pipeline, open,
won or lost, and the stage, the expected close month, the days they were won
or lost, or the lost reason, plus the owner when one is chosen. The list's
count matches the row's. The filters show on the list like any other, so you
can change them or save the list as a view. The deal counts under **Open
pipeline** and **Won** open their lists the same way.

## Downloading a table

Every table has a **CSV** button beside its title. The file holds the rows as
the page shows them, for the same pipeline, period and owner, with amounts in
the workspace currency (for example `4.200,00 €`). For plain numbers to
calculate with, export the deals list instead (see
[Import and export](import-export.md)).

## The summary

| Figure | What it counts |
|---|---|
| Open pipeline | The value of every open deal in the pipeline, and how many there are. |
| Weighted forecast | Each open stage's value times its **probability**. A stage without a probability counts at 100%, and the tile names it. With no probability on any stage there is nothing to weigh, and the tile says so; owners get a link to set them. |
| Won | The value and number of deals won in the period. |
| Win rate | Deals won as a share of deals won or lost in the period. |

## Stage probabilities

A stage's probability is the chance, from 0 to 100%, that a deal sitting in
it is won. Owners set them on the **Pipelines** page (see [Changing a
pipeline's stages](deals.md#changing-a-pipelines-stages)). Leave a stage blank
to count it at 100%. The packs that come with rapport start each stage with a
guess; change it to what you see in practice.

## The sections

- **Open pipeline by stage**: each open stage with its deals, value, share of
  the pipeline's value as a bar, and its probability.
- **Forecast by expected close**: the open deals by the month of their
  **Expected close** date: what is past its date, the next six months, later,
  and what has no date. **Weighted** is each deal's value times its stage's
  probability.
- **Through the stages**: for each stage, the deals that reached it in the
  period, how many have since **moved on** (to a later stage, or won), that
  share as **Conversion**, and the **Average stay** of those that left in the
  period. It reads the history of every deal's moves, so renaming a stage
  changes nothing. The history starts when rapport is updated to keep it:
  a deal older than that starts at the stage it was then in.
- **Won and lost by month**: for every month of the period, the deals won and
  lost, with their value. All time shows the latest 24 months; the summary
  still counts every month.
- **Why deals were lost**: the lost reasons, most common first, with the
  value lost to each. Reasons that differ only in capitals count as one. Each
  bar is measured against the most common reason.
- **Activity by member**: calls, notes, meetings and messages each member
  logged in the period, on any record. Stage moves and other entries rapport
  writes itself are not counted.
