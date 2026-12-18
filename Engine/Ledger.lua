-- Auctionator Profit Guide
-- Ledger: what you bought and sold, profit per strategy, and how often things sell.
--   db.ledger.entries  list of { t, kind = "buy"|"sell"|"fee"|"craft"|"expense", item, qty, copper, cost,
--                      strategy, where, held, estimated, inferred, category }
--                      copper is what was paid (buy), received after the AH cut (sell),
--                      lost to fees (fee: fee = "cut"|"deposit", house), or spent on something
--                      that isn't an item (expense: category = "repairs", "flights"...); cost is
--                      a sale's purchase cost, when we saw the purchase; held is seconds from buy to sale
--   db.ledger.lots     [itemID] = list of { qty, unit, strategy, t, estimated }: bought (or crafted) and not yet sold
-- Every purchase is recorded. One that's no opportunity and no material of your recipes is
-- "personal": it counts as spending, and stays out of your business profit and stock, but
-- it can still become a material if you craft with it.
-- Crafting turns material lots into a lot of the product, at what the materials cost.
-- A crafted item sold with no craft on record (the cast was missed) is matched to the
-- materials you bought that are no longer in your bags (inferred). Materials we never saw
-- bought (and sales of crafted things made before tracking) are priced with
-- Ledger.estimateMaterial / estimateCost, set by the game side, and marked estimated.
-- The game side also sets Ledger.inferRecipe(product) -> { made, reagents } (a recipe one
-- of your characters knows) and Ledger.heldCount(itemID) (how many you have now).
--   db.ledger.speed    [itemID] = { sold = n, expired = n }: your own AH listings
--   db.ledger.speedBy  [strategy] = { sold = n, expired = n }: the same, per strategy
--   db.ledger.posted   [itemID] = list of { t, qty, deposit, house }: your listings still up
-- Sales use the oldest purchase first, so profit lands on the strategy that bought it.

local ADDON, APG = ...

local Ledger = {}
APG.Ledger = Ledger

local MAX_ENTRIES = 3000

function Ledger:Data()
	local l = APG.db.ledger
	if not l then
		l = {}
		APG.db.ledger = l
	end
	for _, key in ipairs({ "entries", "lots", "speed", "speedBy", "posted" }) do
		l[key] = l[key] or {}
	end
	return l
end

local function add(entry)
	local entries = Ledger:Data().entries
	entries[#entries + 1] = entry
	while #entries > MAX_ENTRIES do table.remove(entries, 1) end
	return entry
end

-- A purchase: `total` copper for `qty` of itemID, made for `strategy` (or "other").
function Ledger:Buy(itemID, qty, total, strategy, now)
	if type(itemID) ~= "number" or not qty or qty <= 0 or not total then return end
	strategy = strategy or "other"
	local lots = self:Data().lots
	lots[itemID] = lots[itemID] or {}
	now = now or APG:Now()
	table.insert(lots[itemID], { qty = qty, unit = total / qty, strategy = strategy, t = now })
	return add({ t = now, kind = "buy", item = itemID, qty = qty, copper = total, strategy = strategy })
end

-- A sale: received `net` copper (after fees) for `qty` of itemID. where: "ah" or "vendor".
-- Matched against open purchases, oldest first; any part we never saw bought is "untracked".
function Ledger:Sell(itemID, qty, net, where, now)
	if not qty or qty <= 0 or not net then return end
	now = now or APG:Now()
	local lots = type(itemID) == "number" and self:Data().lots[itemID]
	local left, unitNet, out = qty, net / qty, {}
	while lots and left > 0 and lots[1] do
		local lot = lots[1]
		local take = math.min(left, lot.qty)
		out[#out + 1] = add({ t = now, kind = "sell", item = itemID, qty = take, copper = unitNet * take,
			cost = lot.unit * take, strategy = lot.strategy, where = where, held = lot.t and now - lot.t,
			estimated = lot.estimated })
		lot.qty = lot.qty - take
		left = left - take
		if lot.qty <= 0 then table.remove(lots, 1) end
	end
	if lots and not lots[1] then self:Data().lots[itemID] = nil end
	if left > 0 then
		-- Crafted without a craft on record: the materials you bought that are gone from your bags.
		local cost, estimated = self:InferCraft(itemID, left)
		-- Or something you crafted before tracking: count it at what its materials cost now.
		local unit = not cost and Ledger.estimateCost and type(itemID) == "number" and Ledger.estimateCost(itemID)
		if cost then
			out[#out + 1] = add({ t = now, kind = "sell", item = itemID, qty = left, copper = unitNet * left,
				cost = cost, strategy = "craft", where = where, inferred = true, estimated = estimated or nil })
		elseif unit then
			out[#out + 1] = add({ t = now, kind = "sell", item = itemID, qty = left, copper = unitNet * left,
				cost = unit * left, strategy = "craft", where = where, estimated = true })
		else
			out[#out + 1] = add({ t = now, kind = "sell", item = itemID, qty = left, copper = unitNet * left,
				strategy = "untracked", where = where })
		end
	end
	return out
end

-- Takes qty of itemID out of your purchases, oldest first. Returns what the taken part
-- cost and how many weren't covered by purchases we saw.
function Ledger:Take(itemID, qty)
	local all = self:Data().lots
	local lots, cost, left = all[itemID], 0, qty
	while lots and left > 0 and lots[1] do
		local lot = lots[1]
		local take = math.min(left, lot.qty)
		cost, left, lot.qty = cost + lot.unit * take, left - take, lot.qty - take
		if lot.qty <= 0 then table.remove(lots, 1) end
	end
	if lots and not lots[1] then all[itemID] = nil end
	return cost, left
end

-- How many of itemID you bought (and haven't sold or crafted with) that aren't in your bags
-- or bank any more: used up, most likely in a craft.
function Ledger:Gone(itemID)
	local lots, qty = self:Data().lots[itemID], 0
	for _, lot in ipairs(lots or {}) do qty = qty + lot.qty end
	local held = Ledger.heldCount and Ledger.heldCount(itemID)
	if type(held) == "number" then qty = qty - held end
	return math.max(0, qty)
end

-- Selling qty of a product with no lot of it: if one of your recipes makes it and some of its
-- materials you bought are gone, it was crafted from them. Takes those materials and returns
-- what they cost (plus today's price for any part not covered, marked estimated), or nil.
function Ledger:InferCraft(product, qty)
	local r = Ledger.inferRecipe and type(product) == "number" and Ledger.inferRecipe(product)
	if not (r and r.reagents and r.reagents[1]) then return nil end
	local any = false
	for _, g in ipairs(r.reagents) do
		if self:Gone(g.item) > 0 then any = true end
	end
	if not any then return nil end
	local runs = qty / (r.made or 1)
	local cost, estimated = 0, false
	for _, g in ipairs(r.reagents) do
		local need = g.count * runs
		local take = math.min(need, self:Gone(g.item))
		if take > 0 then cost = cost + self:Take(g.item, take) end
		if need > take then
			local unit = Ledger.estimateMaterial and Ledger.estimateMaterial(g.item)
			cost, estimated = cost + (unit or 0) * (need - take), true
		end
	end
	return cost, estimated
end

-- Money spent on something that isn't an item: repairs, training, flights, postage...
function Ledger:Expense(category, copper, now)
	if type(copper) ~= "number" or copper <= 0 then return end
	return add({ t = now or APG:Now(), kind = "expense", category = category or "other", copper = copper })
end

-- You crafted `made` of product from reagents ({ { item, count } }): the materials become
-- a lot of the product, for the Crafting strategy.
function Ledger:Craft(product, made, reagents, now)
	if type(product) ~= "number" or not made or made <= 0 then return end
	now = now or APG:Now()
	local cost, estimated = 0, false
	for _, r in ipairs(reagents or {}) do
		local paid, missing = self:Take(r.item, r.count)
		cost = cost + paid
		if missing > 0 then
			local unit = Ledger.estimateMaterial and Ledger.estimateMaterial(r.item) or 0
			cost, estimated = cost + unit * missing, true
		end
	end
	local lots = self:Data().lots
	lots[product] = lots[product] or {}
	table.insert(lots[product], { qty = made, unit = cost / made, strategy = "craft", t = now,
		estimated = estimated or nil })
	return add({ t = now, kind = "craft", item = product, qty = made, copper = cost, strategy = "craft",
		estimated = estimated or nil })
end

-- Money lost to the AH: its cut of a sale, or a deposit kept when a listing expired.
function Ledger:Fee(fee, copper, itemID, house, now)
	if type(copper) ~= "number" or copper <= 0 then return end
	return add({ t = now or APG:Now(), kind = "fee", fee = fee, copper = copper, item = itemID, house = house })
end

-- You put an item up on the AH (deposit in copper, if known).
function Ledger:Posted(itemID, qty, deposit, house, now)
	if type(itemID) ~= "number" then return end
	local posted = self:Data().posted
	local list = posted[itemID] or {}
	posted[itemID] = list
	list[#list + 1] = { t = now or APG:Now(), qty = qty or 1, deposit = deposit or 0, house = house }
	while #list > 50 do table.remove(list, 1) end
end

-- Your AH listing sold or expired: feeds sale speed, and an expiry costs the deposit.
-- Call before Sell, so the strategy of the item's oldest purchase is still known.
function Ledger:Listing(itemID, outcome, now)
	if type(itemID) ~= "number" then return end
	local data = self:Data()
	local s = data.speed[itemID] or { sold = 0, expired = 0 }
	data.speed[itemID] = s
	local lots = data.lots[itemID]
	local strategy = lots and lots[1] and lots[1].strategy
		or (Ledger.estimateCost and Ledger.estimateCost(itemID) and "craft") or "untracked"
	local b = data.speedBy[strategy] or { sold = 0, expired = 0 }
	data.speedBy[strategy] = b
	local key = outcome == "sold" and "sold" or "expired"
	s[key], b[key] = s[key] + 1, b[key] + 1
	local posted = data.posted[itemID]
	local p = posted and table.remove(posted, 1)
	if posted and not posted[1] then data.posted[itemID] = nil end
	if key == "expired" and p then self:Fee("deposit", p.deposit, itemID, p.house, now) end
end

-- Share of your listings of an item that sold, once there are at least two results.
function Ledger:SellThrough(itemID)
	local s = APG.db.ledger and APG.db.ledger.speed[itemID]
	if not s or s.sold + s.expired < 2 then return nil end
	return s.sold / (s.sold + s.expired)
end

-- Business entries: everything but what you bought for yourself (and later sold).
local function business(e) return e.strategy ~= "personal" end
Ledger.business = business

-- Totals since a time. Per strategy { spent, earned, cost, profit, sales, held, timed };
-- total adds fees (all, cut, deposit, and cut per house), untracked sales, holding
-- (what unsold purchases cost), personal (bought for yourself), and expenses (repairs,
-- flights...; expenseBy per category). Personal buys and sales stay out of total.
function Ledger:Summary(since)
	since = since or 0
	local data = self:Data()
	local by = {}
	local total = { spent = 0, earned = 0, cost = 0, profit = 0, sales = 0, untracked = 0, holding = 0, estimated = 0,
		fees = 0, cut = 0, deposit = 0, cutBy = {}, held = 0, timed = 0, personal = 0, expenses = 0, expenseBy = {} }
	local function bucket(name)
		by[name] = by[name] or { spent = 0, earned = 0, cost = 0, profit = 0, sales = 0, held = 0, timed = 0 }
		return by[name]
	end
	for _, e in ipairs(data.entries) do
		if e.t >= since then
			if e.kind == "buy" then
				bucket(e.strategy).spent = bucket(e.strategy).spent + e.copper
				if business(e) then
					total.spent = total.spent + e.copper
				else
					total.personal = total.personal + e.copper
				end
			elseif e.kind == "expense" then
				total.expenses = total.expenses + e.copper
				total.expenseBy[e.category] = (total.expenseBy[e.category] or 0) + e.copper
			elseif e.kind == "sell" then
				if e.cost then
					for _, b in ipairs(business(e) and { bucket(e.strategy), total } or { bucket(e.strategy) }) do
						b.earned = b.earned + e.copper
						b.cost = b.cost + e.cost
						b.profit = b.profit + e.copper - e.cost
						b.sales = b.sales + 1
						if e.held then b.held, b.timed = b.held + e.held, b.timed + 1 end
					end
					if e.estimated and business(e) then total.estimated = total.estimated + 1 end
				else
					total.untracked = total.untracked + e.copper
				end
			elseif e.kind == "fee" then
				total.fees = total.fees + e.copper
				if e.fee == "cut" then
					total.cut = total.cut + e.copper
					local house = e.house or "faction"
					total.cutBy[house] = (total.cutBy[house] or 0) + e.copper
				else
					total.deposit = total.deposit + e.copper
				end
			end
		end
	end
	-- Lost deposits come out of profit; the cut is already taken out of each sale.
	total.profit = total.profit - total.deposit
	for _, lots in pairs(data.lots) do
		for _, lot in ipairs(lots) do
			if business(lot) then total.holding = total.holding + lot.unit * lot.qty end
		end
	end
	return by, total
end

-- Profit per day for the last `days` days, oldest first (today last).
function Ledger:Daily(days, now)
	now = now or APG:Now()
	local today = APG.History:Day(now)
	local out = {}
	for i = 1, days do out[i] = 0 end
	for _, e in ipairs(self:Data().entries) do
		local i = days - (today - APG.History:Day(e.t))
		if i >= 1 and i <= days then
			if e.kind == "sell" and e.cost and business(e) then
				out[i] = out[i] + e.copper - e.cost
			elseif e.kind == "fee" and e.fee == "deposit" then
				out[i] = out[i] - e.copper
			end
		end
	end
	return out
end

-- What you hold for business: one row per item, { item, qty, cost, since, strategy }, oldest
-- first. Things you bought for yourself aren't stock.
function Ledger:Stock()
	local out = {}
	for itemID, lots in pairs(self:Data().lots) do
		local row = { item = itemID, qty = 0, cost = 0 }
		for _, lot in ipairs(lots) do
			if business(lot) then
				row.qty = row.qty + lot.qty
				row.cost = row.cost + lot.unit * lot.qty
				if lot.t and (not row.since or lot.t < row.since) then row.since = lot.t end
				row.strategy = row.strategy or lot.strategy
			end
		end
		if row.qty > 0 then out[#out + 1] = row end
	end
	table.sort(out, function(a, b) return (a.since or 0) < (b.since or 0) end)
	return out
end

-- What to do with stock you've held a while. cost: what you paid; worth: what it would
-- bring on the AH after the cut (or nil); vendor: what a vendor pays for all of it.
function Ledger.Advice(cost, worth, vendor, days)
	if days and days < 3 then return "Fresh" end
	if vendor and vendor > 0 and (not worth or vendor >= worth) then return "Vendor it" end
	if not worth then return "Hold" end
	if worth >= cost then return "Relist" end
	return "Relist (loss)"
end

-- Items worth buying again: sold at least twice, at a profit, and quickly (2 days or
-- less on average, when we know). List of { item, profit, sales, days }, best first.
function Ledger:Restock(since)
	local per = {}
	for _, e in ipairs(self:Data().entries) do
		if e.kind == "sell" and e.cost and business(e) and e.t >= (since or 0) then
			local p = per[e.item] or { item = e.item, profit = 0, sales = 0, held = 0, timed = 0 }
			per[e.item] = p
			p.profit, p.sales = p.profit + e.copper - e.cost, p.sales + 1
			if e.held then p.held, p.timed = p.held + e.held, p.timed + 1 end
		end
	end
	local list = {}
	for _, p in pairs(per) do
		p.days = p.timed > 0 and p.held / p.timed / 86400 or nil
		if p.sales >= 2 and p.profit > 0 and (not p.days or p.days <= 2) then list[#list + 1] = p end
	end
	table.sort(list, function(a, b) return a.profit > b.profit end)
	return list
end

-- Best and worst items by realized profit since a time: list of { item, profit }, best first.
function Ledger:ByItem(since)
	local per = {}
	for _, e in ipairs(self:Data().entries) do
		if e.kind == "sell" and e.cost and business(e) and e.t >= (since or 0) then
			per[e.item] = (per[e.item] or 0) + e.copper - e.cost
		end
	end
	local list = {}
	for item, profit in pairs(per) do list[#list + 1] = { item = item, profit = profit } end
	table.sort(list, function(a, b) return a.profit > b.profit end)
	return list
end

-- Where your money went since a time: { materials, trading, personal, expenses = { [category] = copper },
-- total }. materials: bought for crafting; trading: bought to resell; personal: for yourself.
function Ledger:Spending(since)
	local out = { materials = 0, trading = 0, personal = 0, expenses = {}, total = 0 }
	for _, e in ipairs(self:Data().entries) do
		if e.t >= (since or 0) then
			if e.kind == "buy" then
				local key = e.strategy == "craft" and "materials" or e.strategy == "personal" and "personal" or "trading"
				out[key], out.total = out[key] + e.copper, out.total + e.copper
			elseif e.kind == "expense" then
				out.expenses[e.category] = (out.expenses[e.category] or 0) + e.copper
				out.total = out.total + e.copper
			end
		end
	end
	return out
end

-- Crafted items you sold since a time, materials to sale: list of { item, sold, cost, earned,
-- profit, inferred, estimated }, best profit first. inferred/estimated count such sales.
function Ledger:Crafted(since)
	local per = {}
	for _, e in ipairs(self:Data().entries) do
		if e.kind == "sell" and e.cost and e.strategy == "craft" and e.t >= (since or 0) then
			local p = per[e.item] or { item = e.item, sold = 0, cost = 0, earned = 0, profit = 0, inferred = 0, estimated = 0 }
			per[e.item] = p
			p.sold, p.cost, p.earned = p.sold + e.qty, p.cost + e.cost, p.earned + e.copper
			p.profit = p.earned - p.cost
			if e.inferred then p.inferred = p.inferred + 1 end
			if e.estimated then p.estimated = p.estimated + 1 end
		end
	end
	local list = {}
	for _, p in pairs(per) do list[#list + 1] = p end
	table.sort(list, function(a, b) return a.profit > b.profit end)
	return list
end
