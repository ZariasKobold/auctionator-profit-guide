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
| **Crafting** | Materials cost less than the crafted item sells for. Uses the recipes this character knows (open each profession window once). The **Filter** button switches to every recipe the guide has seen (from chat links, other characters) and hides professions. |
| **Disenchant** | Armor and weapons worth more as disenchanting materials. |
| **Gather** | For gathering professions: a farming session tracker (gold per hour), what's worth gathering at your skill, and whether to sell gathered materials raw or craft them first. |
| **Faction gap** | Cheaper at this house than at the other one (faction vs neutral), after the other house's cut. |
| **Market reset** (risky) | A thin market selling below its usual price: buy the cheap listings and relist at the usual price (or just under the next listing). Only items that sell, and only if they'd sell out within two weeks. Click a row to search the item: the addon reads every listing and works out the exact cost and the best place to stop buying. |

Every opportunity shows cost, profit, return on investment, and a **confidence** (Sure) score: how fresh the prices are, how many days of history there are, how much the price swings, whether it actually sells, and how often your own listings of it sell.

**Does it actually sell?** The AH doesn't report sales, so the guide watches for signs: when fewer of an item are listed than at the last scan, some were bought (or expired). An item where nothing disappears for days, or the same cheapest listing just sits there, is probably a hopeful listing nobody buys, and its Sure drops. The **Filter** button on every opportunity tab hides items with no sign of selling (on by default, once an item has 2 days of scans) and can set a minimum Sure.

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
| `/apg ledger` | Your books: Summary, Strategies, Items, Stock, and Spending views |
| `/apg farm` | Start or stop a farming session |
| `/apg goal 50g` | Set a weekly profit goal (shown on the ledger's Summary) |
| `/apg cut neutral 15` | Set an auction house's cut (defaults: 5% faction, 15% neutral) |
| `/apg minprofit 500` | Hide opportunities worth less than this many copper |
| `/apg status` | How many prices have been read so far |
| `/apg probe` | Check what Forever lets addons read (see below) |

### The ledger

The Ledger tab works like a shop's books, with five views (buttons along the bottom):

- **Summary:** profit, sales, money taken, margin, and fees (the AH cut plus deposits lost on expired auctions) for today, the last 7 days, and all time. Below that: profit this session and per hour, your stock on hand, a 7-day profit chart, and your weekly goal.
- **Strategies:** sales, profit, return on investment, average days to sell, and how much of what you list actually sells, per strategy.
- **Items:** your 5 best and worst items, your crafted items from materials to sale (what the materials cost, what they sold for, the profit), and a restock list of items that sold quickly at a profit.
- **Stock:** everything you bought that hasn't sold: what you paid, what it's worth now, how long you've held it, and advice once it's older than 3 days (relist, vendor it, or hold).
- **Spending:** everywhere your gold went, for today, 7 days, and all time: crafting materials, things bought to resell, things bought for yourself, and upkeep (repairs, training, flights, postage and COD, trades with players, guild bank, barber, other).

Every purchase is recorded: AH purchases (from won-auction mail and commodity buys) and everything bought from vendors. A purchase that isn't an opportunity or a material of your recipes counts as bought for yourself: it shows under Spending but stays out of your business profit and stock. Other gold you spend is named by the window that was open: a merchant (repairs), trainer, flight master, mailbox, trade, guild bank, or barber.

Crafting is tracked from materials to sale. When you craft, the materials you bought become the crafted item, at what they cost. If a craft was missed, selling something one of your characters can craft matches it to the materials you bought that are no longer in your bags, so the sale still shows its real material cost. Materials you never bought (gathered, or bought before tracking) are priced at today's market and marked with a star. Sales come from AH sale mail and from selling items you bought or crafted to vendors. Profit is matched oldest-purchase-first, so it lands on the strategy that bought the item. Listings you post are remembered with their deposit, so an expired auction counts its lost deposit.

### Gathering

The **Gather** tab has four views:

- **Session:** start a session wherever you are: `/apg farm`, right-click **Profit Guide** in the addons menu by the minimap, or **Start farming** on this tab. A small tracker box shows your loot and gold per hour while you farm (drag it anywhere; **Stop** ends the session and opens its report: zone, time, and every item with its value). The report shows two totals and two gold-per-hour figures: **Worth** (each item at the better of AH after the cut or vendor) and **If vendored** (the guaranteed floor). Items with under 2 days of scans are marked "AH (new)" (their AH price is unproven). Items the AH shows no sign of buying are counted at their vendor price and marked "Vendor (AH slow)". Grey (junk) items always count at their vendor price, and never show up as AH opportunities (though buying a grey below its vendor price is still a snipe). Go skin, mine, pick herbs, or fish, and press **Stop farming** when you're done. Everything you loot (and coin) is added up at its AH value after the cut, or its vendor price if that's more, with your gold per hour.
- **Worth farming:** what your gathering professions can gather at your skill, by AH price, with how many are listed. Things you can't gather yet are greyed out. Items you loot while farming are added.
- **Raw or craft:** for gathered materials that go into a recipe you know, what one is worth sold raw vs crafted (the finished item minus the other materials).
- **History:** your best zones by gold per hour, and recent sessions. Click a session to open its report again.
- **Dungeons:** with [Adventure Guide Forever](https://github.com/ZariasKobold/adventure-guide-forever) installed, every dungeon ranked by what its boss drops are worth per run (drop chance times price; soulbound items at vendor price), next to your own average from farming sessions there. Dungeons outside your level are greyed. Click one to open it in the Adventure Guide.

The gathering lists (`Data/Gather.lua`) are the classic ones; Forever may differ.

### Reading the opportunity columns

Hover over a column header for its meaning; click it to sort (click again to flip the order). The farming report sorts the same way. In short: **Each** is the price of one, **Total cost** is what buying the whole amount (the "x4" after the name) costs, **Profit** is what you keep after selling and the AH cut, **ROI** is profit as a share of the total cost, and **Sure** is how much to trust the numbers.

## The probe

Before trusting the numbers, run `/apg probe`, then do each step it lists: open a faction AH and a neutral one, run a full scan, talk to a vendor, open a mailbox, open a profession window. `/apg probe` again shows the checklist, and `/reload` saves the results to `WTF\Account\<account>\SavedVariables\AuctionatorProfitGuide.lua`.

## For other addons

`AuctionatorProfitGuideAPI.ItemValue(itemID)` returns what an item is worth to sell (copper), where (`"ah"` or `"vendor"`), and a note (`"new"`: AH price unproven; `"slow"`: no sign the AH buys it, so it's the vendor price). Adventure Guide Forever uses it to value dungeon loot.

## Item data from Wowhead (optional)

Vendors and recipes are also learned as you play. To start with Wowhead's full lists, see [tools/README.md](tools/README.md).

## Plans

See [DESIGN.md](DESIGN.md).

## License

MIT. Made by Draconic Designs. Not affiliated with Auctionator or Blizzard Entertainment.
