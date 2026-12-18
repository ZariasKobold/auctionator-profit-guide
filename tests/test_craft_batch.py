"""Crafting in batches: materials bought cheapest first, stopping when a craft stops paying.

The numbers are a real case (Dec 17, 2026): Nightscape Pants take 14 Thick Leather and
4 Silken Thread and vendor for 87s 5c. The cheapest 12 leather made them pay; the rest didn't.
"""

from __future__ import annotations

import unittest

import test_engine
from test_engine import NOW, EngineTestCase, to_py
from test_probe import ADDON, load

LEATHER, THREAD, PANTS = 4304, 4291, 8193

ITEMS = test_engine.ITEMS.replace("ITEMS = {", """ITEMS = {
  [4304] = { "Thick Leather", 20, 150, 1, 37, 7 },
  [4291] = { "Silken Thread", 20, 125, 1, 25, 7 },
  [8193] = { "Nightscape Pants", 1, 8705, 2, 45, 4 },""", 1)

# The AH listings in the screenshot, cheapest first.
LADDER = [(388, 12), (494, 58), (495, 407), (496, 364), (497, 101), (498, 407), (499, 164), (500, 1788)]


class CraftBatchTests(EngineTestCase):
    def setUp(self):
        self.lua, self.apg, _ = load(ITEMS)
        self.lua.globals().FIRE("ADDON_LOADED", ADDON)
        self.db = self.apg.db
        self.db.recipes = self.lua.eval("""{ [10558] = { id = 10558, name = 'Nightscape Pants', profession = 'Leatherworking',
            reagents = { { item = %d, count = 14 }, { item = %d, count = 4 } }, creates = { item = %d, min = 1, max = 1 } } }"""
            % (LEATHER, THREAD, PANTS))
        self.db.vendors = self.lua.eval("{ [%d] = { price = 450, per = 1, vendor = 'Thread seller' } }" % THREAD)
        self.db.settings.craft.mine = False

    def ladder(self, rows, t=NOW):
        body = ", ".join("{ unit = %d, qty = %d }" % r for r in rows)
        return self.lua.eval("{ [%d] = { t = %d, rows = { %s } } }" % (LEATHER, t, body))

    def craft(self, **extra):
        found = [to_py(o) for o in to_py(self.apg.Strategies.craft(self.ctx(**extra)))]
        return [o for o in found if o["itemID"] == PANTS]

    def test_batch_stops_when_the_next_craft_stops_paying(self):
        self.record(LEATHER, [388] * 7, second=494, low_qty=12, qty=3311)
        o = self.craft(ladders=self.ladder(LADDER))[0]
        # Craft 1: 12 at 3s 88c + 2 at 4s 94c, plus 4 thread. Craft 2 would cost 87s 16c.
        self.assertEqual(o["qty"], 1)
        self.assertEqual(o["cost"], 12 * 388 + 2 * 494 + 4 * 450)
        self.assertEqual(o["revenue"], 8705)
        self.assertEqual(o["sellWhere"], "vendor")
        self.assertTrue(o["exact"])
        reasons = " | ".join(to_py(o["reasons"]))
        self.assertIn("buy 14 Thick Leather, up to 4s 94c each (pays up to 4s 93c)", reasons)
        self.assertIn("buy 4 Silken Thread from a vendor", reasons)
        self.assertIn("next craft", reasons)

    def test_cheaper_leather_makes_a_big_batch(self):
        self.record(LEATHER, [450] * 7, second=450, low_qty=100, qty=1000)
        o = self.craft(ladders=self.ladder([(450, 1000), (600, 500)]))[0]
        self.assertEqual(o["qty"], 71)   # 994 of the 1000 cheap leather
        self.assertEqual(o["cost"], 71 * (14 * 450 + 4 * 450))
        self.assertEqual(o["profit"], 71 * (8705 - 14 * 450 - 1800))
        self.assertEqual(to_py(o["shopping"])[0]["qty"], 994)

    def test_unprofitable_from_the_first_craft_is_a_loss(self):
        self.record(LEATHER, [494] * 7)
        o = self.craft(ladders=self.ladder([(494, 1000)]))[0]
        self.assertEqual(o["qty"], 1)
        self.assertLess(o["profit"], 0)
        S = self.apg.Strategies
        found = to_py(S.FindAll(S, self.ctx(ladders=self.ladder([(494, 1000)]))))
        self.assertFalse(any(to_py(f)["itemID"] == PANTS for f in found))

    def test_without_a_search_costs_are_guessed_from_the_scan(self):
        self.record(LEATHER, [388] * 7, second=494, low_qty=12, qty=3311)
        o = self.craft(ladders=self.lua.eval("{}"))[0]
        self.assertEqual(o["qty"], 1)
        self.assertIsNone(o.get("exact"))
        self.assertTrue(any("search Thick Leather" in r for r in to_py(o["reasons"])))
        self.assertLess(o["confidence"], 1)
        # A stale ladder is a guess too.
        o = self.craft(ladders=self.ladder(LADDER, t=NOW - 3600))[0]
        self.assertIsNone(o.get("exact"))

    def test_vendor_caps_the_ah_price(self):
        S = self.apg.Strategies
        self.record(THREAD, [600] * 7, second=700, low_qty=5, qty=50)
        supply = to_py(S.MaterialSupply(self.ctx(), THREAD))
        rows = [to_py(r) for r in to_py(supply["rows"])]
        self.assertEqual([(r["unit"], r.get("vendor")) for r in rows], [(450, True)])
        self.assertTrue(supply["exact"])

    def test_supply_running_out_ends_the_batch(self):
        self.record(LEATHER, [300] * 7)
        o = self.craft(ladders=self.ladder([(300, 30)]))[0]
        self.assertEqual(o["qty"], 2)
        self.assertTrue(any("no more materials" in r for r in to_py(o["reasons"])))


if __name__ == "__main__":
    unittest.main()
