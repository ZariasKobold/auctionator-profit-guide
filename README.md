# Auctionator Profit Guide

A plugin for [Auctionator](https://www.curseforge.com/wow/addons/auctionator) on **World of Warcraft: Forever**. It finds things you can buy and resell for a profit: AH listings below vendor price, vendor items that sell for more on the AH, crafting and disenchanting margins, underpriced listings. It ranks them by real profit after the auction house's cut, and keeps a ledger of how your flips turn out.

Every purchase is your own click. The addon finds, ranks, and builds Auctionator shopping lists. It never buys anything for you.

## Status: probe build (v0.0.1)

This first build is a **probe**. Before building the real thing, it checks what Forever's client lets an addon read: which auction house API is there, what Auctionator's API returns, and whether any prices come back hidden as "secret values".

### Running the probe

1. Install Auctionator, then copy this folder to `World of Warcraft\_forever_\Interface\AddOns\AuctionatorProfitGuide`.
2. In game, type `/apg probe`. It lists what's captured and what's left to do.
3. Do each step it lists:
   - open an auction house (a faction one, and a neutral one in Booty Bay, Gadgetzan, or Everlook)
   - run Auctionator's full scan, then search for something
   - talk to any vendor
   - open a mailbox (best with an AH sale or expired auction in it)
   - open a profession window
4. Type `/apg probe` again to check everything is done, then `/reload` to save the results.

The results are saved in `WTF\Account\<account>\SavedVariables\AuctionatorProfitGuide.lua`, as plain text. `/apg probe <section>` shows one section in game, and `/apg probe reset` clears them.

## Plans

See [DESIGN.md](DESIGN.md).

## License

MIT. Made by Draconic Designs. Not affiliated with Auctionator or Blizzard Entertainment.
