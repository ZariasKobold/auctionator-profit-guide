-- Auctionator Profit Guide
-- History: our own price history per market and item, from full scans and Auctionator.
-- Auctionator's public API gives today's price only, so we keep the history we need:
--   db.history[marketKey][itemID] = {
--     days   = { [dayNumber] = lowest unit price seen that day },
--     last   = lowest unit price in the latest scan,
--     second = next-lowest unit price in the latest scan (what's left after you buy the cheapest),
--     lowQty = how many are listed at the lowest price,
--     qty    = total quantity listed,
--     seen   = time of the latest scan that saw it,
--     first  = when we first saw it,
--     changed = when its lowest price or quantity last changed (a listing that never
--              changes is sitting there unsold),
--     sold   = { [dayNumber] = units that vanished from the AH that day }: listings drop
--              when someone buys them (or they expire), so this is a sign of sales,
--   }

local ADDON, APG = ...

local History = {}
APG.History = History

local DAY = 86400

function History:Day(now)
	return math.floor((now or APG:Now()) / DAY)
end

function History:Market(key)
	local all = APG.db.history
	if not all then
		all = {}
		APG.db.history = all
	end
	local m = all[key]
	if not m then
		m = {}
		all[key] = m
	end
	return m
end

function History:Get(key, itemID)
	local all = APG.db.history
	return all and all[key] and all[key][itemID]
end

-- Records one scan's view of an item. second, lowQty, and qty are optional.
function History:Record(key, itemID, unit, now, second, lowQty, qty)
	if type(itemID) ~= "number" or type(unit) ~= "number" or unit <= 0 then return end
	now = now or APG:Now()
	local m = self:Market(key)
	local e = m[itemID]
	if not e then
		e = { days = {}, first = now }
		m[itemID] = e
	end
	e.first = e.first or now
	local day = self:Day(now)
	if not e.days[day] or unit < e.days[day] then e.days[day] = unit end
	-- Fewer listed than last time: some were bought (or expired).
	if type(qty) == "number" and type(e.qty) == "number" and qty < e.qty then
		e.sold = e.sold or {}
		e.sold[day] = (e.sold[day] or 0) + (e.qty - qty)
	end
	if e.last ~= unit or (qty and e.qty ~= qty) or not e.changed then e.changed = now end
	e.last, e.second, e.lowQty, e.qty, e.seen = unit, second, lowQty, qty, now
	return e
end

-- Prices from the last `days` days (today included), oldest first.
function History:Window(e, days, now)
	local out = {}
	if not e then return out end
	local today = self:Day(now)
	for d = today - days + 1, today do
		if e.days[d] then out[#out + 1] = e.days[d] end
	end
	return out
end

local function median(list)
	if #list == 0 then return nil end
	local sorted = {}
	for i, v in ipairs(list) do sorted[i] = v end
	table.sort(sorted)
	local mid = math.floor(#sorted / 2)
	if #sorted % 2 == 1 then return sorted[mid + 1] end
	return (sorted[mid] + sorted[mid + 1]) / 2
end
History.median = median

function History:Median(e, days, now)
	return median(self:Window(e, days, now))
end

function History:DaysSeen(e, days, now)
	return #self:Window(e, days, now)
end

-- How much the price swings: standard deviation over mean (0 = steady).
function History:Volatility(e, days, now)
	local list = self:Window(e, days, now)
	if #list < 2 then return nil end
	local sum = 0
	for _, v in ipairs(list) do sum = sum + v end
	local mean = sum / #list
	local sq = 0
	for _, v in ipairs(list) do sq = sq + (v - mean) ^ 2 end
	return math.sqrt(sq / #list) / mean
end

-- Signs of demand: { sold = units gone from the AH in the last 7 days, tracked = days
-- since we first saw it, still = days its listing hasn't changed }. Nil without an entry.
function History:Demand(e, now)
	if not e then return nil end
	now = now or APG:Now()
	local today, sold = self:Day(now), 0
	for d, n in pairs(e.sold or {}) do
		if d > today - 7 then sold = sold + n end
	end
	return {
		sold = sold,
		tracked = e.first and (now - e.first) / DAY or 0,
		still = e.changed and (now - e.changed) / DAY or 0,
	}
end

-- Drops days older than the history setting, and items not seen in that time.
function History:Prune(now)
	local all = APG.db.history
	if not all then return end
	local keep = APG:Setting("historyDays")
	local oldest = self:Day(now) - keep + 1
	for _, m in pairs(all) do
		for itemID, e in pairs(m) do
			for d in pairs(e.days) do
				if d < oldest then e.days[d] = nil end
			end
			for d in pairs(e.sold or {}) do
				if d < oldest then e.sold[d] = nil end
			end
			if next(e.days) == nil then m[itemID] = nil end
		end
	end
end
