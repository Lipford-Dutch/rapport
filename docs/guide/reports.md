# Reports

**Reports**, in the sidebar, answers the questions a small team asks at the
end of the week: how much is in the pipeline, what is it likely to bring in,
what did we win and lose, why did we lose, and who has been busy. Every
member can open it. Archived deals are left out, as they are from every list.

## Choosing what to look at

- **Pipeline**: with more than one pipeline, tabs at the top pick which one.
  The main pipeline is shown first.
- **Period**: **Last 30 days**, **Last 90 days** (the default),
  **Last 12 months** or **All time**. The period counts deals by the day they
  were won or lost, and activities by the day they happened. The open
  pipeline is always today's.

The address keeps both (`/reports?pipeline=default&range=12m`), so a
bookmark opens the same report.

## The summary

| Figure | What it counts |
|---|---|
| Open pipeline | The value of every open deal in the pipeline, and how many there are. |
| Weighted forecast | Each open stage's value times its **probability**. A stage without a probability counts at 100%, and the tile names it. |
| Won | The value and number of deals won in the period. |
| Win rate | Deals won as a share of deals won or lost in the period. |

## Stage probabilities

A stage's probability is the chance, from 0 to 100%, that a deal sitting in
it is won. Owners set them on the **Packs** page: under each pipeline, open
**Stage probabilities**, type a number for each stage, and press **Save
probabilities**. Leave a stage blank to count it at 100%. A pack can also
set them (see [the pack format](../PACKS.md)); reinstalling a pack that does
not set them keeps yours.

## The sections

- **Open pipeline by stage**: each open stage with its deals, value, share of
  the pipeline's value as a bar, and its probability.
- **Won and lost by month**: for every month of the period, the deals won and
  lost, with their value. All time shows the latest 24 months; the summary
  still counts every month.
- **Why deals were lost**: the lost reasons, most common first, with the
  value lost to each. Reasons that differ only in capitals count as one.
- **Activity by member**: calls, notes, meetings and messages each member
  logged in the period, on any record. Stage moves and other entries rapport
  writes itself are not counted.
