-- Auctionator Profit Guide
-- Scan: reads the auction house's full scan (the one Auctionator runs every 15 minutes)
-- and turns it into price history: lowest and next-lowest unit price, quantity at the
-- lowest price, and total quantity, per item. Also keeps the cheapest few listings of each
-- item, for vendor snipes.
-- Uses C_AuctionHouse.GetReplicateItemInfo; the probe confirms its return order on Forever.

local ADDON, APG = ...

local Scan = {}
APG.Scan = Scan

local BATCH = 2000   -- listings read per frame, so a big scan doesn't freeze the game
local KEEP_CHEAP = 10 -- cheapest listings kept per item

Scan.running = false

-- Adds one listing to the per-item summary.
function Scan:Add(agg, itemID, name, unit, count)
	local a = agg[itemID]
	if not a then
		a = { qty = 0, cheap = {} }
		agg[itemID] = a
		if name then APG.Items:Learn(name, itemID) end
	end
	a.qty = a.qty + count
	if not a.low or unit < a.low then
		if a.low then a.second = a.low end
		a.low, a.lowQty = unit, count
	elseif unit == a.low then
		a.lowQty = a.lowQty + count
	elseif not a.second or unit < a.second then
		a.second = unit
	end
	-- Keep the cheapest few listings, sorted.
	local cheap = a.cheap
	if #cheap < KEEP_CHEAP or unit < cheap[#cheap].unit then
		local pos = #cheap + 1
		for i, l in ipairs(cheap) do
			if unit < l.unit then pos = i break end
		end
		table.insert(cheap, pos, { unit = unit, qty = count })
		if #cheap > KEEP_CHEAP then table.remove(cheap) end
	end
end

-- Reads listing i; returns itemID, name, unit price, count (or nil).
local function readListing(i)
	local ok, name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID =
		pcall(C_AuctionHouse.GetReplicateItemInfo, i)
	if not ok then return nil end
	count, buyout, itemID = APG:Number(count), APG:Number(buyout), APG:Number(itemID)
	if not (count and buyout and itemID) or count <= 0 or buyout <= 0 then return nil end
	name = APG:Readable(name)
	return itemID, type(name) == "string" and name or nil, buyout / count, count
end

-- Saves a finished scan into history and reruns the finders.
function Scan:Finish(agg, now)
	now = now or APG:Now()
	local key = APG.Market:Key()
	local listings, items = {}, 0
	for itemID, a in pairs(agg) do
		APG.History:Record(key, itemID, a.low, now, a.second, a.lowQty, a.qty)
		items = items + 1
		local vendor = APG.Items:VendorSell(itemID)
		if vendor and a.low < vendor then
			for _, l in ipairs(a.cheap) do
				if l.unit < vendor then
					listings[#listings + 1] = { itemID = itemID, unit = l.unit, qty = l.qty }
				end
			end
		end
	end
	APG.History:Prune(now)
	APG.Analyze.listings = listings
	APG.db.lastScan = { time = now, key = key, items = items }
	local found = APG.Analyze:Run(now)
	APG:Print("scan read: %d items at the %s AH, %d opportunities.", items, APG.Market.house, #found)
	return found
end

function Scan:Start()
	if self.running or not (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems) then return end
	-- The event can fire more than once per scan as item data loads; read each scan once.
	local last = APG.db.lastScan
	if last and APG:Now() - last.time < 60 then return end
	local ok, total = pcall(C_AuctionHouse.GetNumReplicateItems)
	total = ok and APG:Number(total)
	if not total or total == 0 then return end
	self.running = true
	local agg, i = {}, 0
	local function step()
		local last = math.min(i + BATCH, total) - 1
		for index = i, last do
			local itemID, name, unit, count = readListing(index)
			if itemID then Scan:Add(agg, itemID, name, unit, count) end
		end
		i = last + 1
		if i < total then
			C_Timer.After(0, step)
		else
			Scan.running = false
			Scan:Finish(agg)
		end
	end
	step()
end

------------------------------------------------------------------------------
-- Browse results
------------------------------------------------------------------------------
-- Every AH search (yours or Auctionator's) returns one row per item: its lowest price and
-- the total quantity listed. On Forever this is how prices arrive: the probe (Dec 5, 2026)
-- saw browse results but never the replicate list. Rows are gathered for a moment, since
-- a search fills in over several events, then saved together.

local BROWSE_WAIT = 2 -- seconds after the last update before saving
Scan.pending = {}

-- Reads C_AuctionHouse.GetBrowseResults(); returns { [itemID] = { low, qty } }.
function Scan:ReadBrowse()
	local out = {}
	local AH = C_AuctionHouse
	if not (AH and AH.GetBrowseResults) then return out end
	local ok, list = pcall(AH.GetBrowseResults)
	if not ok or APG:IsSecret(list) or type(list) ~= "table" then return out end
	for _, r in ipairs(list) do
		local itemKey = type(r) == "table" and APG:Readable(r.itemKey)
		local itemID = type(itemKey) == "table" and APG:Number(itemKey.itemID)
		local low, qty = APG:Number(r.minPrice), APG:Number(r.totalQuantity)
		if itemID and low and low > 0 then
			-- One item can come back as several rows (item levels); keep the lowest price
			-- and add up the quantities.
			local b = out[itemID]
			if not b then
				out[itemID] = { low = low, qty = qty or 0 }
			else
				b.low = math.min(b.low, low)
				b.qty = b.qty + (qty or 0)
			end
		end
	end
	return out
end

function Scan:OnBrowse()
	for itemID, b in pairs(self:ReadBrowse()) do self.pending[itemID] = b end
	if self.waiting then return end
	self.waiting = true
	C_Timer.After(BROWSE_WAIT, function()
		Scan.waiting = false
		Scan:FinishBrowse()
	end)
end

-- Saves gathered browse rows into history, updates vendor snipes, reruns the finders.
function Scan:FinishBrowse(now)
	now = now or APG:Now()
	local pending = self.pending
	self.pending = {}
	local key, items = APG.Market:Key(), 0
	-- Keep snipes for items this search didn't cover; replace the ones it did.
	local listings = {}
	for _, l in ipairs(APG.Analyze.listings or {}) do
		if not pending[l.itemID] then listings[#listings + 1] = l end
	end
	for itemID, b in pairs(pending) do
		APG.History:Record(key, itemID, b.low, now, nil, nil, b.qty)
		items = items + 1
		local vendor = APG.Items:VendorSell(itemID)
		if vendor and b.low < vendor then
			listings[#listings + 1] = { itemID = itemID, unit = b.low, qty = 1 }
		end
	end
	if items == 0 then return end
	APG.Analyze.listings = listings
	local stats = APG.db.browse or { reads = 0, items = 0 }
	stats.reads, stats.items, stats.last, stats.key = stats.reads + 1, stats.items + items, now, key
	APG.db.browse = stats
	local found = APG.Analyze:Run(now)
	-- Only announce big reads (a scan), not every small search.
	if items >= 50 then
		APG:Print("read %d items at the %s AH, %d opportunities.", items, APG.Market.house, #found)
	end
	return found
end

------------------------------------------------------------------------------
-- Ladders: every listing of one item, read when you search for it (Auctionator's
-- shopping search, or the AH's own). Market reset uses them for exact buyout costs.
-- Your own listings are left out. Kept for this session only.
------------------------------------------------------------------------------

Scan.ladders = {}

local function addRow(rows, unit, qty)
	unit, qty = APG:Number(unit), APG:Number(qty)
	if unit and qty and unit > 0 and qty > 0 then rows[#rows + 1] = { unit = unit, qty = qty } end
end

local function sortRows(rows)
	table.sort(rows, function(a, b) return a.unit < b.unit end)
	return rows
end

-- Commodities (stackable things: cloth, herbs, ore): one row per price.
function Scan:ReadCommodityLadder(itemID)
	local AH = C_AuctionHouse
	if not (AH and AH.GetNumCommoditySearchResults and AH.GetCommoditySearchResultInfo) then return nil end
	local ok, n = pcall(AH.GetNumCommoditySearchResults, itemID)
	n = ok and APG:Number(n)
	if not n or n == 0 then return nil end
	local rows = {}
	for i = 1, n do
		local okR, r = pcall(AH.GetCommoditySearchResultInfo, itemID, i)
		r = okR and APG:Readable(r)
		if type(r) == "table" then
			-- Leave out your own part of the row.
			local qty = APG:Number(r.quantity) or 0
			local mine = APG:Number(r.numOwnerItems) or 0
			addRow(rows, r.unitPrice, qty - mine)
		end
	end
	return sortRows(rows)
end

-- Other items (gear and such): one row per auction, priced per unit.
function Scan:ReadItemLadder(itemKey)
	local AH = C_AuctionHouse
	if not (AH and AH.GetNumItemSearchResults and AH.GetItemSearchResultInfo) then return nil end
	local ok, n = pcall(AH.GetNumItemSearchResults, itemKey)
	n = ok and APG:Number(n)
	if not n or n == 0 then return nil end
	local rows = {}
	for i = 1, n do
		local okR, r = pcall(AH.GetItemSearchResultInfo, itemKey, i)
		r = okR and APG:Readable(r)
		if type(r) == "table" and not APG:Readable(r.containsOwnerItem) then
			local qty, buyout = APG:Number(r.quantity) or 1, APG:Number(r.buyoutAmount)
			if buyout and qty > 0 then addRow(rows, buyout / qty, qty) end
		end
	end
	return sortRows(rows)
end

function Scan:SaveLadder(itemID, rows, now)
	if type(itemID) ~= "number" or not rows then return end
	self.ladders[itemID] = { t = now or APG:Now(), rows = rows }
	if self.ladderWaiting then return end
	self.ladderWaiting = true
	C_Timer.After(BROWSE_WAIT, function()
		Scan.ladderWaiting = false
		APG.Analyze:Run()
	end)
end

------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.AUCTION_HOUSE_SHOW()
	APG.Market.house = APG.Market:DetectHouse()
	if APG.Panel then APG.Panel:AttachToAuctionHouse() end
	APG.Analyze:Run()
end

function handlers.AUCTION_HOUSE_CLOSED()
	if APG.Panel then APG.Panel:Detach() end
end

function handlers.REPLICATE_ITEM_LIST_UPDATE()
	if APG.db then Scan:Start() end
end

function handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED()
	if APG.db then Scan:OnBrowse() end
end
handlers.AUCTION_HOUSE_BROWSE_RESULTS_ADDED = handlers.AUCTION_HOUSE_BROWSE_RESULTS_UPDATED

function handlers.COMMODITY_SEARCH_RESULTS_UPDATED(itemID)
	itemID = APG:Number(itemID)
	if APG.db and itemID then Scan:SaveLadder(itemID, Scan:ReadCommodityLadder(itemID)) end
end
handlers.COMMODITY_SEARCH_RESULTS_ADDED = handlers.COMMODITY_SEARCH_RESULTS_UPDATED

function handlers.ITEM_SEARCH_RESULTS_UPDATED(itemKey)
	itemKey = APG:Readable(itemKey)
	local itemID = type(itemKey) == "table" and APG:Number(itemKey.itemID)
	if APG.db and itemID then Scan:SaveLadder(itemID, Scan:ReadItemLadder(itemKey)) end
end
handlers.ITEM_SEARCH_RESULTS_ADDED = handlers.ITEM_SEARCH_RESULTS_UPDATED

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

-- When Auctionator's prices change without a full scan (a search, say), refresh the
-- items we care about most: vendor items and recipe materials and products.
Scan.dbUpdates = 0

table.insert(APG.onLoad, function()
	Scan.hooked = APG.Auctionator:OnUpdate(function()
		Scan.dbUpdates = Scan.dbUpdates + 1
		local key, now = APG.Market:Key(), APG:Now()
		local watch = {}
		for id in pairs(APG.Analyze:VendorItems()) do watch[id] = true end
		for _, r in ipairs(APG.Analyze:Recipes()) do
			if r.creates then watch[r.creates.item] = true end
			for _, reagent in ipairs(r.reagents or {}) do watch[reagent.item] = true end
		end
		for id in pairs(watch) do
			local price = APG.Auctionator:Price(id)
			local e = APG.History:Get(key, id)
			if price and not (e and e.seen and now - e.seen < 600) then
				APG.History:Record(key, id, price, now, e and e.second, e and e.lowQty, e and e.qty)
			end
		end
	end)
end)

-- /apg status: what's been read so far, to check scans are arriving.
APG:AddCommand("status", "what prices have been read so far", function()
	local key = APG.Market:Key()
	local count = 0
	for _ in pairs((APG.db.history or {})[key] or {}) do count = count + 1 end
	APG:Print("market %s: price history for %d items.", key, count)
	local b = APG.db.browse
	if b then
		print(string.format("  AH searches read: %d (%d item prices), last %d min ago",
			b.reads, b.items, math.floor((APG:Now() - b.last) / 60)))
	else
		print("  AH searches read: none yet (search or scan at the AH)")
	end
	local s = APG.db.lastScan
	print("  full scan list read: " .. (s and string.format("%d items, %d min ago", s.items,
		math.floor((APG:Now() - s.time) / 60)) or "never"))
	print(string.format("  Auctionator price updates this session: %d%s", Scan.dbUpdates,
		Scan.hooked and "" or " (not hooked)"))
	print(string.format("  opportunities: %d", #(APG.opportunities or {})))
end)
