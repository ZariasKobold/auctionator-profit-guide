# CLAUDE.md: Auctionator Profit Guide

A plugin for Auctionator on WoW Forever that finds profitable flips. The plan is in `DESIGN.md`. Its own git repo (https://github.com/ZariasKobold/auctionator-profit-guide), living inside the Wow Mods folder next to Adventure Guide Forever (whose repo ignores this folder).

## Files

| Path | What it is |
|---|---|
| `AuctionatorProfitGuide_Forever.toc` / `.toc` | Both list the same files (a test checks). The version lives only in their `## Version:` line. |
| `Core.lua` | Namespace `APG`, saved variables (`AuctionatorProfitGuideDB`), settings and defaults (`APG.DEFAULTS`: AH cuts, min profit...), `/apg` command registry (`APG:AddCommand`), `APG.onLoad` hooks, secret-value helpers, `APG:Money`. |
| `Engine/` | Pure logic, no game calls (tested directly). `Market` (house, cut, market key), `History` (our own per-day price history, median, volatility), `Profit` (realistic sell price, net after cut, confidence), `Disenchant`, `Ledger` (buys, sells, FIFO profit per strategy, sale speed), `Strategies` (the six finders, all returning the same opportunity shape), `Planner` (best flips for gold and bag slots). |
| `Game/` | Adapters to the game and Auctionator. `Items` (async item info, name→ID), `Auctionator` (public `Auctionator.API.v1` only), `Analyze` (builds the finders' context and runs them), `Scan` (reads the full scan via `C_AuctionHouse.GetReplicateItemInfo`), `Merchant` (learns vendor prices, coin marks, vendor sales from the buyback list), `Mail` (AH invoices → ledger, sale speed), `Professions` (known recipes and materials). |
| `UI/` | `Panel` (Profit panel beside the AH: tabs per strategy, Plan, Ledger; shopping lists), `Tooltip` (usual price, swings, sale speed, best opportunity). |
| `Data/Disenchant.lua` | Classic disenchant tables (hand-written; verify against Wowhead Forever). |
| `Data/Generated/` | `Vendors.lua`, `Recipes.lua` from `tools/build_data.py`. **Never edit by hand.** |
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
- Unverified game assumptions (until the probe runs): `GetReplicateItemInfo` return order, `C_MerchantFrame.GetItemInfo` fields, `GetInboxInvoiceInfo` count at position 11, `C_TradeSkillUI` schematic fields, Auctionator v1 function names (`GetAuctionPriceByItemID`, `GetVendorPriceByItemID`, `RegisterForDBUpdate`, `CreateShoppingList`, `ConvertToSearchString`, `MultiSearchExact`, ...). Each is guarded, so a mismatch shows as missing data, not an error.

## Forever market facts

- Rulesets, not realms: each ruleset plus faction is one market (Auctionator's price DB keys look like `PvP Alliance`). Our market key is `GetRealmName() .. " " .. faction`, or `.. " Neutral"`.
- Faction houses take 5%, the neutral house 15% (from guides; the probe measures it from sale invoices).
- Neutral houses: Booty Bay, Gadgetzan, Everlook (`Market.NEUTRAL_ZONES`, English names).
- Full scan works, once per 15 minutes.

## Git and versioning

Conventional commits. Run the tests before committing. For a release: bump `## Version:` in both TOCs, commit, tag `vX.Y.Z`, push the tag, and build the zip with
`git archive --format=zip --prefix=AuctionatorProfitGuide/ -o AuctionatorProfitGuide-vX.Y.Z.zip vX.Y.Z`.
