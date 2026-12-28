# Design notes

<img src="ledgerlens.svg" width="230" alt="LedgerLens">

The question on the review desk is whether two charges cover the same work. A reviewer can read the recorded times, inspect the potential duplicate and see how a decision would affect the invoice without switching pages.

[Desktop review](review-desk.png) · [Phone layout](review-phone.png) · [Billing history](billing-history.png) · [Imports](imports.png) · [Model lab](model-lab.png) · [Sample invoice](invoice-example.pdf)

## Review a charge

The [time-entry workflow in Clio](https://help.clio.com/hc/en-us/articles/9289741706779-Time-Entries) informed the choice of details beside each charge. The matter, timekeeper, duration and amount stay close together. The entry opens a record of its captured rate, local start and end times and recording ID.

[Mercury’s transaction view](https://mercury.com/blog/new-transactions) informed the side-by-side arrangement. The review stays next to the ledger on large screens. Identical bars show why two entries matched. The striped bar and radio button identify the proposed exclusion, and both amounts appear together before confirmation. In the sample, removing a single $45 charge takes the draft from $135 to $90.

On a phone, the time range sits under each description and the amount stays right-aligned. A link above the entries jumps to the pending decision. The history follows the decision so that the reviewer can reach the controls first.

## Type and color

The [original mark](../app/assets/images/mark.svg) combines two L shapes with a turned page. The [outlined logo](ledgerlens.svg) works without installed fonts. Newsreader sets the wordmark and matter names. Inter sets controls and tabular figures. The pairing draws on [Harvey’s approach to legal software design](https://www.harvey.ai/blog/how-we-approach-design-at-harvey). A quieter sidebar and thin dividers take cues from [Linear’s interface refresh](https://linear.app/now/behind-the-latest-design-refresh).

The palette takes its cue from the deep blue headings and light surfaces in the [American Express design guidelines](https://www.americanexpress.com/content/dam/amex/common/homepage/documents/homepage-specs-and-asset-guidelines-global-2021-new.pdf#page=23). The primary blue draws attention to the next action. Darker blue keeps small text readable on tinted surfaces.

| Color | Use |
| --- | --- |
| Blue `#006FCF` | Monogram, primary actions, selected entry and chart highlights |
| Navy `#00175A` | Wordmark, headings and totals |
| Ink `#172640` | Body text and amounts |
| Pale blue `#F5F8FC` | Navigation and secondary surfaces |
| Amber `#995913` | Pending review and provisional amounts |
| Green `#267457` | Included charges and completed review |

Status text and icons accompany the colors. Navigation can collapse, and the search dialog supports arrow keys, Enter and Escape. The fonts and icons ship locally. See the licenses for [Newsreader](Newsreader-LICENSE.txt), [Inter](Inter-LICENSE.txt) and [Lucide](Lucide-LICENSE.txt).
