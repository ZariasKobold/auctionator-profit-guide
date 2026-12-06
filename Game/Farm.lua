-- Auctionator Profit Guide
-- Farm: gathering. A farming session tracker (what you loot, its worth, gold per hour),
-- what's worth gathering at your skill, and whether a gathered material is worth more
-- raw or crafted.
--   db.farm.current   the running session: { start, items = { [itemID] = qty }, coin, zone, zones }
--   db.farm.sessions  finished sessions, newest last: the same plus stop, value, and
--                     prices = { [itemID] = { unit, where } } as they were when it ended
--   db.farm.seen      [itemID] = { count, zone }: everything looted during sessions
-- Loot is read from the loot window (each slot as it's taken); coin is the money gained
-- while the loot window was open.

local ADDON, APG = ...

local Farm = {}
APG.Farm = Farm

local MAX_SESSIONS = 50
local HOUR = 3600

function Farm:Data()
	local f = APG.db.farm or {}
	APG.db.farm = f
	f.sessions = f.sessions or {}
	f.seen = f.seen or {}
	return f
end

local function zone()
	local ok, z = pcall(GetZoneText)
	z = ok and APG:Readable(z)
	return type(z) == "string" and z ~= "" and z or nil
end

function Farm:Current() return self:Data().current end

function Farm:Start(now)
	local f = self:Data()
	if f.current then return f.current end
	f.current = { start = now or APG:Now(), items = {}, coin = 0, zone = zone(), zones = {} }
	return f.current
end

function Farm:Stop(now)
	local f = self:Data()
	local s = f.current
	if not s then return nil end
	s.stop = now or APG:Now()
	s.zone = self:MainZone(s)
	s.value = self:Value(s.items) + s.coin
	s.prices = {}
	for itemID in pairs(s.items) do
		local unit, where, note = self:UnitValue(itemID)
		local vendor = APG.Items:VendorSell(itemID)
		if unit or vendor then s.prices[itemID] = { unit = unit, where = where, note = note, vendor = vendor } end
	end
	f.sessions[#f.sessions + 1] = s
	while #f.sessions > MAX_SESSIONS do table.remove(f.sessions, 1) end
	f.current = nil
	return s
end

-- Something looted (counts only while a session runs).
function Farm:Loot(itemID, qty)
	local s = self:Current()
	if not s or type(itemID) ~= "number" or not qty or qty <= 0 then return end
	s.items[itemID] = (s.items[itemID] or 0) + qty
	local z = zone()
	if z then s.zones[z] = (s.zones[z] or 0) + qty end
	local seen = self:Data().seen
	local e = seen[itemID] or { count = 0 }
	seen[itemID] = e
	e.count, e.zone = e.count + qty, z or e.zone
end

function Farm:Coin(copper)
	local s = self:Current()
	if s and type(copper) == "number" and copper > 0 then s.coin = s.coin + copper end
end

-- The zone you looted the most in.
function Farm:MainZone(s)
	local best, most = s.zone, 0
	for z, n in pairs(s.zones or {}) do
		if n > most then best, most = z, n end
	end
	return best
end

-- What one of an item is worth to you: on the AH after the cut, or to a vendor, whichever
-- is more. Returns copper, "ah" or "vendor", and a note ("new": AH price unproven;
-- "slow": the AH shows no sign of buying it, so it's counted at the vendor price), or nil
-- when we have no price.
function Farm:UnitValue(itemID)
	-- Greys are junk: nobody buys them on the AH, so they're worth what a vendor pays.
	if APG.Items:IsJunk(itemID) then
		local vendor = APG.Items:VendorSell(itemID)
		if vendor then return vendor, "vendor" end
		return nil
	end
	local e = APG.History:Get(APG.Market:Key(), itemID)
	local ah = (e and e.last) or APG.Auctionator:Price(itemID)
	local net = ah and ah * (1 - APG.Market:Cut()) or nil
	local vendor = APG.Items:VendorSell(itemID)
	-- Does the AH actually buy it? "slow": 2+ days of scans and none gone, so count it at
	-- the vendor price. "new": under 2 days of scans, so the AH price is unproven.
	local d = APG.History:Demand(e)
	local note = (not d or d.tracked < 2) and "new" or (d.sold == 0 and "slow") or nil
	if net and (not vendor or net >= vendor) then
		if note == "slow" and vendor then return vendor, "vendor", "slow" end
		return net, "ah", note
	end
	if vendor then return vendor, "vendor" end
	return nil
end

-- Total worth of { [itemID] = qty }, plus how many items had no price.
function Farm:Value(items)
	local total, unpriced = 0, 0
	for itemID, qty in pairs(items or {}) do
		local unit = self:UnitValue(itemID)
		if unit then total = total + unit * qty else unpriced = unpriced + 1 end
	end
	return total, unpriced
end

-- What a vendor would pay for a session's loot (stored prices for finished sessions).
function Farm:VendorValue(s)
	local total = 0
	for itemID, qty in pairs(s.items or {}) do
		local p = s.stop and s.prices and s.prices[itemID]
		local unit = p and p.vendor
		if not p then unit = APG.Items:VendorSell(itemID) end
		total = total + (unit or 0) * qty
	end
	return total
end

-- A session's numbers: { secs, value, perHour, vendor, vendorPerHour, zone, unpriced }:
-- value is the best of AH (after the cut) or vendor per item; vendor is the guaranteed
-- floor if everything went to a vendor. Both include coin. Live for the running one.
function Farm:Stats(s, now)
	local stop = s.stop or now or APG:Now()
	local secs = math.max(0, stop - s.start)
	local value, unpriced = s.value, 0
	if not s.stop or not value then
		value, unpriced = self:Value(s.items)
		value = value + (s.coin or 0)
	end
	local vendor = self:VendorValue(s) + (s.coin or 0)
	return {
		secs = secs,
		value = value,
		perHour = secs >= 60 and value / secs * HOUR or nil,
		vendor = vendor,
		vendorPerHour = secs >= 60 and vendor / secs * HOUR or nil,
		zone = self:MainZone(s),
		unpriced = unpriced,
	}
end

-- Best zones by gold per hour over finished sessions: list of { zone, perHour, secs, sessions }.
function Farm:Zones()
	local per = {}
	for _, s in ipairs(self:Data().sessions) do
		local z = s.zone or "Unknown"
		local p = per[z] or { zone = z, value = 0, secs = 0, sessions = 0 }
		per[z] = p
		p.value, p.secs, p.sessions = p.value + (s.value or 0), p.secs + (s.stop - s.start), p.sessions + 1
	end
	local list = {}
	for _, p in pairs(per) do
		if p.secs >= 60 then
			p.perHour = p.value / p.secs * HOUR
			list[#list + 1] = p
		end
	end
	table.sort(list, function(a, b) return a.perHour > b.perHour end)
	return list
end

------------------------------------------------------------------------------
-- What's worth gathering
------------------------------------------------------------------------------

-- Gatherable items for your gathering professions (all of them if you have none), plus
-- anything you've looted while farming. List of { item, profession, skill, canGather,
-- price, listed, vendor }, what you can gather first, then by price.
function Farm:WorthFarming()
	local mine = APG.Professions:Mine()
	local data = APG.Data.Gather or {}
	local any = false
	for name in pairs(data) do if mine[name] then any = true end end
	local key = APG.Market:Key()
	local rows, seen = {}, {}
	local function add(itemID, profession, skill)
		if seen[itemID] then return end
		seen[itemID] = true
		local e = APG.History:Get(key, itemID)
		local have = mine[profession]
		rows[#rows + 1] = {
			item = itemID, profession = profession, skill = skill,
			canGather = (type(have) == "number" and skill and have >= skill) or (profession == "Your farming"),
			price = not APG.Items:IsJunk(itemID) and ((e and e.last) or APG.Auctionator:Price(itemID)) or nil,
			listed = e and e.qty,
			vendor = APG.Items:VendorSell(itemID),
		}
	end
	for name, list in pairs(data) do
		if not any or mine[name] then
			for _, g in ipairs(list) do add(g.item, name, g.skill) end
		end
	end
	for itemID in pairs(self:Data().seen) do add(itemID, "Your farming", nil) end
	table.sort(rows, function(a, b)
		if a.canGather ~= b.canGather then return a.canGather end
		return (a.price or 0) > (b.price or 0)
	end)
	return rows
end

------------------------------------------------------------------------------
-- Raw or crafted
------------------------------------------------------------------------------

-- For each gathered material used in a recipe you know: is it worth more sold raw, or
-- crafted (product value minus the other materials, per unit of this one)?
-- List of { item, raw, crafted, gain, recipe, product }, biggest gain first.
function Farm:RawOrCraft(ctx)
	ctx = ctx or APG.Analyze:Context()
	local gathered = {}
	for _, list in pairs(APG.Data.Gather or {}) do
		for _, g in ipairs(list) do gathered[g.item] = true end
	end
	for itemID in pairs(self:Data().seen) do gathered[itemID] = true end
	local known = APG.Professions:Known()
	local best = {}
	for _, r in ipairs(ctx.recipes or {}) do
		if known[r.id] and r.creates then
			local made = ((r.creates.min or 1) + (r.creates.max or r.creates.min or 1)) / 2
			local productValue = self:UnitValue(r.creates.item)
			for _, reagent in ipairs(r.reagents or {}) do
				if gathered[reagent.item] and productValue then
					local others, ok = 0, true
					for _, o in ipairs(r.reagents) do
						if o ~= reagent then
							local p = APG.Strategies.UnitPrice(ctx, o.item)
							if not p then ok = false break end
							others = others + p * o.count
						end
					end
					local raw = self:UnitValue(reagent.item)
					if ok and raw then
						local crafted = (productValue * made - others) / reagent.count
						local b = best[reagent.item]
						if not b or crafted > b.crafted then
							best[reagent.item] = { item = reagent.item, raw = raw, crafted = crafted,
								gain = crafted - raw, recipe = r.name, product = r.creates.item }
						end
					end
				end
			end
		end
	end
	local list = {}
	for _, b in pairs(best) do list[#list + 1] = b end
	table.sort(list, function(a, b) return a.gain > b.gain end)
	return list
end

------------------------------------------------------------------------------
-- Loot window
------------------------------------------------------------------------------

local slots = {}     -- [slot] = { itemID, qty }, from the open loot window
local moneyAtOpen   -- GetMoney() when the loot window opened

local function money()
	local ok, m = pcall(GetMoney)
	return ok and APG:Number(m) or nil
end

function Farm:ReadLootWindow()
	wipe(slots)
	if type(GetNumLootItems) ~= "function" then return end
	local ok, n = pcall(GetNumLootItems)
	n = ok and APG:Number(n) or 0
	for slot = 1, n do
		local okL, link = pcall(GetLootSlotLink, slot)
		local itemID = okL and APG.Items:IDFromLink(APG:Readable(link))
		if itemID then
			local okI, _, _, qty = pcall(GetLootSlotInfo, slot)
			slots[slot] = { itemID = itemID, qty = okI and APG:Number(qty) or 1 }
		end
	end
end

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.LOOT_READY()
	if not (APG.db and Farm:Current()) then return end
	moneyAtOpen = moneyAtOpen or money()
	Farm:ReadLootWindow()
end
handlers.LOOT_OPENED = handlers.LOOT_READY

function handlers.LOOT_SLOT_CLEARED(slot)
	slot = APG:Number(slot)
	local s = slot and slots[slot]
	if s then
		Farm:Loot(s.itemID, math.max(1, s.qty or 1))
		slots[slot] = nil
	end
end

function handlers.LOOT_CLOSED()
	if moneyAtOpen then
		local now = money()
		if now and now > moneyAtOpen then Farm:Coin(now - moneyAtOpen) end
	end
	moneyAtOpen = nil
	wipe(slots)
	if APG.Panel then APG.Panel:RefreshSoon() end
end

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

function Farm:Toggle()
	if self:Current() then
		local s = self:Stop()
		local st = self:Stats(s)
		APG:Print("farming stopped: %s in %d min%s. Your report is open; past ones are under Gather > History.",
			APG:Money(st.value), math.floor(st.secs / 60),
			st.perHour and (" (" .. APG:Money(st.perHour, true) .. " an hour)") or "")
		if APG.FarmTracker then APG.FarmTracker:ShowReport(#self:Data().sessions) end
	else
		self:Start()
		if APG.Panel then APG.Panel.farmSession = nil end -- show the live session
		APG:Print("farming session started. Go gather; press Stop on the tracker (or /apg farm) when you're done.")
	end
	if APG.Panel then APG.Panel:Refresh() end
	if APG.FarmTracker then APG.FarmTracker:Update() end
end

APG:AddCommand("farm", "start or stop a farming session (gold per hour)", function() Farm:Toggle() end)
