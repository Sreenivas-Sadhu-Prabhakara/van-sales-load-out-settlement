# Van Settle — van sales load-out and day-end settlement

A van goes out loaded, sells all day from its own stock, and comes back with cash, credit notes,
breakages and returns. **There are two settlements, not one**: the stock has to tie to the count at
the back of the van, and the money has to tie to what was billed and what was handed in. This
Flutter app computes both, shows them side by side, and refuses to call a day settled while either
has a gap — or while anything on the van was never counted. Offline, on-device, no account.

Explainer site: **https://sreenivas-sadhu-prabhakara.github.io/van-sales-load-out-settlement/** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/), open-source tools for
micro and small businesses in India and the Philippines.

## What it does

**Morning, at the depot**
- Open a run: van, salesman, today. Load the van by SKU, in the unit you count it in.

**Through the day, at the counter**
- Bill an outlet from van stock: lines at the price list's price, **cash** actually taken,
  **credit** extended, and **free goods** given away on a scheme. Cash and credit may come to less
  than the bill — that gap is the point of the sheet — but never to more.
- Record cash collected against a bill from an **earlier** run. In hand, but not today's sale.
- Write off breakages, with a reason.

**At the depot, at the end**
- Hand unsold stock back, count the van SKU by SKU, hand the cash to the cashier.
- The **settlement sheet** then shows, side by side:
  - **Stock, per SKU:** loaded − sold − free goods − returned − broken = what should be on the van,
    against the physical count. Status is *Tallied*, *Short*, *Over* or ***Not counted***.
  - **Money:** billed value = cash + credit, bill by bill; and cash in hand (cash on today's bills
    plus collections) against the cash handed over.
  - **Can this day be settled?** Only when both sides close. Otherwise every open item is listed in
    words, with the numbers in it.

Every variance names the SKU or the bill, both figures, and **how the expectation was derived** —
`loaded 120 pcs - sold 86 - free 4 - returned 20 - broken 2 = 8 pcs expected; counted 6 pcs; short
2 pcs` — because this figure may come out of the salesman's pay and he has to be able to check it.

The home screen also keeps a **credit book**: what each outlet owes, replayed across every run from
credit extended less cash collected.

## Who it's for

FMCG sub-distributors and wholesalers running cash and delivery vans (DSD), where the salesman
sells and delivers from van stock on the spot — and the salesman himself, who is the one a shortage
is taken from. India and the Philippines, on a cheap phone, in the market.

**Offline is the normal case**, not a fallback: everything works locally, nothing is ever shown as
synced, and the day's settlement is computed on the device before the van reaches the depot.

## The named rules it implements

There is **no statute and no prescribed form** for a van load-out sheet or a day-end van
settlement in either India or the Philippines, so this tool cites none and invents none. What it
does implement are rules of its own, stated here so you can hold it to them:

| Rule | What the app does about it |
| --- | --- |
| Two reconciliations, both of which must close | Stock (loaded − sold − free − returned − broken vs counted) and money (billed vs cash + credit, and cash in hand vs handed over) are computed separately and shown side by side. `canSettle` is false while either has a gap. |
| A credit sale is not cash in hand | Cash, credit and free goods are three separate fields on every bill and stay separate all the way to the sheet. Credit extended never enters the cash tally; free goods have no value in it at all. |
| "Not counted" is not "no variance" | An SKU with no count reads *Not counted* and has **no** variance; a count of zero is a real count; a count taken before a later stock row is marked stale even when it ties. None of these can settle a day. |
| No tolerance | There is deliberately no tolerance setting. Every gap is shown, however small. |
| The book is append-only | No edit path, no delete path, no back-dating. A correction is a new row naming the row it supersedes and saying why; both stay. Balances are derived by replaying rows, never stored. |
| Recording time is not asserted time | `recordedAt` comes from the device clock; what the salesman asserts about when a sale happened is a separate field, and a row written more than two hours later is marked **written up late**. |
| Money in integer minor units | Paise or centavos in an `int`, with `INR` / `PHP` written beside every figure. **No rounding anywhere** — see below. |
| Units are never converted | Each SKU is declared in the unit it is counted in. An SKU that appears under two units is reported as a fault, not added up. |

### Rounding

**This app never rounds.** A line's value is `quantity × unit price` — two integers. A bill is the
sum of its lines. Cash in hand is a sum. Nothing is ever divided, so no rounding mode applies. The
only place a decimal can arrive is the keyboard, and there an amount with more decimal places than
the currency has is **refused, not rounded** (`10.005` is rejected with a reason, not silently made
`10.01`). Quantities are whole units; `2.5` is refused rather than rounded, because an SKU that
needs half a case is declared in the wrong unit. `test/money_test.dart` and
`test/quantity_test.dart` hold that rule in place.

## Install and run

Flutter 3.44 or newer. The repository holds no platform folders and no build output, so add the
platform you want first.

```sh
git clone https://github.com/sreenivas-sadhu-prabhakara/van-sales-load-out-settlement.git
cd van-sales-load-out-settlement

flutter pub get
flutter test      # both reconciliations, the chain, the money rules and the screens
flutter analyze

flutter create --platforms=android .   # or ios
flutter run
flutter build apk --release
```

Three dependencies, each doing something the app cannot do itself: `crypto` (SHA-256 for the hash
chain), `shared_preferences` (keep the book on the device) and `flutter_lints` (dev only).

### Network: there is none

The app makes **no network calls at all**, and four separate things keep it that way:

- **Roboto is bundled** from the Flutter SDK under `assets/fonts/`, with its Apache-2.0 licence
  (`assets/fonts/Roboto_LICENSE.txt`), and registered under the family name **`Roboto`** —
  registering it as anything else leaves the engine fetching Roboto from Google's CDN anyway.
- **The app's own text is plain ASCII**, enforced by `test/ascii_strings_test.dart` with a pinned
  (and currently empty) allow-list. Flutter on the web fetches a Noto fallback font **per
  character** for anything it decides the bundled font does not cover — an em dash, a middle dot or
  a curly apostrophe is enough, even when the bundled font declares the glyph. The allow-list is
  empirical: **re-verify it after any Flutter SDK upgrade.**
- **No web build is published.** `flutter build web` fetches CanvasKit from Google's CDN by
  default. If you build for the web yourself, self-host it (`--no-web-resources-cdn`, or
  `--dart-define=FLUTTER_WEB_CANVASKIT_URL=` pointing at your own host) and check your browser's
  network tab before trusting the promise.
- **It was checked in a headless browser.** The app was built for the web with
  `--no-web-resources-cdn`, served from `127.0.0.1`, opened in headless Chromium and clicked
  through its screens while every request was recorded: **nine resources, every one of them from
  the local host — zero requests to any other host, and zero console errors.** The `docs/` page was
  checked the same way (four local resources, nothing else). The screens themselves are driven by
  `flutter test`, and `test/domain_purity_test.dart` fails the build if anything under `lib/` so
  much as mentions a socket.

## The book, and how to re-check it yourself

The book is **append-only**: no edit path, no delete path, no back-dating anywhere in the app, and a
test fails the build if a delete or edit method ever appears. A correction is a new row naming the
row it supersedes, with a reason; both rows stay and both keep their hashes. Loaded stock, van
stock, cash in hand and every outlet's credit balance are **derived by replaying the rows that
stand** — none of them is stored.

Each row's SHA-256 hash is taken over its **canonical form**: a JSON array whose first element is
the version tag `vanbook-entry-v1` and whose second is the previous row's hash (the first row
chains from 64 zeros), followed by the row's fields in this fixed order:

```
[version, prevHash, seq, id, kind, runId, recordedAt, eventAt, van, person, sku, unit, qty,
 outlet, invoiceNo, cashMinor, creditMinor, lines, reason, supersedesId]
```

…where `lines` is an array of `[sku, unit, qty, unitPriceMinor, isFree]`, in the order they were
billed. Times are UTC ISO-8601, amounts are integer minor units, quantities are whole units, absent
fields are `null`. **The version tag is stored on every row**, so a later version can add a field
without making existing books verify as broken. The exported CSV carries `prev_hash`, `hash` and
the canonical version per row, so the chain can be re-walked with any SHA-256 tool. The app's chain
check names the row where a break starts; `test/register_test.dart` proves it by editing a quantity
in a stored book and reading it back.

## Scope and accuracy — what it does NOT do

- **It prints nothing statutory.** No prescribed form exists for this, so the CSV layout and the
  settlement sheet are **this tool's own working layout**, said so in the app, on the page and
  here. Check them against what your distributor or auditor asks for before handing one in.
- **It does not raise a tax invoice** and makes no GST or VAT calculation of any kind. The bill
  number is the one you wrote on the outlet's copy.
- **It does not convert between units.** It does not know how many pieces are in your case.
- **It does not handle market returns.** Expired or damaged stock taken back from an outlet goes
  through the depot, not through this book.
- **It does not price a stock variance.** It states quantities; what two short cases are worth is
  for the depot to decide.
- **It does not decide who owes what.** It shows the gaps and the working; the settlement between a
  distributor and a salesman is theirs.
- **It cannot prove a count was right**, only that a row has not been changed since it was written.
- **It does not make anybody compliant, certified or eligible** for anything.
- **No sync, no server, no backup.** The book lives on one phone. The depot cannot open it on
  another device and two people cannot keep it at once. If the phone is lost, wiped or reset, the
  book goes with it. The CSV copy is the only backup and you have to remember to take it.

### Who can read the data

One JSON document in the app's own storage, on one phone, and nowhere else: the price list and
every row ever written. It holds **outlet names, bill numbers and what each outlet owes** — that is
commercial information about somebody else's shop, and in a small market it identifies people.
**Anybody who can unlock that phone and open the app can read all of it.** Lock the phone. Nothing
is uploaded, nothing is logged anywhere, and no identifier appears in any filename, because the app
writes no files: an export goes to the clipboard and the operator pastes it where they choose.

## Related tools in Open MSME

This tool owns **the van: the load-out and the day-end settlement**. Its neighbours own the work on
either side:

- [Beatbook — route and secondary sales](https://sreenivas-sadhu-prabhakara.github.io/beatbook-route-secondary-sales/):
  the beat plan and the outlet-by-outlet secondary sales history, before anything is loaded.
- [Commission agent consignment ledger](https://sreenivas-sadhu-prabhakara.github.io/commission-agent-consignment-ledger/):
  goods held on consignment for somebody else, where the stock is not yours and the money is a
  commission.
- [Rider COD remittance reconciler (GCash)](https://sreenivas-sadhu-prabhakara.github.io/rider-cod-remittance-reconciler-gcash/):
  a delivery rider remitting cash and e-wallet collections against parcels he did not sell.

## Licence

MIT — see [LICENSE](LICENSE). Bundled Roboto is Apache-2.0; see
[assets/fonts/Roboto_LICENSE.txt](assets/fonts/Roboto_LICENSE.txt).
