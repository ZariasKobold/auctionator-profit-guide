# Auctionator Profit Guide

A plugin for [Auctionator](https://www.curseforge.com/wow/addons/auctionator) on **World of Warcraft: Forever**. It finds things you can buy and resell for a profit, ranks them by real profit after the auction house's cut, and keeps a ledger of how your flips turn out.

Every purchase is your own click. The addon finds, ranks, and builds Auctionator shopping lists. It never buys anything for you.

## Status: v0.1.1, probe passed in game

Everything below is built and covered by tests against a stand-in for the game. Whether Forever's client returns everything it needs is what the **probe** checks (see below). Until that's done, expect some features to show nothing.

## What it finds

| Strategy | What it means |
|---|---|
| **Vendor snipes** | AH listings cheaper than what a vendor pays for them. Buy, sell to any vendor. |
| **Underpriced** | The cheapest listing is well below the item's usual price (30% by default). |
| **Vendor to AH** | Things vendors sell that go for more on the AH. Vendors you visit are learned automatically, and they're marked with a coin in the vendor window. |
| **Crafting** | Materials cost less than the crafted item sells for. Uses the recipes you know (open your profession window once). |
| **Disenchant** | Armor and weapons worth more as disenchanting materials. |
| **Faction gap** | Cheaper at this house than at the other one (faction vs neutral), after the other house's cut. |

Every opportunity shows cost, profit, return on investment, and a **confidence** score: how fresh the prices are, how many days of history there are, how much the price swings, and how often your own listings of it sell.

## How to use it

1. Install Auctionator, then copy this folder to `World of Warcraft\_forever_\Interface\AddOns\AuctionatorProfitGuide`.
2. At the auction house, run **Auctionator's full scan** (once per 15 minutes). The Profit panel opens beside the AH and fills in.
3. Click a row to search for it in Auctionator, shift-click to link it, or **Make shopping list** for the whole tab.
4. Prices build up over days. The "usual price" needs a few days of scans before underpriced items show.

### Commands

| Command | What it does |
|---|---|
| `/apg` | Open or close the Profit panel |
| `/apg plan` | The best flips for your gold and free bag space |
| `/apg ledger` | Your profit by strategy: today, last 7 days, all time |
| `/apg cut neutral 15` | Set an auction house's cut (defaults: 5% faction, 15% neutral) |
| `/apg minprofit 500` | Hide opportunities worth less than this many copper |
| `/apg status` | How many prices have been read so far |
| `/apg probe` | Check what Forever lets addons read (see below) |

### The ledger

Purchases are recorded when they were one of the addon's opportunities: AH purchases (from won-auction mail and commodity buys) and vendor-flip buys. Sales come from AH sale mail and from selling flipped items to vendors. Profit is matched oldest-purchase-first, so it lands on the strategy that bought the item. Sold and expired mail also feeds each item's sale speed.

## The probe

Before trusting the numbers, run `/apg probe`, then do each step it lists: open a faction AH and a neutral one, run a full scan, talk to a vendor, open a mailbox, open a profession window. `/apg probe` again shows the checklist, and `/reload` saves the results to `WTF\Account\<account>\SavedVariables\AuctionatorProfitGuide.lua`.

## Item data from Wowhead (optional)

Vendors and recipes are also learned as you play. To start with Wowhead's full lists, see [tools/README.md](tools/README.md).

## Plans

See [DESIGN.md](DESIGN.md).

## License

MIT. Made by Draconic Designs. Not affiliated with Auctionator or Blizzard Entertainment.
