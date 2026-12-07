-- Auctionator Profit Guide
-- Strategies: each finder looks at prices and returns opportunities, all the same shape:
--   { strategy, itemID, action, buyUnit, qty, sellUnit, sellWhere, cost, revenue,
--     profit, roi, slots, perSlot, confidence, reasons, score, basis, ... }
-- Finders only read the context (ctx) they're given, so they're easy to test:
--   ctx.now, ctx.cut, ctx.otherCut, ctx.house
--   ctx.entries        History entries for this market: [itemID] = entry
--   ctx.other          History entries for the other house's market (or nil)
--   ctx.listings       cheap AH listings from the latest scan: list of { itemID, unit, qty }
--   ctx.vendorSell(id) what a vendor pays for one, or nil
--   ctx.vendorItems    [itemID] = { price, per, limited, vendor, zone }: things vendors sell
--   ctx.recipes        list of { id, name, profession, reagents = {{item, count}}, creates = {item, min, max} }
--   ctx.known          set of recipe IDs you know, or nil to include every recipe
--   ctx.hideProfessions set of profession names to leave out of crafting
--   ctx.item(id)       { name, quality, ilvl, classID, stack } or nil when not loaded
--   ctx.sellThrough(id) share of your listings that sold, or nil
--   ctx.ladders        [itemID] = { t, rows = { { unit, qty } } }: every listing of an item
--                      you searched for (cheapest first, yours left out), or nil

local ADDON, APG = ...

local Strategies = {}
APG.Strategies = Strategies

local Profit, History = APG.Profit, APG.History

Strategies.NAMES = {
	snipe = "Vendor snipe",
	underpriced = "Underpriced",
	vendorFlip = "Vendor to AH",
	craft = "Crafting",
	disenchant = "Disenchant",
	factionGap = "Faction gap",
	reset = "Market reset",
}
Strategies.ORDER = { "snipe", "underpriced", "vendorFlip", "craft", "disenchant", "factionGap", "reset" }

local function stackSize(ctx, itemID)
	local info = ctx.item and ctx.item(itemID)
	return info and info.stack and info.stack > 0 and info.stack or 20
end

local function slotsFor(ctx, itemID, qty)
	return math.ceil(qty / stackSize(ctx, itemID))
end

local function confidence(ctx, e, itemID)
	return Profit:Confidence(e, ctx.now, ctx.sellThrough and ctx.sellThrough(itemID))
end

------------------------------------------------------------------------------
-- Finders
------------------------------------------------------------------------------

-- AH listings below what a vendor pays. No AH cut on the way out, so nearly risk-free.
function Strategies.snipe(ctx)
	local per = {}
	for _, l in ipairs(ctx.listings or {}) do
		local vendor = ctx.vendorSell and ctx.vendorSell(l.itemID)
		if vendor and l.unit < vendor then
			local o = per[l.itemID]
			if not o then
				o = { strategy = "snipe", itemID = l.itemID, qty = 0, cost = 0, revenue = 0,
					sellUnit = vendor, sellWhere = "vendor", confidence = 1, reasons = {},
					action = "Buy on the AH, sell to any vendor" }
				per[l.itemID] = o
			end
			o.qty = o.qty + l.qty
			o.cost = o.cost + l.unit * l.qty
			o.revenue = o.revenue + vendor * l.qty
		end
	end
	local out = {}
	for itemID, o in pairs(per) do
		o.buyUnit = o.cost / o.qty
		o.slots = slotsFor(ctx, itemID, o.qty)
		out[#out + 1] = Profit:Finish(o)
	end
	return out
end

-- The cheapest listing is well below the item's usual price.
function Strategies.underpriced(ctx)
	local out = {}
	local threshold = APG:Setting("underpriced")
	for itemID, e in pairs(ctx.entries or {}) do
		local med = History:Median(e, 7, ctx.now)
		if e.last and med and History:DaysSeen(e, 7, ctx.now) >= 3 and e.last <= med * (1 - threshold) then
			local vendor = ctx.vendorSell and ctx.vendorSell(itemID)
			local sell, basis = Profit:SellPrice(e, ctx.now, true)
			if sell and not (vendor and vendor > e.last) then
				local qty = e.lowQty or 1
				local conf, reasons = confidence(ctx, e, itemID)
				out[#out + 1] = Profit:Finish({
					strategy = "underpriced", itemID = itemID, buyUnit = e.last, qty = qty,
					sellUnit = sell, sellWhere = "ah", basis = basis, usual = med,
					cost = e.last * qty, revenue = Profit:Net(sell, qty, ctx.cut),
					slots = slotsFor(ctx, itemID, qty), confidence = conf, reasons = reasons,
					action = string.format("Buy at %d%% below its usual price, relist", (1 - e.last / med) * 100),
				})
			end
		end
	end
	return out
end

-- Things a vendor sells that go for more on the AH.
function Strategies.vendorFlip(ctx)
	local out = {}
	for itemID, v in pairs(ctx.vendorItems or {}) do
		local e = ctx.entries and ctx.entries[itemID]
		local sell, basis = Profit:SellPrice(e, ctx.now, false)
		if sell and v.price and v.price > 0 then
			local unitCost = v.price / (v.per or 1)
			local qty = (v.limited and v.limited > 0) and v.limited or stackSize(ctx, itemID)
			local conf, reasons = confidence(ctx, e, itemID)
			-- Far above the vendor's price, most buyers just go to the vendor: often a
			-- hopeful listing rather than a real price.
			if sell > unitCost * 3 then
				conf = conf * 0.7
				reasons[#reasons + 1] = string.format("AH price is %dx the vendor's: buyers may just go to the vendor", sell / unitCost)
			end
			local where = v.vendor and (" from " .. v.vendor .. (v.zone and (" (" .. v.zone .. ")") or "")) or " from a vendor"
			out[#out + 1] = Profit:Finish({
				strategy = "vendorFlip", itemID = itemID, buyUnit = unitCost, qty = qty,
				sellUnit = sell, sellWhere = "ah", basis = basis, limited = v.limited,
				cost = unitCost * qty, revenue = Profit:Net(sell, qty, ctx.cut),
				slots = slotsFor(ctx, itemID, qty), confidence = conf, reasons = reasons,
				action = "Buy" .. where .. ", post on the AH",
			})
		end
	end
	return out
end

-- Cheapest way to get one of an item: the AH or a vendor.
local function unitPrice(ctx, itemID)
	local e = ctx.entries and ctx.entries[itemID]
	local best = e and e.last
	local v = ctx.vendorItems and ctx.vendorItems[itemID]
	if v and v.price and v.price > 0 and not v.limited then
		local vu = v.price / (v.per or 1)
		if not best or vu < best then best = vu end
	end
	return best
end
Strategies.UnitPrice = unitPrice

-- Materials cost less than what the crafted item sells for.
function Strategies.craft(ctx)
	local out = {}
	for _, r in ipairs(ctx.recipes or {}) do
		local hidden = ctx.hideProfessions and r.profession and ctx.hideProfessions[r.profession]
		if r.creates and not hidden and (not ctx.known or ctx.known[r.id]) then
			local cost = 0
			for _, reagent in ipairs(r.reagents or {}) do
				local p = unitPrice(ctx, reagent.item)
				if not p then cost = nil break end
				cost = cost + p * reagent.count
			end
			local product = r.creates.item
			local made = ((r.creates.min or 1) + (r.creates.max or r.creates.min or 1)) / 2
			local e = ctx.entries and ctx.entries[product]
			local sell, basis = Profit:SellPrice(e, ctx.now, false)
			local revenue = sell and Profit:Net(sell, made, ctx.cut)
			local vendor = ctx.vendorSell and ctx.vendorSell(product)
			local where = "ah"
			if vendor and (not revenue or vendor * made > revenue) then
				revenue, sell, basis, where = vendor * made, vendor, "vendor price", "vendor"
			end
			if cost and revenue then
				local conf, reasons = 1, {}
				if where == "ah" then conf, reasons = confidence(ctx, e, product) end
				out[#out + 1] = Profit:Finish({
					strategy = "craft", itemID = product, recipeID = r.id, buyUnit = cost, qty = 1,
					sellUnit = sell, sellWhere = where, basis = basis, made = made,
					cost = cost, revenue = revenue, slots = 1, confidence = conf, reasons = reasons,
					known = ctx.known and true or nil,
					action = "Craft " .. (r.name or "it") .. (r.profession and (" (" .. r.profession .. ")") or ""),
				})
			end
		end
	end
	return out
end

-- Buy armor or weapons and disenchant them for more than they cost.
function Strategies.disenchant(ctx)
	local out = {}
	for itemID, e in pairs(ctx.entries or {}) do
		local info = e.last and ctx.item and ctx.item(itemID)
		if info and APG.Disenchant:CanDisenchant(info) then
			local value = APG.Disenchant:Value(info, function(mat)
				local me = ctx.entries[mat]
				return Profit:SellPrice(me, ctx.now, false)
			end)
			if value then
				local qty = e.lowQty or 1
				out[#out + 1] = Profit:Finish({
					strategy = "disenchant", itemID = itemID, buyUnit = e.last, qty = qty,
					sellUnit = value, sellWhere = "ah", basis = "expected materials",
					cost = e.last * qty, revenue = value * qty * (1 - ctx.cut),
					slots = 1, confidence = 0.8, reasons = { "disenchant results are random" },
					action = "Buy, disenchant, sell the materials",
				})
			end
		end
	end
	return out
end

-- Cheaper here than at the other house (faction vs neutral), after the other house's cut.
function Strategies.factionGap(ctx)
	local out = {}
	if not ctx.other then return out end
	for itemID, e in pairs(ctx.entries or {}) do
		local there = ctx.other[itemID]
		if e.last and there and there.seen and ctx.now - there.seen < 86400 then
			local sell, basis = Profit:SellPrice(there, ctx.now, false)
			if sell and sell > e.last then
				local qty = e.lowQty or 1
				local conf, reasons = confidence(ctx, there, itemID)
				local house = APG.Market:OtherHouse(ctx.house)
				out[#out + 1] = Profit:Finish({
					strategy = "factionGap", itemID = itemID, buyUnit = e.last, qty = qty,
					sellUnit = sell, sellWhere = house, basis = basis,
					cost = e.last * qty, revenue = Profit:Net(sell, qty, ctx.otherCut),
					slots = slotsFor(ctx, itemID, qty), confidence = conf, reasons = reasons,
					action = "Buy here, sell at the " .. house .. " AH",
				})
			end
		end
	end
	return out
end

-- Market reset: buy every cheap listing of a thin market and relist at the usual price.
-- Works on a ladder of listings (cheapest first). Buying the first k listings leaves the
-- next one as the new floor, so you relist just under it, or at the usual price if that's
-- lower. Picks the k that makes the most. Returns nil when no buyout pays.
--   { count (listings bought), units, cost, relist, revenue, profit, floor (next listing or nil) }
local LADDER_FRESH = 30 * 60 -- a searched ladder is trusted for 30 minutes
local RESET_MAX_DAYS = 14    -- skip resets that would take longer than this to sell

function Strategies.ResetPlan(rows, usual, cut, deposit)
	local best
	local units, cost = 0, 0
	for k, row in ipairs(rows) do
		units, cost = units + row.qty, cost + row.unit * row.qty
		local nextRow = rows[k + 1]
		local relist = usual
		if nextRow and nextRow.unit - 1 < relist then relist = nextRow.unit - 1 end
		if relist > row.unit then
			local revenue = relist * units * (1 - cut) - (deposit or 0)
			local profit = revenue - cost
			if profit > 0 and (not best or profit > best.profit) then
				best = { count = k, units = units, cost = cost, relist = relist, revenue = revenue,
					profit = profit, floor = nextRow and nextRow.unit or nil }
			end
		end
	end
	return best
end

-- A guessed ladder from the scan alone (cheapest price and how many are listed): the
-- cheapest listing, then the rest halfway between it and the usual price.
local function guessLadder(e, usual)
	local low = e.lowQty and e.lowQty > 0 and math.min(e.lowQty, e.qty) or 1
	local rows = { { unit = e.last, qty = low } }
	local rest = e.qty - low
	if rest > 0 then
		local unit = e.second or math.floor((e.last + usual) / 2)
		rows[2] = { unit = unit, qty = rest }
	end
	return rows
end

function Strategies.reset(ctx)
	local out = {}
	for itemID, e in pairs(ctx.entries or {}) do
		local usual = History:Median(e, 7, ctx.now)
		local d = History:Demand(e, ctx.now)
		if e.last and e.qty and e.qty > 0 and usual and e.last < usual * 0.9
			and History:DaysSeen(e, 7, ctx.now) >= 3 and d and d.sold > 0 then
			local ladder = ctx.ladders and ctx.ladders[itemID]
			local exact = ladder and ladder.rows and #ladder.rows > 0 and ctx.now - (ladder.t or 0) < LADDER_FRESH
			local rows = exact and ladder.rows or guessLadder(e, usual)
			local plan = Strategies.ResetPlan(rows, usual, ctx.cut, APG:Setting("deposit"))
			if plan then
				local perDay = d.sold / 7
				local days = plan.units / perDay
				if days <= RESET_MAX_DAYS then
					local conf, reasons = confidence(ctx, e, itemID)
					conf = conf * 0.8
					reasons[#reasons + 1] = "risky: others can relist under you while you sell"
					if not exact then
						conf = conf * 0.7
						reasons[#reasons + 1] = "cost is a guess from the scan: search the item for the real listings"
					end
					if days > 7 then
						conf = conf * 0.7
						reasons[#reasons + 1] = string.format("about %d days to sell them all", math.ceil(days))
					end
					out[#out + 1] = Profit:Finish({
						strategy = "reset", itemID = itemID, qty = plan.units, buyUnit = plan.cost / plan.units,
						sellUnit = plan.relist, sellWhere = "ah", usual = usual, exact = exact or nil,
						basis = plan.floor and "just under the next listing" or "7-day median",
						listings = plan.count, floor = plan.floor, daysToSell = days,
						cost = plan.cost, revenue = plan.revenue,
						slots = slotsFor(ctx, itemID, plan.units), confidence = conf, reasons = reasons,
						action = plan.floor
							and string.format("Buy the %d listed under %s, relist at %s", plan.units,
								APG:Money(plan.floor, true), APG:Money(plan.relist, true))
							or string.format("Buy all %d listed, relist at %s", plan.units, APG:Money(plan.relist, true)),
					})
				end
			end
		end
	end
	return out
end

------------------------------------------------------------------------------
-- All finders together, best first
------------------------------------------------------------------------------

-- Grey (poor quality) items only sell to vendors, so they're never an AH opportunity.
local function isJunk(ctx, itemID)
	local info = ctx.item and ctx.item(itemID)
	return info ~= nil and info.quality == 0
end
Strategies.IsJunk = isJunk

-- Marks whether an opportunity that sells on the AH shows signs of selling:
-- o.sold (units gone from the AH this week), o.dead (tracked 2+ days, none gone).
local function demand(ctx, o)
	if o.sellWhere == "vendor" or o.strategy == "disenchant" then return end
	local entries = o.strategy == "factionGap" and ctx.other or ctx.entries
	local d = APG.History:Demand(entries and entries[o.itemID], ctx.now)
	if not d then return end
	o.sold, o.tracked = d.sold, d.tracked
	o.dead = d.tracked >= 2 and d.sold == 0
end
Strategies.Demand = demand

-- The noise filter (APG.db.settings.noise): hide what shows no sign of selling, and
-- anything below a minimum confidence.
local function keep(o, noise)
	if noise.hideDead and o.dead then return false end
	if (o.confidence or 1) < (noise.minSure or 0) then return false end
	return true
end
Strategies.Keep = keep

function Strategies:FindAll(ctx, only)
	local all, minProfit = {}, APG:Setting("minProfit")
	local noise = APG:Setting("noise") or {}
	for _, name in ipairs(self.ORDER) do
		if not only or only == name then
			local ok, found = pcall(self[name], ctx)
			if ok then
				for _, o in ipairs(found) do
					demand(ctx, o)
					local junk = o.sellWhere ~= "vendor" and isJunk(ctx, o.itemID)
					if not junk and o.profit >= minProfit and keep(o, noise) then all[#all + 1] = o end
				end
			elseif APG.Print then
				APG:Print("%s finder failed: %s", name, tostring(found))
			end
		end
	end
	table.sort(all, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.itemID < b.itemID
	end)
	return all
end
