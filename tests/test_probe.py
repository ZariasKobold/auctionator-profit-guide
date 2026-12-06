"""Tests for Auctionator Profit Guide.

Run from this folder:  python -m unittest discover tests
Needs Python 3.10+ and lupa (embedded Lua 5.1, the Lua version WoW uses): pip install lupa
Loads the addon's real Lua files with a minimal stub of the WoW API.
"""

from __future__ import annotations

import re
import unittest
from pathlib import Path

from lupa import lua51

ADDON = "AuctionatorProfitGuide"
ADDON_DIR = Path(__file__).resolve().parent.parent
TOC = ADDON_DIR / f"{ADDON}_Forever.toc"
FALLBACK_TOC = ADDON_DIR / f"{ADDON}.toc"

# Globals the addon is allowed to create (see the header of Core.lua).
ALLOWED_GLOBALS = {"SLASH_AUCTIONATORPROFITGUIDE1", "SLASH_AUCTIONATORPROFITGUIDE2", "AuctionatorProfitGuideAPI"}

# Minimal WoW API. Frames remember their events and scripts so tests can fire events.
# SECRET stands in for a secret value: issecretvalue says yes, and the addon must never store it.
STUBS = r"""
SECRET = newproxy(true)
issecretvalue = function(v) return v == SECRET end
UNKNOWN_EVENTS = { AUCTION_ITEM_LIST_UPDATE = true, AUCTION_OWNED_LIST_UPDATE = true, CRAFT_SHOW = true }
FRAMES = {}
local noop = function() end
local inertMT = { __index = function() return noop end }
local function inert() return setmetatable({}, inertMT) end
local Frame = {}
function Frame:RegisterEvent(e)
  if UNKNOWN_EVENTS[e] then error('Attempt to register unknown event "' .. e .. '"') end
  self.events[e] = true
end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:SetScript(k, fn) self.scripts[k] = fn end
function Frame:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
function Frame:Hide() self.shown = false end
function Frame:IsShown() return self.shown end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:CreateFontString() return inert() end
function Frame:CreateTexture() return inert() end
local frameMT = { __index = function(_, k) return Frame[k] or noop end }
CreateFrame = function(_, name)
  local f = setmetatable({ events = {}, scripts = {}, shown = true }, frameMT)
  FRAMES[#FRAMES + 1] = f
  if name then _G[name] = f end
  return f
end
UIParent = inert()
GameTooltip = inert()
UISpecialFrames = {}
C_Timer = { After = function(_, fn) fn() end }
FIRE = function(e, ...)
  for _, f in ipairs(FRAMES) do
    if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, ...) end
  end
end
PRINTED = {}
print = function(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  PRINTED[#PRINTED + 1] = table.concat(parts, " ")
end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
SlashCmdList = {}
C_AddOns = { GetAddOnMetadata = function() return "0.0.1" end }
time = function() return 1000 end
GetZoneText = function() return "Stormwind City" end
GetSubZoneText = function() return "Trade District" end
InCombatLockdown = function() return false end
GetBuildInfo = function() return "1.60.1", "71139", "Nov 1 2026", 16001 end
UnitFactionGroup = function() return "Alliance", "Alliance" end
GetRealmName = function() return "Forever" end
UnitName = function() return "Vendor Bob" end
GetMoney = function() return 123456 end
C_Item = {
  GetItemInfo = function(id)
    return "Linen Cloth", "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r", 1, 5, 0, "Tradeskill", "Cloth", 200, "", 132889, SECRET
  end,
  GetItemCount = function() return 7 end,
  RequestLoadItemDataByID = function() end,
}
GetProfessions = function() return 1, nil, nil, nil, nil, nil end
GetProfessionInfo = function(i) return "Tailoring", 1, 50, 150 end
"""


def to_py(value):
    """Convert Lua tables into Python lists/dicts, recursively."""
    if lua51.lua_type(value) != "table":
        return value
    keys = list(value.keys())
    if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
        return [to_py(value[k]) for k in sorted(keys)]
    return {k: to_py(v) for k, v in value.items()}


def toc_files(toc: Path = TOC) -> list[str]:
    return [ln.strip() for ln in toc.read_text(encoding="utf-8").splitlines()
            if ln.strip() and not ln.startswith("#")]


def toc_meta(toc: Path) -> dict[str, str]:
    meta = {}
    for ln in toc.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^## ([^:]+):\s*(.*)$", ln)
        if m:
            meta[m.group(1)] = m.group(2)
    return meta


def load(extra: str = ""):
    """Run the addon's files in TOC order; returns (lua, namespace APG, globals created)."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(STUBS)
    if extra:
        lua.execute(extra)
    before = set(lua.globals().keys())
    ns = lua.table()
    for rel in toc_files():
        code = (ADDON_DIR / rel.replace("\\", "/")).read_text(encoding="utf-8")
        lua.eval("function(s, n) return assert(loadstring(s, '@' .. n)) end")(code, rel)(ADDON, ns)
    created = set(lua.globals().keys()) - before
    return lua, ns, created


class ProbeTests(unittest.TestCase):
    def setUp(self):
        self.lua, self.apg, self.created = load()
        self.fire("ADDON_LOADED", ADDON)

    def fire(self, event, *args):
        self.lua.globals().FIRE(event, *args)

    def slash(self, text):
        self.lua.globals().SlashCmdList.AUCTIONATORPROFITGUIDE(text)

    def section(self, name):
        s = self.apg.db.probe[name]
        self.assertIsNotNone(s, f"section {name} was not captured")
        return to_py(s)

    def line(self, section, label):
        for ln in self.section(section)["lines"]:
            if ln.startswith(label + ": "):
                return ln[len(label) + 2:]
        self.fail(f"no line {label!r} in {section}")

    # The addon itself

    def test_tocs_match_and_list_real_files(self):
        self.assertEqual(toc_files(TOC), toc_files(FALLBACK_TOC))
        for rel in toc_files():
            self.assertTrue((ADDON_DIR / rel.replace("\\", "/")).exists(), rel)
        main, fallback = toc_meta(TOC), toc_meta(FALLBACK_TOC)
        self.assertEqual(main["Interface"], "16001")
        self.assertEqual(main["Version"], fallback["Version"])
        self.assertEqual(main["Dependencies"], "Auctionator")

    def test_only_allowed_globals(self):
        self.assertEqual(self.created, ALLOWED_GLOBALS)
        self.assertIsNotNone(self.lua.globals().AuctionatorProfitGuideDB)

    def test_lua51_only(self):
        for rel in toc_files():
            code = (ADDON_DIR / rel.replace("\\", "/")).read_text(encoding="utf-8")
            code = re.sub(r"--.*", "", code)
            for bad in (r"\brequire\s*\(", r"\bio\.", r"\bos\.", r"\bgoto\b", r"[^~=<>]~[^=]", r"<<|>>"):
                self.assertIsNone(re.search(bad, code), f"{rel} uses {bad}")
            self.assertTrue(code.lstrip().startswith("local ADDON, APG = ..."), rel)

    # Describing values

    def test_describe(self):
        d = self.apg.Probe.Describe
        g = self.lua.globals()
        self.assertEqual(d(g.SECRET), "SECRET<userdata>")
        self.assertEqual(d(None), "nil")
        self.assertEqual(d(5), "5")
        self.assertEqual(d("a|b"), '"a||b"')
        self.assertEqual(d(self.lua.eval("{ b = 2, a = { 1 } }")), "{a=table, b=2}")
        self.assertTrue(d("x" * 100).endswith('..."'))

    def test_call(self):
        call = self.apg.Probe.Call
        self.assertEqual(call(None), "MISSING")
        self.assertEqual(call(self.lua.eval("function() return 1, nil, 'x' end")), '1, nil, "x"')
        self.assertTrue(call(self.lua.eval("function() error('boom') end")).startswith("ERROR"))

    # Captures

    def test_probe_command_captures_api_and_values(self):
        self.slash("probe")
        info = self.line("values", "C_Item.GetItemInfo(Linen Cloth)")
        self.assertTrue(info.endswith("SECRET<userdata>"), info)
        self.assertEqual(self.apg.Probe.CountSecrets(self.apg.Probe, self.apg.db.probe["values"]), 1)
        self.assertEqual(self.line("values", "GetMoney"), "123456")
        self.assertIn("Tailoring", self.line("values", "GetProfessionInfo #1"))
        self.assertEqual(self.line("api", "Auctionator.API.v1"), "MISSING")
        self.assertIsNone(self.apg.db.probe.errors)
        self.assertTrue(any("todo" in p and "merchant" in p for p in to_py(self.lua.globals().PRINTED)))

    def test_unknown_events_are_recorded(self):
        self.slash("probe")
        self.assertIn("AUCTION_ITEM_LIST_UPDATE", self.line("api", "events unknown"))
        self.assertIn("MERCHANT_SHOW", self.line("api", "events ok"))

    def test_auctionator_lookups_only(self):
        lua, apg, _ = load("""
            Auctionator = { API = { v1 = {
              GetAuctionPriceByItemID = function(caller, id) return id == 2589 and 42 or nil end,
              GetVendorPriceByItemLink = function(caller, link) return 13 end,
              CreateShoppingList = function() error("must not be called") end,
            } } }
            AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, ["PvP Alliance"] = "..." }
        """)
        self.lua, self.apg = lua, apg
        self.fire("ADDON_LOADED", ADDON)
        self.slash("probe")
        self.assertEqual(self.line("api", "v1.GetAuctionPriceByItemID(Linen Cloth)"), "42")
        self.assertEqual(self.line("api", "v1.GetVendorPriceByItemLink(Linen Cloth)"), "13")
        self.assertIn('"PvP Alliance"', self.line("api", "Auctionator price DB keys"))
        self.assertTrue(self.line("api", "Auctionator.API.v1").startswith("3: "))

    def test_merchant_secret_price(self):
        self.lua.execute("""
            GetMerchantNumItems = function() return 10 end
            GetMerchantItemInfo = function(i) return "Thread", 1, SECRET, 1, -1, true end
        """)
        self.fire("MERCHANT_SHOW")
        s = self.apg.db.probe.merchant
        self.assertEqual(self.apg.Probe.CountSecrets(self.apg.Probe, s), 3)
        self.assertEqual(self.line("merchant", "GetMerchantItemID(1)"), "MISSING")

    def test_mail_invoice_gives_ah_cut(self):
        self.lua.execute("""
            GetInboxNumItems = function() return 1, 1 end
            GetInboxHeaderInfo = function() return nil, nil, "Stormwind Auction House", "Auction successful" end
            GetInboxInvoiceInfo = function() return "seller", "Linen Cloth", "Buyer", 10000, 10000, 100, 500 end
        """)
        self.fire("MAIL_INBOX_UPDATE")
        self.assertEqual(self.line("mail", "AH cut (mail 1)"), "5.0% of 10000 copper, deposit 100")

    def test_auction_house_visits(self):
        self.lua.execute("""
            C_AuctionHouse = {
              GetNumReplicateItems = function() return 2 end,
              GetReplicateItemInfo = function(i) return "Linen Cloth", 132889, 20, 1, true, 1, "", 0, 0, 0, SECRET end,
            }
        """)
        self.fire("AUCTION_HOUSE_SHOW")
        self.fire("REPLICATE_ITEM_LIST_UPDATE")
        self.assertEqual(self.line("auctionHouse", "GetNumReplicateItems"), "2")
        self.assertTrue(self.line("scan", "GetReplicateItemInfo(0)").endswith("SECRET<userdata>"))
        self.assertEqual(len(self.section("ahVisits")["lines"]), 1)

    def test_errors_are_caught(self):
        self.lua.execute("GetMerchantNumItems = nil; GetMoney = nil; UnitName = function() error('nope') end")
        self.fire("MERCHANT_SHOW")
        self.assertTrue(self.line("merchant", "vendor").startswith("ERROR"))
        self.assertIsNone(self.apg.db.probe.errors)

    def test_secrets_are_never_stored(self):
        self.lua.execute("""
            GetMerchantNumItems = function() return 1 end
            GetMerchantItemInfo = function() return SECRET end
            C_AuctionHouse = { GetNumReplicateItems = function() return SECRET end }
        """)
        self.slash("probe")
        self.fire("MERCHANT_SHOW")
        self.fire("AUCTION_HOUSE_SHOW")
        found = self.lua.eval("""function(t)
            local function walk(x)
              for k, v in pairs(x) do
                if k == SECRET or v == SECRET then return true end
                if type(v) == "table" and walk(v) then return true end
              end
            end
            return walk(t) or false
        end""")(self.apg.db)
        self.assertFalse(found)

    def test_show_and_reset(self):
        self.slash("probe")
        self.slash("probe values")
        self.assertTrue(any("GetMoney: 123456" in p for p in to_py(self.lua.globals().PRINTED)))
        self.slash("probe reset")
        self.assertIsNone(self.apg.db.probe["values"])
        self.slash("nonsense")


if __name__ == "__main__":
    unittest.main()
