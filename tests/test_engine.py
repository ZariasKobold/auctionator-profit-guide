"""Tests for the profit engine, game adapters, panel, and data build.

Run from the addon folder:  python -m unittest discover tests
"""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

from test_probe import ADDON, ADDON_DIR, load, to_py

sys.path.insert(0, str(ADDON_DIR / "tools"))
import build_data  # noqa: E402

DAY = 86400
NOW = 100 * DAY + 3600  # day 100, 1 a.m.

# Items used in the tests: stack sizes, vendor sell prices, quality, item level, class.
ITEMS = r"""
ITEMS = {
  [1] = { "Linen Cloth", 20, 13, 1, 5, 7 },
  [2] = { "Copper Ore", 20, 5, 1, 10, 7 },
  [3] = { "Copper Bar", 20, 10, 1, 10, 7 },
  [4] = { "Green Sword", 1, 300, 2, 22, 2 },
  [5] = { "Green Boots", 1, 200, 2, 22, 4 },
  [10940] = { "Strange Dust", 20, 0, 1, 1, 7 },
  [10998] = { "Lesser Astral Essence", 20, 0, 2, 1, 7 },
  [10978] = { "Small Glimmering Shard", 20, 0, 3, 1, 7 },
  [6] = { "Coarse Thread", 20, 2, 1, 1, 7 },
  [7] = { "Vulture Talon", 20, 81, 0, 1, 15 },
}
C_Item.GetItemInfo = function(id)
  local i = ITEMS[id]
  if not i then return nil end
  return i[1], "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. i[1] .. "]|h|r", i[4], i[5], 0, "", "", i[2], "", 0, i[3], i[6]
end
"""


class EngineTestCase(unittest.TestCase):
    def setUp(self):
        self.lua, self.apg, _ = load(ITEMS)
        self.lua.globals().FIRE("ADDON_LOADED", ADDON)
        self.db = self.apg.db

    def run_lua(self, code, *args):
        return self.lua.eval("function(APG, ...) " + code + " end")(self.apg, *args)

    def record(self, item, prices, key="Forever Alliance", second=None, low_qty=1, qty=10):
        """Records one price per day, ending today (day 100). One fewer is listed each day,
        so the item shows signs of selling."""
        for i, price in enumerate(prices):
            back = len(prices) - 1 - i
            day = 100 - back
            self.apg.History.Record(self.apg.History, key, item, price, day * DAY + 3600, second, low_qty, qty + back)

    def ctx(self, **extra):
        c = self.apg.Analyze.Context(self.apg.Analyze, NOW)
        for k, v in extra.items():
            c[k] = v
        return c


class CoreTests(EngineTestCase):
    def test_money(self):
        m = lambda c: self.apg.Money(self.apg, c)
        self.assertEqual(m(123456), "12g 34s 56c")
        self.assertEqual(m(0), "0c")
        self.assertEqual(m(10000), "1g")
        self.assertEqual(m(10050), "1g 0s 50c")
        self.assertEqual(m(-250), "-2s 50c")

    def test_settings_and_cut_command(self):
        self.assertEqual(self.apg.Market.Cut(self.apg.Market, "neutral"), 0.15)
        self.lua.globals().SlashCmdList.AUCTIONATORPROFITGUIDE("cut neutral 12")
        self.assertAlmostEqual(self.apg.Market.Cut(self.apg.Market, "neutral"), 0.12)
        self.assertEqual(self.apg.Market.Key(self.apg.Market, "faction"), "Forever Alliance")
        self.assertEqual(self.apg.Market.Key(self.apg.Market, "neutral"), "Forever Neutral")

    def test_neutral_house_detection(self):
        self.lua.execute('GetZoneText = function() return "Stranglethorn Vale" end; GetSubZoneText = function() return "Booty Bay" end')
        self.assertEqual(self.apg.Market.DetectHouse(self.apg.Market), "neutral")


class HistoryTests(EngineTestCase):
    def test_median_volatility_prune(self):
        self.record(1, [100, 120, 80, 110, 90, 100, 105])
        e = self.apg.History.Get(self.apg.History, "Forever Alliance", 1)
        H = self.apg.History
        self.assertEqual(H.Median(H, e, 7, NOW), 100)
        self.assertEqual(H.DaysSeen(H, e, 3, NOW), 3)
        self.assertLess(H.Volatility(H, e, 7, NOW), 0.2)
        self.assertEqual(e.last, 105)
        # Keeps the lowest price of the day.
        H.Record(H, "Forever Alliance", 1, 95, NOW)
        H.Record(H, "Forever Alliance", 1, 99, NOW)
        self.assertEqual(e.days[100], 95)
        self.db.settings.historyDays = 2
        H.Prune(H, NOW)
        self.assertEqual(sorted(to_py(e.days).keys()), [99, 100])

    def test_sell_price(self):
        P = self.apg.Profit
        self.record(1, [100] * 7, second=150)
        e = self.apg.History.Get(self.apg.History, "Forever Alliance", 1)
        # Buying the cheapest: the floor becomes the next listing, but never above the median.
        price, basis = P.SellPrice(P, e, NOW, True)
        self.assertEqual((price, basis), (100, "7-day median"))
        e.second = 90
        self.assertEqual(P.SellPrice(P, e, NOW, True), (90, "next listing"))
        self.assertAlmostEqual(P.Net(P, 100, 10, 0.05), 950)

    def test_confidence(self):
        P = self.apg.Profit
        self.record(1, [100] * 7)
        e = self.apg.History.Get(self.apg.History, "Forever Alliance", 1)
        score, reasons = P.Confidence(P, e, NOW)
        self.assertEqual(score, 1)
        score, reasons = P.Confidence(P, e, NOW + 2 * DAY, 0.2)
        self.assertLess(score, 0.5)
        self.assertIn("only 20% of your listings sold", to_py(reasons))


class StrategyTests(EngineTestCase):
    def find(self, name, **extra):
        S = self.apg.Strategies
        return [to_py(o) for o in to_py(S[name](self.ctx(**extra)))]

    def test_snipe(self):
        listings = self.lua.eval("{ { itemID = 4, unit = 100, qty = 1 }, { itemID = 4, unit = 150, qty = 1 }, { itemID = 1, unit = 20, qty = 5 } }")
        found = self.find("snipe", listings=listings)
        self.assertEqual(len(found), 1)
        o = found[0]
        self.assertEqual((o["itemID"], o["qty"], o["cost"], o["revenue"], o["profit"]), (4, 2, 250, 600, 350))

    def test_underpriced(self):
        self.record(3, [1000] * 6 + [500], second=950, low_qty=4)
        found = self.find("underpriced")
        self.assertEqual(len(found), 1)
        o = found[0]
        self.assertEqual(o["qty"], 4)
        self.assertEqual(o["sellUnit"], 950)
        self.assertAlmostEqual(o["profit"], 950 * 4 * 0.95 - 2000)

    def test_vendor_flip_uses_learned_vendor(self):
        self.db.vendors = self.lua.eval("{ [6] = { price = 10, per = 1, vendor = 'Bob', zone = 'Goldshire' } }")
        self.record(6, [60] * 7)
        found = self.find("vendorFlip")
        o = found[0]
        self.assertEqual(o["qty"], 20)
        self.assertAlmostEqual(o["profit"], 60 * 20 * 0.95 - 200)
        self.assertIn("Bob (Goldshire)", o["action"])

    def test_craft(self):
        self.db.recipes = self.lua.eval("""{ [100] = { id = 100, name = 'Smelt Copper', profession = 'Mining',
            reagents = { { item = 2, count = 1 } }, creates = { item = 3, min = 1, max = 1 } } }""")
        self.record(2, [50] * 7)
        self.record(3, [200] * 7)
        craft = self.db.settings.craft
        # "My recipes" (the default): only what this character knows.
        self.assertEqual(self.find("craft"), [])
        self.apg.Professions.Known(self.apg.Professions)[100] = True
        o = self.find("craft")[0]
        # Sold on the AH: a batch of about what sold this week (one fewer listed each day).
        self.assertEqual(o["qty"], 6)
        self.assertEqual(o["buyUnit"], 50)
        self.assertAlmostEqual(o["profit"], 200 * 6 * 0.95 - 50 * 6)
        # Hiding the profession hides it; "all recipes" ignores what you know.
        craft.hide.Mining = True
        self.assertEqual(self.find("craft"), [])
        craft.hide.Mining = None
        craft.mine = False
        self.apg.Professions.Known(self.apg.Professions)[100] = None
        self.assertEqual(len(self.find("craft")), 1)

    def test_disenchant(self):
        self.record(5, [100] * 7)          # boots, ilvl 22
        self.record(10940, [100] * 7)      # strange dust
        self.record(10998, [500] * 7)      # lesser astral essence
        self.record(10978, [300] * 7)      # small glimmering shard
        o = self.find("disenchant")[0]
        expected = 0.75 * 5 * 100 + 0.15 * 1.5 * 500 + 0.10 * 1 * 300
        self.assertAlmostEqual(o["sellUnit"], expected)
        self.assertAlmostEqual(o["profit"], expected * 0.95 - 100)

    def test_disenchant_weapons_swap_dust_and_essence(self):
        D = self.apg.Disenchant
        sword = self.lua.eval("{ quality = 2, ilvl = 22, classID = 2 }")
        chances = {r["item"]: r["chance"] for r in to_py(D.Results(D, sword))}
        self.assertEqual(chances[10940], 0.20)
        self.assertEqual(chances[10998], 0.75)
        self.assertIsNone(D.Value(D, sword, lambda item: None))

    def test_faction_gap(self):
        self.record(1, [100] * 7)
        self.record(1, [400] * 7, key="Forever Neutral")
        o = self.find("factionGap")[0]
        self.assertAlmostEqual(o["profit"], 400 * 0.85 - 100)
        self.assertEqual(o["sellWhere"], "neutral")

    def test_find_all_sorted_and_filtered(self):
        listings = self.lua.eval("{ { itemID = 4, unit = 100, qty = 1 }, { itemID = 5, unit = 150, qty = 1 } }")
        S = self.apg.Strategies
        found = [to_py(o) for o in to_py(S.FindAll(S, self.ctx(listings=listings)))]
        self.assertEqual([o["itemID"] for o in found], [4])  # boots: 50c profit, under the 1s minimum


class PlannerLedgerTests(EngineTestCase):
    def test_planner_budget_slots_and_one_per_item(self):
        opps = self.lua.eval("""{
            { itemID = 1, cost = 100, profit = 100, slots = 1, confidence = 1 },
            { itemID = 1, cost = 50, profit = 10, slots = 1, confidence = 1 },
            { itemID = 2, cost = 900, profit = 300, slots = 1, confidence = 1 },
            { itemID = 3, cost = 200, profit = 100, slots = 2, confidence = 1 },
        }""")
        P = self.apg.Planner
        picks, total = P.Plan(P, opps, 1000, 2)
        self.assertEqual([p["itemID"] for p in to_py(picks)], [1, 2])  # item 3 needs too many slots
        self.assertEqual(to_py(total), {"cost": 1000, "profit": 400, "slots": 2})
        picks, total = P.Plan(P, opps, 1000, None)
        self.assertEqual(sorted(p["itemID"] for p in to_py(picks)), [1, 3])

    def test_ledger_fifo_untracked_and_speed(self):
        L = self.apg.Ledger
        L.Buy(L, 1, 10, 100, "snipe", NOW)
        L.Buy(L, 1, 10, 300, "underpriced", NOW)
        L.Sell(L, 1, 15, 600, "ah", NOW)
        L.Sell(L, 1, 10, 400, "ah", NOW)  # 5 matched, 5 untracked
        by, total = L.Summary(L, 0)
        by, total = to_py(by), to_py(total)
        self.assertAlmostEqual(by["snipe"]["profit"], 400 - 100)
        self.assertAlmostEqual(by["underpriced"]["profit"], 200 + 200 - 300)
        self.assertAlmostEqual(total["untracked"], 200)
        self.assertEqual(total["holding"], 0)
        L.Listing(L, 1, "sold")
        self.assertIsNone(L.SellThrough(L, 1))
        L.Listing(L, 1, "expired")
        self.assertEqual(L.SellThrough(L, 1), 0.5)


class AdapterTests(EngineTestCase):
    def test_scan_aggregates_and_finds_snipes(self):
        S = self.apg.Scan
        agg = self.lua.table()
        for item, unit, count in [(4, 100, 1), (4, 120, 1), (4, 90, 2), (1, 10, 20), (1, 10, 5)]:
            S.Add(S, agg, item, None, unit, count)
        a = to_py(agg[4])
        self.assertEqual((a["low"], a["lowQty"], a["second"], a["qty"]), (90, 2, 100, 4))
        self.assertEqual(to_py(agg[1])["lowQty"], 25)
        S.Finish(S, agg, NOW)
        e = self.apg.History.Get(self.apg.History, "Forever Alliance", 4)
        self.assertEqual(e.last, 90)
        snipes = [to_py(o) for o in to_py(self.apg.opportunities) if o["strategy"] == "snipe"]
        self.assertEqual(len(snipes), 1)
        self.assertEqual(snipes[0]["qty"], 4)  # all three sword listings are under 300c

    def test_scan_reads_replicate_listings(self):
        self.lua.execute("""
            C_AuctionHouse = {
              GetNumReplicateItems = function() return 2 end,
              GetReplicateItemInfo = function(i)
                return "Green Sword", 0, 1, 2, true, 20, 0, 0, 0, 100 + i, 0, false, nil, "x", "x", 0, 4, true
              end,
            }
        """)
        self.db.lastScan = None
        self.apg.Scan.Start(self.apg.Scan)
        self.assertEqual(self.db.lastScan["items"], 1)
        self.assertEqual(self.db.names["Green Sword"], 4)

    def test_browse_results_become_history_and_snipes(self):
        # Forever's shape (probe, Dec 5, 2026): {itemKey, minPrice, totalQuantity, containsOwnerItem}
        self.lua.execute("""
            C_AuctionHouse = {
              GetBrowseResults = function()
                return {
                  { itemKey = { itemID = 4, itemLevel = 22 }, minPrice = 150, totalQuantity = 2 },
                  { itemKey = { itemID = 4, itemLevel = 25 }, minPrice = 280, totalQuantity = 1 },
                  { itemKey = { itemID = 1 }, minPrice = 30, totalQuantity = 19 },
                  { itemKey = { itemID = 2 }, minPrice = SECRET, totalQuantity = 5 },
                }
              end,
            }
        """)
        S = self.apg.Scan
        S.OnBrowse(S)  # C_Timer runs at once in the stub
        e = self.apg.History.Get(self.apg.History, "Forever Alliance", 4)
        self.assertEqual((e.last, e.qty), (150, 3))
        self.assertIsNone(self.apg.History.Get(self.apg.History, "Forever Alliance", 2))
        self.assertEqual(self.db.browse["items"], 2)
        snipes = [to_py(o) for o in to_py(self.apg.opportunities) if o["strategy"] == "snipe"]
        self.assertEqual([s["itemID"] for s in snipes], [4])  # 150c < 300c vendor price

    def test_market_key_from_auctionator_when_realm_is_blank(self):
        M = self.apg.Market
        self.lua.execute("""
            GetRealmName = function() return "" end
            AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, ["PvP Alliance"] = {}, ["PvP Horde"] = {} }
        """)
        self.assertEqual(M.Key(M, "faction"), "PvP Alliance")
        self.assertEqual(M.Key(M, "neutral"), "PvP Neutral")
        self.lua.execute('AUCTIONATOR_PRICE_DATABASE = { ["PvP Alliance"] = {}, ["Normal Alliance"] = {} }')
        self.assertEqual(M.Key(M, "faction"), "Forever Alliance")
        self.lua.execute("AUCTIONATOR_PRICE_DATABASE = nil")
        self.assertEqual(M.Key(M, "faction"), "Forever Alliance")

    def test_merchant_learns_and_records_vendor_sales(self):
        self.lua.execute("""
            GetMerchantNumItems = function() return 1 end
            GetMerchantItemID = function() return 6 end
            GetMerchantItemInfo = function() return "Coarse Thread", 0, 10, 1, -1, true, true, false end
            BUYBACK = {}
            GetNumBuybackItems = function() return #BUYBACK end
            GetBuybackItemInfo = function(i) return "x", 0, BUYBACK[i].price, BUYBACK[i].qty end
            GetBuybackItemLink = function(i) return "|Hitem:" .. BUYBACK[i].id .. ":|h" end
        """)
        self.lua.globals().FIRE("MERCHANT_SHOW")
        v = to_py(self.db.vendors[6])
        self.assertEqual((v["price"], v["per"], v["vendor"]), (10, 1, "Vendor Bob"))
        self.assertNotIn("limited", v)
        L = self.apg.Ledger
        L.Buy(L, 4, 1, 100, "snipe", NOW)
        self.lua.execute("BUYBACK = { { id = 4, price = 300, qty = 1 }, { id = 1, price = 13, qty = 1 } }")
        self.lua.globals().FIRE("MERCHANT_CLOSED")
        by, _ = L.Summary(L, 0)
        self.assertEqual(to_py(by)["snipe"]["profit"], 200)
        sells = [e for e in to_py(L.Data(L).entries) if e["kind"] == "sell"]
        self.assertEqual(len(sells), 1)  # the Linen Cloth wasn't bought to flip

    def test_mail_reads_each_invoice_once(self):
        self.assertEqual(self.apg.Mail.subjectPattern("Auction expired: %s"), "^Auction expired: (.+)$")
        self.lua.execute("""
            AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
            MAILS = {
              { subject = "Auction successful: Copper Bar", invoice = { "seller", "Copper Bar", "Buyer", 1000, 1000, 10, 50, 0, 0, 0, 5 } },
              { subject = "Auction expired: Copper Bar" },
            }
            GetInboxNumItems = function() return #MAILS end
            GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", MAILS[i].subject, 0, 0, 29.5 end
            GetInboxInvoiceInfo = function(i) if MAILS[i].invoice then return unpack(MAILS[i].invoice) end end
        """)
        self.apg.Items.Learn(self.apg.Items, "Copper Bar", 3)
        L = self.apg.Ledger
        L.Buy(L, 3, 5, 500, "craft", NOW)
        M = self.apg.Mail
        self.assertEqual(M.ReadInbox(M, NOW), 2)
        self.assertEqual(M.ReadInbox(M, NOW + 600), 0)
        by, _ = L.Summary(L, 0)
        self.assertEqual(to_py(by)["craft"]["profit"], 950 - 500)
        self.assertEqual(to_py(L.Data(L).speed[3]), {"sold": 1, "expired": 1})

    def test_professions_modern(self):
        self.lua.execute("""
            C_TradeSkillUI = {
              GetAllRecipeIDs = function() return { 100, 101 } end,
              GetBaseProfessionInfo = function() return { professionName = "Mining" } end,
              GetRecipeInfo = function(id) return { name = "Smelt Copper", learned = id == 100 } end,
              GetRecipeSchematic = function(id)
                return { outputItemID = 3, quantityMin = 1, quantityMax = 1,
                  reagentSlotSchematics = { { reagentType = 1, quantityRequired = 1, reagents = { { itemID = 2 } } } } }
              end,
            }
        """)
        P = self.apg.Professions
        self.assertEqual(P.Read(P), 1)
        r = to_py(self.db.recipes[100])
        self.assertEqual(r["reagents"], [{"item": 2, "count": 1}])
        self.assertEqual(r["creates"], {"item": 3, "min": 1, "max": 1})
        self.assertTrue(P.Known(P)[100])
        # Someone else's window (a chat link) adds recipes but doesn't mark them yours.
        self.lua.execute("C_TradeSkillUI.IsTradeSkillLinked = function() return true end")
        P.Known(P)[100] = None
        self.assertEqual(P.Read(P), 1)
        self.assertIsNone(P.Known(P)[100])
        # Old shared list is dropped on load.
        self.db.known = self.lua.eval("{ [5] = true }")
        for fn in self.lua.eval("function(t) local out = {} for _, f in ipairs(t) do out[#out+1] = f end return out end")(self.apg.onLoad).values():
            fn()
        self.assertIsNone(self.db.known)


class UITests(EngineTestCase):
    def test_panel_builds_and_refreshes_every_tab(self):
        self.lua.execute("time = function() return %d end" % NOW)
        self.record(3, [1000] * 6 + [500], second=950, low_qty=4)
        self.apg.Ledger.Buy(self.apg.Ledger, 3, 1, 500, "underpriced", NOW)
        self.apg.Ledger.Sell(self.apg.Ledger, 3, 1, 900, "ah", NOW)
        P = self.apg.Panel
        self.lua.globals().SlashCmdList.AUCTIONATORPROFITGUIDE("")
        self.assertTrue(P.frame.IsShown(P.frame))
        for tab in to_py(P.TABS):
            P.filter = tab["key"]
            P.Refresh(P)
            tip = to_py(tab["tip"])
            self.assertGreaterEqual(len(tip), 2, tab["key"])  # every tab explains itself
        self.run_lua("for _, t in ipairs(APG.Panel.TABS) do APG.Panel:ShowHelp(APG.Panel.tabs[t.key], t.tip) end")
        # The Craft tab's filter menu builds and its entries work.
        self.run_lua("""
            APG.Panel.filter = "craft"; APG.Panel:Refresh()
            local entries = APG.Panel:CraftFilterEntries()
            APG.Panel:ShowMenu(APG.Panel.filterButton, entries)
            entries[3].onClick()
        """)
        self.assertFalse(self.db.settings.craft.mine)
        self.assertEqual(P.CraftFilterLabel(P), "Filter: All")
        row = to_py(P.RowData(P, self.apg.opportunities[1]))
        self.assertEqual(row["name"], "Copper Bar x4")
        self.assertEqual(row["strategy"], "Underpriced")
        for tab in ("ledger", "gather"):
            P.filter = tab
            for view in to_py(P.VIEWS[tab]):
                P.view[tab] = view["key"]
                P.Refresh(P)
        summary = to_py(P.LedgerSummary(P, NOW))
        profit = to_py(summary["rows"][0]["cells"])
        self.assertEqual((profit["each"], profit["profit"]), ("4s", "4s"))  # sold for 900 net, bought for 500
        names = [to_py(r["cells"]).get("name", "") for r in to_py(P.LedgerStrategies(P)["rows"])]
        self.assertTrue(any("Underpriced" in n for n in names))
        items = [to_py(r["cells"]).get("name", "") for r in to_py(P.LedgerItems(P)["rows"])]
        self.assertTrue(any("Best items" in n for n in items))
        self.assertEqual(P.RowData(P, self.apg.opportunities[1])["total"], "20s")

    def test_ledger_fees_stock_restock_and_goal(self):
        L, A = self.apg.Ledger, self.apg
        # A listing posted then expired costs its deposit.
        L.Posted(L, 3, 1, 25, "faction", NOW - 3600)
        L.Listing(L, 3, "expired", NOW)
        _, total = L.Summary(L, 0)
        self.assertEqual((total["deposit"], total["profit"]), (25, -25))
        # Two quick profitable sales of item 1 -> restock; a sale's AH cut is a fee by house.
        for k in range(2):
            L.Buy(L, 1, 1, 100, "vendorFlip", NOW - 7200)
            L.Listing(L, 1, "sold", NOW)
            L.Sell(L, 1, 1, 300, "ah", NOW)
        L.Fee(L, "cut", 50, 1, "neutral", NOW)
        _, total = L.Summary(L, 0)
        self.assertEqual(total["cutBy"]["neutral"], 50)
        self.assertEqual(total["sales"], 2)
        self.assertEqual(to_py(L.Data(L)["speedBy"]["vendorFlip"])["sold"], 2)
        restock = to_py(L.Restock(L, 0))
        self.assertEqual(restock[0]["item"], 1)
        self.assertEqual(to_py(L.Daily(L, 7, NOW))[6], 400 - 25)
        # Stock: held 4 days, worth less than vendor -> vendor it.
        L.Buy(L, 4, 1, 100, "underpriced", NOW - 4 * DAY)
        stock = to_py(self.apg.Panel.StockRows(self.apg.Panel, NOW))
        self.assertEqual(stock[0]["advice"], "Vendor it")
        self.assertEqual(L.Advice(100, 150, None, 1), "Fresh")
        self.assertEqual(L.Advice(100, 150, None, 5), "Relist")
        self.assertEqual(L.Advice(100, 50, None, 5), "Relist (loss)")
        self.assertEqual(L.Advice(100, None, None, 5), "Hold")
        # Weekly goal
        self.assertEqual(A.ParseMoney(A, "12g 50s"), 125000)
        self.assertEqual(A.ParseMoney(A, "3"), 30000)
        self.assertIsNone(A.ParseMoney(A, "abc"))
        self.lua.globals().SlashCmdList.AUCTIONATORPROFITGUIDE("goal 1g")
        goal = self.apg.Panel.Goal(self.apg.Panel, NOW)
        self.assertEqual(goal[0], 10000)
        self.assertEqual(A.Money(A, 1234567, True), "123g 45s")

    def test_tooltip_lines(self):
        self.lua.execute("time = function() return %d end" % NOW)
        self.record(1, [100] * 7)
        lines = [tuple(to_py(l)) for l in to_py(self.apg.Tooltip.Lines(self.apg.Tooltip, 1, NOW))]
        self.assertIn(("Usual price (7 days)", "1s"), lines)
        self.assertIn(("Price swings", "steady"), lines)


class DemandTests(EngineTestCase):
    def test_sales_signs_and_noise_filter(self):
        H, S = self.apg.History, self.apg.Strategies
        key = "Forever Alliance"
        # Item 3: listings vanish (10 -> 7), so it sells. Item 1: the same 5 sit for 3 days.
        H.Record(H, key, 3, 100, NOW - 3 * DAY, None, None, 10)
        H.Record(H, key, 3, 100, NOW - 1 * DAY, None, None, 7)
        H.Record(H, key, 1, 100, NOW - 3 * DAY, None, None, 5)
        H.Record(H, key, 1, 100, NOW, None, None, 5)
        d3 = to_py(H.Demand(H, H.Get(H, key, 3), NOW))
        d1 = to_py(H.Demand(H, H.Get(H, key, 1), NOW))
        self.assertEqual(d3["sold"], 3)
        self.assertEqual(d1["sold"], 0)
        self.assertAlmostEqual(d1["still"], 3)  # price and quantity unchanged since the first scan
        conf, reasons = self.apg.Profit.Confidence(self.apg.Profit, H.Get(H, key, 1), NOW)
        self.assertTrue(any("no sales seen" in r for r in to_py(reasons)))
        # The filter hides the dead one, keeps the live one.
        ctx = self.ctx()
        dead = self.lua.eval("{ itemID = 1, sellWhere = 'ah', strategy = 'vendorFlip', confidence = 0.9 }")
        live = self.lua.eval("{ itemID = 3, sellWhere = 'ah', strategy = 'vendorFlip', confidence = 0.9 }")
        S.Demand(ctx, dead)
        S.Demand(ctx, live)
        noise = self.lua.eval("{ hideDead = true, minSure = 0 }")
        self.assertFalse(S.Keep(dead, noise))
        self.assertTrue(S.Keep(live, noise))
        noise.minSure = 0.95
        self.assertFalse(S.Keep(live, noise))


class JunkTests(EngineTestCase):
    def test_greys_are_vendor_only(self):
        self.record(7, [87] * 7)  # a grey listed on the AH above its 81c vendor price
        unit, where = self.apg.Farm.UnitValue(self.apg.Farm, 7)
        self.assertEqual((unit, where), (81, "vendor"))
        ids = [to_py(o)["itemID"] for o in to_py(self.apg.Analyze.Run(self.apg.Analyze, NOW))]
        self.assertNotIn(7, ids)
        # Buying a grey below its vendor price is still a snipe (it sells to a vendor).
        self.apg.Analyze.listings = self.lua.eval("{ { itemID = 7, unit = 20, qty = 10 } }")
        snipes = [to_py(o) for o in to_py(self.apg.Analyze.Run(self.apg.Analyze, NOW)) if o["strategy"] == "snipe"]
        self.assertEqual(snipes[0]["itemID"], 7)


class DemandValueTests(EngineTestCase):
    def test_new_and_slow_items_in_farm_values(self):
        F, H = self.apg.Farm, self.apg.History
        key = "Forever Alliance"
        # Green Boots (item 5, vendor 200c): seen once today -> AH price, but "new".
        H.Record(H, key, 5, 1000, NOW, None, None, 3)
        self.assertEqual(tuple(F.UnitValue(F, 5)), (950, "ah", "new"))
        # Three days later, same 3 listings, none gone -> slow, counted at the vendor price.
        H.Record(H, key, 5, 1000, NOW + 3 * DAY, None, None, 3)
        self.lua.execute("time = function() return %d end" % (NOW + 3 * DAY))
        self.assertEqual(tuple(F.UnitValue(F, 5)), (200, "vendor", "slow"))
        # One disappears -> it sells: full AH value, no note.
        H.Record(H, key, 5, 1000, NOW + 3 * DAY + 60, None, None, 2)
        self.assertEqual(tuple(F.UnitValue(F, 5))[:2], (950, "ah"))


class APITests(EngineTestCase):
    def test_item_value_api(self):
        api = self.lua.globals().AuctionatorProfitGuideAPI
        self.assertEqual(api.version, 1)
        self.record(4, [1000] * 3)
        self.assertEqual(tuple(api.ItemValue(4))[:2], (950, "ah"))
        self.assertEqual(tuple(api.ItemValue(7))[:2], (81, "vendor"))  # a grey
        self.assertIsNone(api.ItemValue("x"))


class DungeonTests(EngineTestCase):
    def test_dungeons_view(self):
        P = self.apg.Panel
        rows = to_py(P.GatherDungeons(P)["rows"])
        self.assertIn("Adventure Guide Forever", to_py(rows[0]["cells"])["name"])
        self.lua.execute("""
            OPENED = nil
            UnitLevel = function() return 20 end
            AdventureGuideForeverAPI = {
              Instances = function() return {
                { key = "dm", name = "The Deadmines", minLevel = 17, maxLevel = 26 },
                { key = "sm", name = "Scarlet Monastery", minLevel = 30, maxLevel = 40 },
              } end,
              LootValue = function(key)
                return { total = key == "dm" and 5000 or 9000, pending = 0,
                  bosses = { { name = "Boss", value = 5000 } } }
              end,
              Open = function(key) OPENED = key end,
            }""")
        self.db.farm = self.lua.eval("{ sessions = { { zone = 'The Deadmines', value = 7000, start = 0, stop = 600, items = {} } }, seen = {} }")
        rows = to_py(P.GatherDungeons(P)["rows"])
        names = [to_py(r["cells"])["name"] for r in rows]
        self.assertEqual(names, ["Scarlet Monastery", "The Deadmines"])  # most valuable first
        dm = to_py(rows[1]["cells"])
        self.assertEqual((dm["total"], dm["profit"], dm["confidence"]), ("50s", "70s", "1"))
        self.assertEqual(rows[0]["color"], "dim")  # level 30-40, you're 20
        rows[1]["onClick"]()
        self.assertEqual(self.lua.globals().OPENED, "dm")


class SortTests(EngineTestCase):
    def test_sort_rows_and_header_clicks(self):
        P = self.apg.Panel
        rows = self.lua.eval("{ { n = 'b', v = 2 }, { n = 'a', v = 3 }, { n = 'c', v = 1 } }")
        getters = self.lua.eval("{ name = function(r) return r.n end, total = function(r) return r.v end }")
        P.SortRows(P, "test", rows, getters, "total")
        self.assertEqual([to_py(r)["v"] for r in to_py(rows)], [3, 2, 1])
        P.sortBy["test"] = self.lua.eval("{ key = 'name', desc = false }")
        P.SortRows(P, "test", rows, getters, "total")
        self.assertEqual([to_py(r)["n"] for r in to_py(rows)], ["a", "b", "c"])
        # Clicking a header on an opportunity tab sorts; clicking again flips it.
        self.lua.globals().SlashCmdList.AUCTIONATORPROFITGUIDE("")
        P.filter = "all"
        P.SortBy(P, "profit")
        self.assertTrue(P.sortBy["all"]["desc"])
        P.SortBy(P, "profit")
        self.assertFalse(P.sortBy["all"]["desc"])
        P.SortBy(P, "name")
        self.assertFalse(P.sortBy["all"]["desc"])  # names start A to Z
        # Views other than the session report don't sort.
        P.filter = "ledger"
        self.assertIsNone(P.SortContext(P))


class FarmTests(EngineTestCase):
    def test_session_loot_coin_and_gold_per_hour(self):
        F = self.apg.Farm
        self.record(1, [100] * 3)  # Linen Cloth sells for 100c (95c after the cut)
        self.lua.execute("""
            MONEY = 1000
            GetMoney = function() return MONEY end
            GetNumLootItems = function() return 2 end
            GetLootSlotLink = function(slot) if slot == 1 then return "|Hitem:1::|h[Linen Cloth]|h" end end
            GetLootSlotInfo = function(slot) return 0, "Linen Cloth", 4 end
        """)
        F.Start(F, NOW)
        self.assertIsNotNone(F.Current(F))
        fire = self.lua.globals().FIRE
        fire("LOOT_READY")
        self.lua.execute("MONEY = 1250")
        fire("LOOT_SLOT_CLEARED", 1)
        fire("LOOT_SLOT_CLEARED", 2)  # the coin slot: no item
        fire("LOOT_CLOSED")
        s = F.Current(F)
        self.assertEqual((s["items"][1], s["coin"]), (4, 250))
        self.assertEqual(to_py(self.db.farm.seen[1])["count"], 4)
        T = self.apg.FarmTracker
        title, line1, line2 = T.Lines(T, NOW + 1800)
        self.assertIn("Farming", title)
        self.assertIn("an hour", line2)
        T.Update(T)
        self.assertTrue(T.frame.IsShown(T.frame))
        done = F.Stop(F, NOW + 1800)
        T.Update(T)
        self.assertFalse(T.frame.IsShown(T.frame))
        self.assertEqual(round(to_py(done["prices"][1])["unit"]), 95)
        # The finished session's report, and History rows that reopen it.
        P = self.apg.Panel
        T.ShowReport(T, 1)
        report = to_py(P.GatherSession(P, NOW + 3600))
        texts = [to_py(r["cells"]).get("name", "") for r in report["rows"]]
        self.assertTrue(any("Session report" in t for t in texts))
        self.assertTrue(any("Linen Cloth x4" in t for t in texts))
        cells = [to_py(r["cells"]) for r in report["rows"]]
        total = next(c for c in cells if "Total" in c.get("name", ""))
        self.assertEqual((total["total"], total["profit"]), ("6s 30c", "3s 2c"))
        history = P.GatherHistory(P)
        clickable = [r for r in to_py(history["rows"]) if r.get("onClick") is not None]
        self.assertEqual(len(clickable), 1)
        P.farmSession = None
        clickable[0]["onClick"]()
        self.assertEqual(P.farmSession, 1)
        st = to_py(F.Stats(F, done))
        self.assertAlmostEqual(st["value"], 4 * 95 + 250)
        self.assertAlmostEqual(st["perHour"], (4 * 95 + 250) * 2)
        self.assertAlmostEqual(st["vendor"], 4 * 13 + 250)  # Linen Cloth's vendor price is 13c
        self.assertAlmostEqual(st["vendorPerHour"], (4 * 13 + 250) * 2)
        self.assertIsNone(F.Current(F))
        self.assertEqual(len(to_py(F.Zones(F))), 1)
        # Loot outside a session isn't counted.
        F.Loot(F, 1, 5)
        self.assertEqual(to_py(self.db.farm.seen[1])["count"], 4)

    def test_worth_farming_and_raw_or_craft(self):
        F = self.apg.Farm
        self.lua.execute("""
            GetProfessions = function() return 1, nil end
            GetProfessionInfo = function() return "Skinning", 0, 120 end
        """)
        self.record(2318, [50] * 3)   # Light Leather
        self.record(4234, [500] * 3)  # Heavy Leather (needs 150)
        rows = to_py(F.WorthFarming(F))
        first = rows[0]
        self.assertEqual((first["item"], first["canGather"]), (2318, True))
        heavy = next(r for r in rows if r["item"] == 4234)
        self.assertFalse(heavy["canGather"])
        self.assertTrue(all(r["profession"] == "Skinning" for r in rows))
        # A known recipe turning 2 Light Leather + 1 Coarse Thread into item 5 (sells 400c).
        self.db.recipes = self.lua.eval("""{ [7] = { id = 7, name = 'Boots', profession = 'Leatherworking',
            reagents = { { item = 2318, count = 2 }, { item = 6, count = 1 } }, creates = { item = 5, min = 1, max = 1 } } }""")
        self.apg.Professions.Known(self.apg.Professions)[7] = True
        self.record(6, [10] * 3)
        self.record(5, [400] * 3)
        best = to_py(F.RawOrCraft(F))[0]
        self.assertEqual(best["item"], 2318)
        self.assertAlmostEqual(best["crafted"], (400 * 0.95 - 10) / 2)
        self.assertAlmostEqual(best["raw"], 50 * 0.95)


class ResetTests(EngineTestCase):
    def test_reset_plan_picks_the_best_buyout(self):
        rows = self.lua.eval("{ { unit = 100, qty = 2 }, { unit = 120, qty = 3 }, { unit = 400, qty = 5 } }")
        plan = to_py(self.apg.Strategies.ResetPlan(rows, 300, 0.05, 0))
        self.assertEqual((plan["count"], plan["units"], plan["cost"], plan["relist"], plan["floor"]), (2, 5, 560, 300, 400))
        self.assertAlmostEqual(plan["profit"], 300 * 5 * 0.95 - 560)
        # Nothing below the usual price: no plan.
        rows = self.lua.eval("{ { unit = 300, qty = 2 } }")
        self.assertIsNone(self.apg.Strategies.ResetPlan(rows, 300, 0.05, 0))

    def test_reset_guessed_then_exact(self):
        self.record(3, [1000] * 6 + [500], low_qty=4)
        S = self.apg.Strategies
        found = [to_py(o) for o in to_py(S.reset(self.ctx(ladders=self.lua.eval("{}"))))]
        self.assertEqual(len(found), 1)
        o = found[0]
        self.assertEqual((o["qty"], o["cost"], o["sellUnit"]), (10, 500 * 4 + 750 * 6, 1000))
        self.assertIsNone(o.get("exact"))
        self.assertTrue(any("guess" in r for r in to_py(o["reasons"])))
        ladders = self.lua.eval("{ [3] = { t = %d, rows = { { unit = 500, qty = 2 }, { unit = 900, qty = 1 }, { unit = 2000, qty = 5 } } } }" % NOW)
        o = to_py(to_py(S.reset(self.ctx(ladders=ladders)))[0])
        self.assertTrue(o["exact"])
        self.assertEqual((o["qty"], o["cost"], o["sellUnit"], o["floor"]), (3, 1900, 1000, 2000))
        self.assertIn("under", o["action"])
        # An old ladder falls back to the guess.
        old = self.lua.eval("{ [3] = { t = %d, rows = { { unit = 500, qty = 2 } } } }" % (NOW - 3600))
        self.assertIsNone(to_py(to_py(S.reset(self.ctx(ladders=old)))[0]).get("exact"))

    def test_reset_skips_items_that_dont_sell(self):
        for day in range(94, 101):  # same 10 listed every day: no sales
            price = 500 if day == 100 else 1000
            self.apg.History.Record(self.apg.History, "Forever Alliance", 3, price, day * DAY + 3600, None, 4, 10)
        self.assertEqual(len(to_py(self.apg.Strategies.reset(self.ctx()))), 0)

    def test_search_results_become_ladders(self):
        self.lua.execute("""
            C_AuctionHouse = {
              GetNumCommoditySearchResults = function(id) return 3 end,
              GetCommoditySearchResultInfo = function(id, i)
                return ({ { unitPrice = 50, quantity = 10, numOwnerItems = 10 },
                          { unitPrice = 30, quantity = 5, numOwnerItems = 0 },
                          { unitPrice = 70, quantity = 4, numOwnerItems = 1 } })[i]
              end,
              GetNumItemSearchResults = function(key) return 2 end,
              GetItemSearchResultInfo = function(key, i)
                return ({ { quantity = 1, buyoutAmount = 900 },
                          { quantity = 1, buyoutAmount = 500, containsOwnerItem = true } })[i]
              end,
            }
        """)
        g = self.lua.globals()
        g.FIRE("COMMODITY_SEARCH_RESULTS_UPDATED", 1)
        rows = to_py(self.apg.Scan.ladders[1]["rows"])
        self.assertEqual([(to_py(r)["unit"], to_py(r)["qty"]) for r in rows], [(30, 5), (70, 3)])
        g.FIRE("ITEM_SEARCH_RESULTS_UPDATED", self.lua.eval("{ itemID = 4 }"))
        rows = to_py(self.apg.Scan.ladders[4]["rows"])
        self.assertEqual([(to_py(r)["unit"], to_py(r)["qty"]) for r in rows], [(900, 1)])


class CraftLedgerTests(EngineTestCase):
    def setUp(self):
        super().setUp()
        # Smelt Copper: 2 Copper Ore -> 1 Copper Bar. You know it.
        self.run_lua("""
            APG.db.recipes = { [900] = { id = 900, name = "Smelt Copper", profession = "Mining",
                reagents = { { item = 2, count = 2 } }, creates = { item = 3, min = 1, max = 1 } } }
            APG.Professions:Known()[900] = true
        """)

    def entries(self):
        return [to_py(e) for e in to_py(self.db.ledger["entries"])]

    def test_materials_bought_crafted_and_sold(self):
        M, L = self.apg.Mail, self.apg.Ledger
        self.assertEqual(M.BuyStrategy(M, 2), "craft")  # a material of your recipe
        self.assertEqual(M.BuyStrategy(M, 4), "personal")  # gear for yourself: spending, not business
        L.Buy(L, 2, 10, 1000, "craft", NOW)
        g = self.lua.globals()
        g.FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 900)
        g.FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 900)
        g.FIRE("UNIT_SPELLCAST_SUCCEEDED", "party1", "cast-3", 900)  # not you
        g.FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", 133)  # not a recipe
        lots = self.db.ledger["lots"]
        self.assertEqual(lots[2][1]["qty"], 6)
        bars = [to_py(l) for l in to_py(lots[3])]
        self.assertEqual([(b["qty"], b["unit"], b["strategy"]) for b in bars], [(1, 200, "craft"), (1, 200, "craft")])
        L.Sell(L, 3, 2, 600, "ah", NOW + 60)
        sale = [e for e in self.entries() if e["kind"] == "sell"]
        self.assertEqual([(e["qty"], e["cost"], e["strategy"]) for e in sale], [(1, 200, "craft"), (1, 200, "craft")])

    def test_craft_with_unseen_materials_and_sales_from_before_tracking(self):
        L = self.apg.Ledger
        self.record(2, [50] * 3)  # Copper Ore at 50c
        # Crafted with ore we never saw bought: priced at today's ore price.
        self.apg.Professions.OnCast(self.apg.Professions, 900, NOW)
        lot = to_py(self.db.ledger["lots"][3][1])
        self.assertEqual((lot["unit"], lot["estimated"]), (100, True))
        # Bars made before tracking, sold now: counted as crafting at material cost.
        L.Sell(L, 3, 3, 900, "ah", NOW)
        sale = [e for e in self.entries() if e["kind"] == "sell"]
        self.assertEqual([(e["qty"], e["cost"], e["strategy"], e.get("estimated")) for e in sale],
                         [(1, 100, "craft", True), (2, 200, "craft", True)])
        # Something with no recipe stays untracked.
        L.Sell(L, 4, 1, 500, "ah", NOW)
        self.assertEqual(self.entries()[-1]["strategy"], "untracked")


    def test_sale_of_a_craft_never_recorded_uses_materials_gone_from_bags(self):
        L = self.apg.Ledger
        self.record(2, [50] * 3)  # Copper Ore at 50c today
        L.Buy(L, 2, 10, 1000, "craft", NOW - 3600)  # 100c each
        # The craft casts were missed; 6 ore are still in your bags, so 4 went into bars.
        self.lua.execute("C_Item.GetItemCount = function(id) return id == 2 and 6 or 0 end")
        L.Sell(L, 3, 2, 900, "ah", NOW)
        sale = self.entries()[-1]
        self.assertEqual((sale["cost"], sale["strategy"], sale.get("inferred"), sale.get("estimated")),
                         (400, "craft", True, None))
        self.assertEqual(self.db.ledger["lots"][2][1]["qty"], 6)
        # A third bar: no more ore gone from your bags, so it falls back to today's ore price.
        L.Sell(L, 3, 1, 450, "ah", NOW)
        sale = self.entries()[-1]
        self.assertEqual((sale["cost"], sale.get("inferred"), sale.get("estimated")), (100, None, True))
        crafted = to_py(L.Crafted(L, 0))
        self.assertEqual((crafted[0]["item"], crafted[0]["sold"], crafted[0]["cost"], crafted[0]["profit"]),
                         (3, 3, 500, 1350 - 500))
        # Ore you bought "for yourself" still becomes a material when you craft with it.
        L.Buy(L, 2, 4, 800, "personal", NOW)
        self.lua.execute("C_Item.GetItemCount = function(id) return 0 end")
        L.Sell(L, 3, 1, 450, "ah", NOW)
        sale = self.entries()[-1]
        self.assertEqual((sale["strategy"], sale.get("inferred")), ("craft", True))

    def test_partly_missing_materials_are_estimated(self):
        L = self.apg.Ledger
        self.record(2, [50] * 3)
        L.Buy(L, 2, 1, 100, "craft", NOW - 3600)
        self.lua.execute("C_Item.GetItemCount = function() return 0 end")
        L.Sell(L, 3, 1, 450, "ah", NOW)  # needs 2 ore: 1 bought (100c), 1 at today's 50c
        sale = self.entries()[-1]
        self.assertEqual((sale["cost"], sale.get("inferred"), sale.get("estimated")), (150, True, True))

    def test_vendor_sale_of_a_crafted_item(self):
        L, Mer = self.apg.Ledger, self.apg.Merchant
        L.Buy(L, 2, 2, 200, "craft", NOW - 3600)
        self.lua.execute("C_Item.GetItemCount = function() return 0 end")
        self.run_lua("APG.Merchant:RecordVendorSales({}, { { itemID = 3, price = 10, qty = 1 } }, ...)", NOW)
        sale = self.entries()[-1]
        self.assertEqual((sale["item"], sale["cost"], sale["where"]), (3, 200, "vendor"))


class SpendingTests(EngineTestCase):
    def entries(self):
        return [to_py(e) for e in to_py(self.db.ledger["entries"])]

    def test_every_purchase_counts_personal_stays_out_of_profit(self):
        L = self.apg.Ledger
        L.Buy(L, 4, 1, 5000, "personal", NOW)
        L.Buy(L, 1, 2, 100, "vendorFlip", NOW)
        L.Sell(L, 4, 1, 3000, "vendor", NOW)  # sold your old sword: not a business loss
        by, total = L.Summary(L, 0)
        total = to_py(total)
        self.assertEqual((total["spent"], total["personal"], total["profit"], total["sales"]), (100, 5000, 0, 0))
        self.assertEqual(to_py(by)["personal"]["profit"], -2000)
        self.assertEqual([r["item"] for r in to_py(L.Stock(L))], [1])
        self.assertEqual(to_py(L.Daily(L, 7, NOW))[6], 0)

    def test_vendor_purchases_and_money_drops(self):
        S, Mer, L = self.apg.Spending, self.apg.Merchant, self.apg.Ledger
        self.lua.execute("""
            GetMerchantItemID = function(i) return ({ 6, 4 })[i] end
            GetMerchantItemInfo = function(i)
              if i == 1 then return "Coarse Thread", 0, 10, 1, -1, true, true, false end
              return "Green Sword", 0, 5000, 1, -1, true, true, false
            end
        """)
        self.run_lua("""
            APG.db.recipes = { [901] = { id = 901, reagents = { { item = 6, count = 1 } }, creates = { item = 5, min = 1, max = 1 } } }
            APG.Professions:Known()[901] = true
        """)
        S.last = 100000
        S.Open(S, "merchant")
        Mer.OnBuy(Mer, 1, 5, NOW)   # 5 thread: a material
        Mer.OnBuy(Mer, 2, None, NOW)  # a sword for yourself
        self.assertIsNone(S.OnMoney(S, 100000 - 5050, NOW))  # both purchases, already recorded
        S.OnMoney(S, 100000 - 5050 - 700, NOW + 1)           # the rest: repairs
        S.Close(S, "merchant", NOW + 2)
        S.OnMoney(S, 94250 + 1000, NOW + 3)                  # income is not spending
        S.Open(S, "taxi"); S.Close(S, "taxi", NOW + 100)
        S.OnMoney(S, 95250 - 200, NOW + 103)                 # paid as the flight map closed
        S.Open(S, "auction")
        self.assertIsNone(S.OnMoney(S, 95050 - 900, NOW + 200))  # AH: from mail and postings
        S.Close(S, "auction", NOW + 201)
        S.OnMoney(S, 94150 - 50, NOW + 500)                  # no window: other
        buys = [(e["item"], e["copper"], e["strategy"]) for e in self.entries() if e["kind"] == "buy"]
        self.assertEqual(buys, [(6, 50, "craft"), (4, 5000, "personal")])
        spent = to_py(L.Spending(L, 0))
        self.assertEqual((spent["materials"], spent["personal"], spent["total"]), (50, 5000, 50 + 5000 + 700 + 200 + 50))
        self.assertEqual(spent["expenses"], {"repairs": 700, "flights": 200, "other": 50})
        _, total = L.Summary(L, 0)
        self.assertEqual(to_py(total)["expenses"], 950)

    def test_money_events_and_spending_view(self):
        g = self.lua.globals()
        self.lua.execute("MONEY = 5000; GetMoney = function() return MONEY end")
        g.FIRE("PLAYER_ENTERING_WORLD")
        g.FIRE("TRAINER_SHOW")
        self.lua.execute("MONEY = 4000")
        g.FIRE("PLAYER_MONEY")
        self.assertEqual(to_py(self.apg.Ledger.Spending(self.apg.Ledger, 0))["expenses"], {"training": 1000})
        P = self.apg.Panel
        rows = [to_py(r["cells"]) for r in to_py(P.LedgerSpending(P, NOW)["rows"])]
        self.assertTrue(any(r.get("name", "").strip() == "Training" and r["profit"] == "10s" for r in rows))
        self.assertTrue(any("Total spent" in r.get("name", "") for r in rows))

    def test_mail_records_personal_purchases(self):
        self.lua.execute("""
            MAILS = { { subject = "Auction won: Green Boots", invoice = { "buyer", "Green Boots", "Seller", 2500, 0, 0, 0, 0, 0, 0, 1 } } }
            GetInboxNumItems = function() return #MAILS end
            GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", MAILS[i].subject, 0, 0, 29.5 end
            GetInboxInvoiceInfo = function(i) return unpack(MAILS[i].invoice) end
        """)
        self.apg.Items.Learn(self.apg.Items, "Green Boots", 5)
        self.apg.Mail.ReadInbox(self.apg.Mail, NOW)
        e = self.entries()[-1]
        self.assertEqual((e["kind"], e["item"], e["copper"], e["strategy"]), ("buy", 5, 2500, "personal"))


class BuildDataTests(unittest.TestCase):
    def test_vendors_pick_cheapest_plain_gold(self):
        data = {"items": {"6": [
            {"name": "A", "cost": [12], "stack": 1, "stock": -1},
            {"name": "B", "cost": [100], "stack": 10, "stock": 3},
            {"name": "C", "cost": [1, 0, [[999, 1]]], "stack": 1},
            {"name": "D", "cost": "??"},
        ]}}
        out, problems = build_data.build_vendors(data)
        self.assertEqual(out, {6: {"price": 100, "per": 10, "limited": 3, "vendor": "B"}})
        self.assertEqual(len(problems), 1)

    def test_recipes(self):
        data = {"skills": {"186": {"profession": "Mining", "recipes": [
            {"id": 2657, "name": "Smelt Copper", "reagents": [[2770, 1]], "creates": [2840, 1, 1]},
            {"id": 7418, "name": "Enchant Bracer", "reagents": [[10940, 1]], "creates": None},
        ]}}}
        out, problems = build_data.build_recipes(data)
        self.assertEqual(out, [{"id": 2657, "name": "Smelt Copper", "profession": "Mining",
                                "reagents": [{"item": 2770, "count": 1}],
                                "creates": {"item": 2840, "min": 1, "max": 1}}])
        self.assertEqual(problems, [])

    def test_generated_files_load(self):
        lua, apg, _ = load()
        self.assertIsNotNone(apg.Data.Vendors)
        self.assertIsNotNone(apg.Data.Recipes)


if __name__ == "__main__":
    unittest.main()
