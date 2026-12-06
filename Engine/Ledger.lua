-- Auctionator Profit Guide
-- Ledger: what you bought and sold, profit per strategy, and how often things sell.
--   db.ledger.entries  list of { t, kind = "buy"|"sell", item, qty, copper, cost, strategy, where }
--                      copper is what was paid (buy) or received after fees (sell);
--                      cost is a sale's purchase cost, when we saw the purchase
--   db.ledger.lots     [itemID] = list of { qty, unit, strategy }: bought and not yet sold
--   db.ledger.speed    [itemID] = { sold = n, expired = n }: your own AH listings
-- Sales use the oldest purchase first, so profit lands on the strategy that bought it.

local ADDON, APG = ...

local Ledger = {}
APG.Ledger = Ledger

local MAX_ENTRIES = 3000

function Ledger:Data()
	local l = APG.db.ledger
	if not l then
		l = { entries = {}, lots = {}, speed = {} }
		APG.db.ledger = l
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
	table.insert(lots[itemID], { qty = qty, unit = total / qty, strategy = strategy })
	return add({ t = now or APG:Now(), kind = "buy", item = itemID, qty = qty, copper = total, strategy = strategy })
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
			cost = lot.unit * take, strategy = lot.strategy, where = where })
		lot.qty = lot.qty - take
		left = left - take
		if lot.qty <= 0 then table.remove(lots, 1) end
	end
	if lots and not lots[1] then self:Data().lots[itemID] = nil end
	if left > 0 then
		out[#out + 1] = add({ t = now, kind = "sell", item = itemID, qty = left, copper = unitNet * left,
			strategy = "untracked", where = where })
	end
	return out
end

-- Your AH listing sold or expired: feeds sale speed.
function Ledger:Listing(itemID, outcome)
	if type(itemID) ~= "number" then return end
	local speed = self:Data().speed
	local s = speed[itemID] or { sold = 0, expired = 0 }
	speed[itemID] = s
	if outcome == "sold" then s.sold = s.sold + 1 else s.expired = s.expired + 1 end
end

-- Share of your listings of an item that sold, once there are at least two results.
function Ledger:SellThrough(itemID)
	local s = APG.db.ledger and APG.db.ledger.speed[itemID]
	if not s or s.sold + s.expired < 2 then return nil end
	return s.sold / (s.sold + s.expired)
end

-- Totals since a time: per strategy { spent, earned, cost, profit, sales }, plus open lots.
function Ledger:Summary(since)
	since = since or 0
	local data = self:Data()
	local by, total = {}, { spent = 0, earned = 0, profit = 0, untracked = 0, holding = 0 }
	local function bucket(name)
		by[name] = by[name] or { spent = 0, earned = 0, profit = 0, sales = 0 }
		return by[name]
	end
	for _, e in ipairs(data.entries) do
		if e.t >= since then
			if e.kind == "buy" then
				bucket(e.strategy).spent = bucket(e.strategy).spent + e.copper
				total.spent = total.spent + e.copper
			elseif e.kind == "sell" then
				if e.cost then
					local b = bucket(e.strategy)
					b.earned = b.earned + e.copper
					b.profit = b.profit + e.copper - e.cost
					b.sales = b.sales + 1
					total.earned = total.earned + e.copper
					total.profit = total.profit + e.copper - e.cost
				else
					total.untracked = total.untracked + e.copper
				end
			end
		end
	end
	for _, lots in pairs(data.lots) do
		for _, lot in ipairs(lots) do total.holding = total.holding + lot.unit * lot.qty end
	end
	return by, total
end

-- Best and worst items by realized profit since a time: list of { item, profit }, best first.
function Ledger:ByItem(since)
	local per = {}
	for _, e in ipairs(self:Data().entries) do
		if e.kind == "sell" and e.cost and e.t >= (since or 0) then
			per[e.item] = (per[e.item] or 0) + e.copper - e.cost
		end
	end
	local list = {}
	for item, profit in pairs(per) do list[#list + 1] = { item = item, profit = profit } end
	table.sort(list, function(a, b) return a.profit > b.profit end)
	return list
end
