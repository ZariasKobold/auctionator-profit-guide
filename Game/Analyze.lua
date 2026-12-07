-- Auctionator Profit Guide
-- Analyze: gathers everything the strategy finders need and runs them.
--   APG.opportunities  the latest results, best first
--   APG.byItem         [itemID] = best opportunity for that item

local ADDON, APG = ...

local Analyze = {}
APG.Analyze = Analyze

APG.opportunities = {}
APG.byItem = {}
Analyze.listings = {} -- cheap listings from the latest full scan (not saved)

-- Vendor items: the generated Wowhead data, plus what you've seen at vendors (newer wins).
function Analyze:VendorItems()
	local out = {}
	for id, v in pairs(APG.Data.Vendors or {}) do out[id] = v end
	for id, v in pairs(APG.db.vendors or {}) do out[id] = v end
	return out
end

-- Recipes: the generated Wowhead data, plus recipes read from your profession windows.
function Analyze:Recipes()
	local byID, out = {}, {}
	for _, r in ipairs(APG.Data.Recipes or {}) do byID[r.id] = r end
	for id, r in pairs(APG.db.recipes or {}) do byID[id] = r end
	for _, r in pairs(byID) do out[#out + 1] = r end
	table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
	return out
end

function Analyze:Context(now)
	now = now or APG:Now()
	local Market = APG.Market
	local house = Market.house
	local history = APG.db.history or {}
	local craft = APG:Setting("craft")
	return {
		now = now,
		house = house,
		cut = Market:Cut(house),
		otherCut = Market:Cut(Market:OtherHouse(house)),
		entries = history[Market:Key(house)] or {},
		other = history[Market:OtherKey(house)],
		listings = self.listings,
		vendorSell = function(id) return APG.Items:VendorSell(id) end,
		vendorItems = self:VendorItems(),
		recipes = self:Recipes(),
		known = craft.mine and APG.Professions:Known() or nil,
		hideProfessions = craft.hide,
		item = function(id) return APG.Items:Get(id) end,
		sellThrough = function(id) return APG.Ledger:SellThrough(id) end,
		ladders = APG.Scan and APG.Scan.ladders,
	}
end

function Analyze:Run(now)
	if not APG.db then return {} end
	local found = APG.Strategies:FindAll(self:Context(now))
	APG.opportunities = found
	local byItem = {}
	for _, o in ipairs(found) do
		if not byItem[o.itemID] then byItem[o.itemID] = o end
	end
	APG.byItem = byItem
	if APG.Panel then APG.Panel:Refresh() end
	return found
end
