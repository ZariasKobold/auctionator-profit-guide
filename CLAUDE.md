# CLAUDE.md: Auctionator Profit Guide

A plugin for Auctionator on WoW Forever that finds profitable flips. The plan is in `DESIGN.md`. Its own git repo (https://github.com/ZariasKobold/auctionator-profit-guide), living inside the Wow Mods folder next to Adventure Guide Forever (whose repo ignores this folder).

## Files

| Path | What it is |
|---|---|
| `AuctionatorProfitGuide_Forever.toc` / `.toc` | Both list the same files (a test checks). The version lives only in their `## Version:` line. |
| `Core.lua` | Namespace `APG`, saved variables (`AuctionatorProfitGuideDB`), settings and defaults (`APG.DEFAULTS`: AH cuts, min profit...), `/apg` command registry (`APG:AddCommand`), `APG.onLoad` hooks, secret-value helpers, `APG:Money`. |
| `Engine/` | Pure logic, no game calls (tested directly). `Market` (house, cut, market key), `History` (our own per-day price history, median, volatility, demand: units gone between scans and how long the listing sat unchanged), `Profit` (realistic sell price, net after cut, confidence), `Disenchant`, `Ledger` (buys, sells, fees, postings, crafts (materials become a lot of the product; a sale with no craft on record is matched to bought materials gone from your bags, `InferCraft`; costs estimated from today's material prices when the materials weren't seen bought), every purchase (`personal` ones count as spending but stay out of business profit and stock), expenses (`Expense`, `Spending` totals), crafted items materials-to-sale (`Crafted`), FIFO profit per strategy, hold times, sale speed, daily profit, stock, restock, advice), `Strategies` (the seven finders, all returning the same opportunity shape; `reset` buys out a thin market, using `ResetPlan` on a ladder of listings; `craft` plans a batch with `CraftBatch`: each material bought cheapest first from `MaterialSupply` (a searched ladder, else guessed from the scan; an unlimited vendor caps the price), crafting while the next craft still pays, up to 200 for vendored products or about a week's AH sales, with what to buy and each material's break-even price in the reasons), `Planner` (best flips for gold and bag slots). |
| `Game/` | Adapters to the game and Auctionator. `Items` (async item info, name→ID), `Auctionator` (public `Auctionator.API.v1` only), `Analyze` (builds the finders' context and runs them), `Scan` (reads the full scan and browse results; reads every listing of an item you search for into `Scan.ladders`, for Market reset), `Merchant` (learns vendor prices, coin marks, records every vendor purchase, vendor sales of things you bought or can craft from the buyback list), `Mail` (AH invoices → ledger, sale speed; every purchase counts: an opportunity's strategy, `craft` for materials of your recipes, else `personal`; Forever sends an "Auction won" mail for commodities too), `Farm` (farming sessions from the loot window, gold per hour, worth farming, raw or craft), `Professions` (recipes and materials; known recipes per character in `db.knownBy`, never from someone else's linked window; `UNIT_SPELLCAST_SUCCEEDED` with a recipe's ID records a craft in the ledger; supplies the ledger's `inferRecipe` from any of your characters' recipes and `heldCount` from `C_Item.GetItemCount`), `Spending` (gold drops from `PLAYER_MONEY` named by the open window, or one closed in the last 10 s: repairs, training, flights, postage, trades, guild bank, barber, other; AH skipped; vendor buys are `Explain`ed so they don't count twice). |
| `UI/` | `Panel` (Profit panel beside the AH: tabs per strategy, Plan, Ledger with Summary/Strategies/Items (with crafted materials-to-sale)/Stock/Spending views, 7-day chart, weekly goal; Filter dropdown on every opportunity tab (noise: hide no-sign-of-selling, minimum Sure; Craft adds my recipes / all, professions); Gather tab with Session, Worth farming, Raw or craft, History, Dungeons views; header and tab help tooltips sit outside the panel; shopping lists), `FarmTracker` (floating farming box while a session runs, addons-menu entry by the minimap via `AddonCompartmentFrame:RegisterAddon`), `Tooltip` (usual price, swings, sale speed, best opportunity). |
| `Data/Gather.lua` | What Skinning, Mining, Herbalism, and Fishing gather, by skill (hand-written classic data; verify on Forever). |
| `Data/Disenchant.lua` | Classic disenchant tables (hand-written; verify against Wowhead Forever). |
| `Data/Generated/` | `Vendors.lua`, `Recipes.lua` from `tools/build_data.py`. **Never edit by hand.** |
| `API.lua` | `AuctionatorProfitGuideAPI` (read-only, for other addons): `ItemValue(itemID)`. Adventure Guide Forever values dungeon loot with it; its own `AdventureGuideForeverAPI` feeds the Gather tab's Dungeons view. |
| `Probe.lua` | `/apg probe`: records API availability and returned values as text in `db.probe`. |
| `tools/` | Wowhead extractor (browser), data build, Lua writer. See `tools/README.md`. |
| `tests/` | `test_probe.py` (stubs and loader), `test_engine.py`. Real Lua files in Lua 5.1 with a stubbed WoW API. |

## Commands

```
python -m venv .venv
.venv\Scripts\python.exe -m pip install lupa
.venv\Scripts\python.exe -m unittest discover tests     # must pass before any change is done
.venv\Scripts\python.exe tools\build_data.py            # regenerate Data/Generated
```

## Rules

- **Auctionator's source is off limits.** Its repo has an AGENTS.md asking AI tools not to use the repository as a reference. Use only the public `Auctionator.API.v1` and what the probe reports. Don't read or copy files from the Auctionator addon folder.
- **No automated buying.** The addon finds and ranks; every purchase is the player's click.
- **Never automate past Wowhead's human verification.**
- Same coding rules as Adventure Guide Forever: Lua 5.1 only, every file starts `local ADDON, APG = ...`, allowed globals listed at the top of `Core.lua` (a test fails on new ones), guard API returns with `APG:Readable` / `APG:Number` / `APG:IsUsable`, wrap game calls in `pcall`, one event frame per module with a handler table, saved variables only from `ADDON_LOADED` on.
- Verified by the probe (Dec 5, 2026, Stormwind): **no secret values** in the AH, merchant, item info, money, mail, or profession APIs. All 21 Auctionator v1 functions we call exist **except `DeleteShoppingList`** (there are `DeleteShoppingListItem`, `AlterShoppingListItem`, `GetShoppingListItems`). `C_MerchantFrame.GetItemInfo` works (no name or ID field; use `GetMerchantItemID`); `GetMerchantItemInfo` and global `GetItemInfo` are missing (use `C_Item.GetItemInfo`). Modern `C_TradeSkillUI` works; the legacy trade skill API is gone. Legacy AH API is gone; browse results look like `{itemKey, minPrice, totalQuantity, containsOwnerItem}`.
- Verified Dec 7, 2026 from saved data: `GetCommoditySearchResultInfo` returns `unitPrice`, `quantity`, `numOwnerItems`, `containsOwnerItem`; commodity purchases send "Auction won" mail. Still unverified: the window events `Spending` listens for (legacy `*_SHOW`/`*_CLOSED` and `PLAYER_INTERACTION_MANAGER_FRAME_SHOW`/`HIDE` with `Enum.PlayerInteractionType` names), whether `BuyMerchantItem`/`BuybackItem` hooks see every purchase, that a recipe's ID equals the spell in `UNIT_SPELLCAST_SUCCEEDED` on Forever (true on retail), whether Auctionator's full scan on Forever fills the replicate list (`REPLICATE_ITEM_LIST_UPDATE` never fired in the probe; prices are also read from browse results), `GetReplicateItemInfo` return order, `GetInboxInvoiceInfo` on a real AH invoice (count at position 11), the loot window functions (`GetLootSlotLink`, `GetLootSlotInfo`, `LOOT_SLOT_CLEARED`), the `PostCommodity`/`PostItem` hooks and `Calculate*Deposit` arguments, whether `RegisterForDBUpdate` fires, `GetItemSearchResultInfo` fields (`buyoutAmount`, `containsOwnerItem`), and what `CreateShoppingList` does when the list already exists.

## Forever market facts

- Rulesets, not realms: each ruleset plus faction is one market (Auctionator's price DB keys look like `PvP Alliance`). `GetRealmName()` returns `""` on Forever, so `Market:Ruleset()` takes the ruleset from Auctionator's price DB key for this faction (`PvP Alliance` → `PvP`). Our market key is ruleset plus faction, or plus `Neutral`.
- Faction houses take 5%, the neutral house 15% (from guides; the probe measures it from sale invoices).
- Neutral houses: Booty Bay, Gadgetzan, Everlook (`Market.NEUTRAL_ZONES`, English names).
- Full scan works, once per 15 minutes.

## Git and versioning

Conventional commits. Run the tests before committing. For a release: bump `## Version:` in both TOCs, commit, tag `vX.Y.Z`, push the tag, and build the zip with
`git archive --format=zip --prefix=AuctionatorProfitGuide/ -o AuctionatorProfitGuide-vX.Y.Z.zip vX.Y.Z`.
