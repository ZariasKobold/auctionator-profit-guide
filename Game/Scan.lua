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

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

-- When Auctionator's prices change without a full scan (a search, say), refresh the
-- items we care about most: vendor items and recipe materials and products.
table.insert(APG.onLoad, function()
	APG.Auctionator:OnUpdate(function()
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
