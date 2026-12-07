# Auctionator Profit Guide: design

A plugin for Auctionator on WoW Forever that finds things to buy and resell at a profit, ranks them by real profit after fees, and tracks how your flips actually turn out.

Status (Dec 5, 2026): v0.1.1. The probe ran in game: no secret values anywhere, and prices are read from AH browse results. Built: the probe, the whole engine (history, profit math, confidence, all six finders, ledger, sale speed, planner), the game adapters, the Profit panel, tooltips, and the Wowhead data tooling. Not built: speculation lists, market depth, the Adventure Guide tie-in, and the Wowhead data itself (needs a browser run). The probe still has to confirm the game API assumptions listed in CLAUDE.md.

## What we know about Forever's market

| Fact | Source |
|---|---|
| Auctionator runs cleanly on Forever. | Dalton, in game |
| A full scan works, once every 15 minutes. | Dalton, in game |
| There are faction auction houses plus a neutral one (the Blackwater Auction House in Booty Bay, Gadgetzan, Everlook). | Dalton; Forever guides |
| Forever has no realms, only rulesets (Normal, PvP, RP, Hardcore). Each **ruleset plus faction** is one market. Auctionator stores prices under keys like `PvP Alliance`, so the market spans the whole ruleset, not one server. | Dalton's own Auctionator saved data |
| The AH cut is **5% at faction houses and 15% at the neutral house**. The minimum deposit reportedly dropped to 1 copper in mid-November 2026. | Forever guides (verify in game) |
| The neutral house is the only way to trade with the other faction, so it's a separate market with its own prices. | Forever guides |
| Secret values: no published info covers the AH, merchant, sell price, money, mail, or profession APIs. Known secrets are all unit, health, and aura data, aimed at combat. | wowforeverguides.com dev pages (read Dec 5, 2026) |

**Still to verify in game** (with a small probe, like `AdventureGuideProbe`):
1. Does any value from the merchant, auction results, item info (sell price), `GetMoney`, mail headers, or professions come back secret (`issecretvalue`)?
2. Which AH API the client exposes (`C_AuctionHouse` with commodities, or the older browse-and-query style), and its events.
3. Which `Auctionator.API.v1` functions exist on Forever's Auctionator, and what they return.
4. Does Auctionator keep a separate price database for the neutral house?
5. The real AH cut and deposit, by posting one cheap item at each house.

## Ground rules

- **Auctionator's public API only.** Auctionator's repo asks AI tools not to use its source as a reference, so we don't read or copy its code. We call `Auctionator.API.v1` (prices, vendor prices, price age, disenchant price, DB-update callback, shopping lists) and check in game what's there.
- **Every purchase is your click.** WoW requires a hardware click to buy. The addon finds, ranks, and queues. It never buys on its own.
- **Same coding rules as the Adventure Guide:** Lua 5.1, namespaced, secret-value guards, async item loads, one event frame per module, tests in Python with lupa.
- **Own repo and folder** (`AuctionatorProfitGuide/`, gitignored by the parent repo like the Pedometer).

## Strategies (opportunity finders)

Each finder produces the same thing: an **opportunity** = what to buy, where, for how much, what to do with it, where to sell, and the expected profit after fees.

1. **Vendor snipes.** AH listings below what a vendor pays. Buy, then sell to any vendor. Near zero risk.
2. **Vendor to AH.** Items vendors sell that go for more on the AH (thread, dyes, vials, flux, limited-supply recipes). Shown as a buy list when you open a merchant, with the vendor's location from Wowhead data.
3. **Crafting margins.** Materials cost less than the finished item, for your professions. One recipe graph covers crafting, smelting, cooking, and so on.
4. **Disenchanting.** Expected value of a green's disenchant results versus its price.
5. **Underpriced listings.** Current lowest price well below the item's usual price, with a confidence score.
6. **Faction vs neutral.** The same item priced differently at the faction and neutral houses, after the neutral house's 15% cut. Needs the probe to confirm separate price data.
7. **Speculation.** "Stock up before" lists for content unlocks (Hyjal raids open Dec 9: flasks, elixirs, resistance gear) and weekly patterns (consumables before raid nights).
8. **Market reset (risky, clearly labeled).** How much it costs to buy out a thin market and what the new floor would be. Built in v0.5.0: guessed from the scan, exact once you search the item.

## The profit machine

- **Real profit math.** Sell price = what you'd realistically get (second-lowest listing or the usual price, whichever is lower), minus the house's cut, minus deposit risk, minus purchase cost. Rank by profit, return on investment, and profit per bag slot.
- **Our own price history.** Auctionator's public API gives the current price, not history, so we snapshot prices for items we care about on each DB update and keep a rolling median (7 and 30 days).
- **Sale speed.** Read AH mail (sold, expired, outbid) to learn how often each item actually sells, and at what price. Low sale speed lowers an opportunity's score.
- **Ledger.** Every buy and sale we can see (AH purchases, vendor buys and sells, AH sales from mail). Profit by strategy and by item, per day and week.
- **Capital planner.** Given your gold and free bag slots, the best set of flips to make right now.
- **Confidence score.** Price age, days of history, price swings, sale speed.
- **Adventure Guide tie-in (later).** If the Adventure Guide is installed, show where a valuable BoE drops, and whether farming it beats buying.

## How it shows up in game

- **Writes Auctionator shopping lists** ("Profit: Vendor snipes", "Profit: Crafting", ...), so buying happens in Auctionator's own Shopping tab.
- **A Profit panel** attached to the AH window: ranked opportunities with profit, ROI, confidence, and a button that runs the matching search.
- **Merchant overlay:** when you talk to a vendor, it highlights items worth buying to resell.
- **Tooltip lines:** usual price, vendor price, craft cost, sale speed.
- **Ledger window** (`/apg`): profit by strategy, best and worst flips.

## Data pipeline

From Wowhead's Forever database, through Python tooling like the Adventure Guide's (`lua_writer.py` style, generated files never edited by hand):
- vendor items, their buy prices, stock limits, and vendor locations
- recipes (materials and results) for each profession
- disenchant tables by item level and quality

Your own professions and known recipes are read live in game where the API allows it.

## Suggested build order

1. **Probe** (`/apg probe`): answers the five questions above.
2. **v0.1:** price history snapshots, profit math, vendor snipes and underpriced listings, shopping list output, Profit panel.
3. **v0.2:** ledger and sale speed from mail.
4. **v0.3:** vendor-to-AH with merchant overlay, crafting margins and disenchanting (needs the Wowhead data).
5. **Later:** faction vs neutral, speculation lists, capital planner, Adventure Guide tie-in.
