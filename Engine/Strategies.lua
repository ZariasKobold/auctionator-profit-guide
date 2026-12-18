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

-- Crafting in batches. Buying 1000 of a material costs more per unit than buying the
-- cheapest 12, so a batch buys each material cheapest first and stops at the first craft
-- whose materials cost more than it sells for.
local LADDER_FRESH = 30 * 60 -- a searched ladder is trusted for 30 minutes
Strategies.LADDER_FRESH = LADDER_FRESH
local CRAFT_MAX = 200        -- most crafts one batch plans

-- Where to get one material, cheapest first: { rows = { { unit, qty, vendor } }, exact }.
-- AH rows come from a searched ladder (exact), else are guessed from the scan: the
-- cheapest listing, then the rest at the next price. A vendor who sells it without a
-- limit caps the price: AH rows at or above it are dropped and the vendor row is endless.
local function materialSupply(ctx, itemID)
	local e = ctx.entries and ctx.entries[itemID]
	local ladder = ctx.ladders and ctx.ladders[itemID]
	local exact = ladder and ladder.rows and #ladder.rows > 0 and ctx.now - (ladder.t or 0) < LADDER_FRESH
	local rows = {}
	if exact then
		for _, row in ipairs(ladder.rows) do rows[#rows + 1] = { unit = row.unit, qty = row.qty } end
	elseif e and e.last then
		local low = (e.lowQty and e.lowQty > 0) and e.lowQty or 1
		if e.qty and e.qty > 0 and e.qty < low then low = e.qty end
		rows[1] = { unit = e.last, qty = low }
		local rest = e.qty and (e.qty - low) or math.huge
		if rest > 0 then rows[2] = { unit = e.second or e.last, qty = rest } end
	end
	local v = ctx.vendorItems and ctx.vendorItems[itemID]
	if v and v.price and v.price > 0 and not v.limited then
		local vu = v.price / (v.per or 1)
		local kept = {}
		for _, row in ipairs(rows) do
			if row.unit < vu then kept[#kept + 1] = row end
		end
		kept[#kept + 1] = { unit = vu, qty = math.huge, vendor = true }
		if #kept == 1 then exact = true end -- vendor only: the price is fixed
		rows = kept
	end
	return { rows = rows, exact = exact or false }
end
Strategies.MaterialSupply = materialSupply

-- Cost of the next n units from a supply, starting at cursor { i, used }. Returns the cost
-- and the cursor after, or nil when the supply runs out.
local function takeUnits(rows, cursor, n)
	local i, used, cost = cursor.i, cursor.used, 0
	while n > 0 do
		local row = rows[i]
		if not row then return nil end
		local take = math.min(n, row.qty - used)
		cost, n, used = cost + take * row.unit, n - take, used + take
		if used >= row.qty then i, used = i + 1, 0 end
	end
	return cost, { i = i, used = used }
end

-- Plans a batch. mats: list of { item, count, rows }. valueEach: what one craft brings in
-- after fees. Crafts while the next one still makes money, up to maxCrafts.
-- Returns { crafts, cost, first, stop, bought = { [item] = { qty, top } } }:
--   first  materials cost of the first craft (nil when even that can't be bought)
--   stop   "price" (next craft wouldn't pay), "supply" (not enough listed), or "max"
function Strategies.CraftBatch(mats, valueEach, maxCrafts)
	local cursors, bought = {}, {}
	for k, m in ipairs(mats) do
		cursors[k] = { i = 1, used = 0 }
		bought[m.item] = { qty = 0, top = 0 }
	end
	local crafts, cost, first, stop = 0, 0, nil, "max"
	while crafts < maxCrafts do
		local marginal, after = 0, {}
		for k, m in ipairs(mats) do
			local c, cur = takeUnits(m.rows, cursors[k], m.count)
			if not c then marginal = nil break end
			marginal, after[k] = marginal + c, cur
		end
		if not marginal then stop = "supply" break end
		if crafts == 0 then first = marginal end
		if marginal >= valueEach then stop = "price" break end
		for k, m in ipairs(mats) do
			-- The priciest row this craft reached (the cursor sits past it when a row ran out).
			local cur = after[k]
			local row = m.rows[cur.used > 0 and cur.i or cur.i - 1]
			local b = bought[m.item]
			b.qty = b.qty + m.count
			if row and row.unit > b.top then b.top = row.unit end
			cursors[k] = cur
		end
		crafts, cost = crafts + 1, cost + marginal
	end
	return { crafts = crafts, cost = cost, first = first, stop = stop, bought = bought }
end

local function itemName(ctx, itemID)
	local info = ctx.item and ctx.item(itemID)
	return info and info.name or ("item " .. itemID)
end

-- Materials cost less than what the crafted item sells for.
function Strategies.craft(ctx)
	local out = {}
	for _, r in ipairs(ctx.recipes or {}) do
		local hidden = ctx.hideProfessions and r.profession and ctx.hideProfessions[r.profession]
		if r.creates and not hidden and (not ctx.known or ctx.known[r.id]) then
			local mats, guessed = {}, {}
			for _, reagent in ipairs(r.reagents or {}) do
				local s = materialSupply(ctx, reagent.item)
				if #s.rows == 0 then mats = nil break end
				mats[#mats + 1] = { item = reagent.item, count = reagent.count, rows = s.rows, vendorOnly = s.rows[1].vendor }
				if not s.exact then guessed[#guessed + 1] = itemName(ctx, reagent.item) end
			end
			local product = r.creates.item
			local made = ((r.creates.min or 1) + (r.creates.max or r.creates.min or 1)) / 2
			local e = ctx.entries and ctx.entries[product]
			local sell, basis = Profit:SellPrice(e, ctx.now, false)
			local valueEach = sell and sell * made * (1 - ctx.cut)
			local vendor = ctx.vendorSell and ctx.vendorSell(product)
			local where = "ah"
			if vendor and (not valueEach or vendor * made > valueEach) then
				valueEach, sell, basis, where = vendor * made, vendor, "vendor price", "vendor"
			end
			if mats and valueEach then
				-- Vendors buy any number; the AH only about what sold there this week.
				local maxCrafts = CRAFT_MAX
				if where == "ah" then
					local d = History:Demand(e, ctx.now)
					maxCrafts = math.max(1, math.min(CRAFT_MAX, math.floor(((d and d.sold) or 0) / made)))
				end
				local plan = Strategies.CraftBatch(mats, valueEach, maxCrafts)
				if plan.first then
					local conf, reasons = 1, {}
					if where == "ah" then conf, reasons = confidence(ctx, e, product) end
					local crafts, cost = plan.crafts, plan.cost
					if crafts == 0 then crafts, cost = 1, plan.first end -- a loss: shown only if minProfit allows
					local revenue = where == "ah" and Profit:Net(sell, made * crafts, ctx.cut) or valueEach * crafts
					-- What to buy, and the most each material can cost before a craft stops paying.
					local shopping = {}
					for k, m in ipairs(mats) do
						local b = plan.bought[m.item]
						if b.qty > 0 then
							shopping[#shopping + 1] = { item = m.item, qty = b.qty, top = b.top, vendor = m.vendorOnly }
							local line = string.format("%d %s", b.qty, itemName(ctx, m.item))
							if m.vendorOnly then
								reasons[#reasons + 1] = "buy " .. line .. " from a vendor"
							else
								local others = 0
								for k2, m2 in ipairs(mats) do
									if k2 ~= k then others = others + m2.rows[1].unit * m2.count end
								end
								local breakEven = math.floor((valueEach - others) / m.count)
								reasons[#reasons + 1] = string.format("buy %s, up to %s each (pays up to %s)",
									line, APG:Money(b.top, true), APG:Money(breakEven, true))
							end
						end
					end
					if plan.stop == "price" and plan.crafts > 0 then
						reasons[#reasons + 1] = "stops there: the next craft's materials cost more than it brings in"
					elseif plan.stop == "supply" and plan.crafts > 0 then
						reasons[#reasons + 1] = "stops there: no more materials listed"
					elseif plan.stop == "max" and where == "ah" and crafts > 1 then
						reasons[#reasons + 1] = "about as many as sold on the AH this week"
					end
					if #guessed > 0 then
						conf = conf * 0.7
						reasons[#reasons + 1] = "material costs guessed from the scan: search " ..
							table.concat(guessed, ", ") .. " for the real listings"
					end
					out[#out + 1] = Profit:Finish({
						strategy = "craft", itemID = product, recipeID = r.id, buyUnit = cost / crafts, qty = crafts,
						sellUnit = sell, sellWhere = where, basis = basis, made = made,
						cost = cost, revenue = revenue, slots = slotsFor(ctx, product, math.ceil(made * crafts)),
						confidence = conf, reasons = reasons, shopping = shopping, exact = #guessed == 0 or nil,
						known = ctx.known and true or nil,
						action = "Craft " .. (crafts > 1 and (crafts .. "x ") or "") .. (r.name or "it") ..
							(r.profession and (" (" .. r.profession .. ")") or ""),
					})
				end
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
