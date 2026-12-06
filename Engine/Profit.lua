-- Auctionator Profit Guide
-- Profit: what something will really sell for, profit after the AH's cut, and how much
-- to trust the numbers.

local ADDON, APG = ...

local Profit = {}
APG.Profit = Profit

local History = APG.History

-- What an item will realistically sell for on the AH, per unit, and why.
-- buyingLowest: true when the opportunity is to buy the cheapest listing, so after you
-- buy it the floor is the second-lowest listing.
-- Never above the 7-day median: a price spike today isn't something to count on.
function Profit:SellPrice(e, now, buyingLowest)
	if not e or not e.last then return nil end
	local price, basis = e.last, "lowest listing"
	if buyingLowest then
		if e.second then
			price, basis = e.second, "next listing"
		else
			price, basis = nil, nil
		end
	end
	local med = History:Median(e, 7, now)
	if med and (not price or med < price) then
		price, basis = med, "7-day median"
	end
	return price, basis
end

-- Money you get from selling `qty` at `unit` on an AH with this cut, after the deposit.
function Profit:Net(unit, qty, cut)
	local gross = unit * qty
	return gross - gross * cut - APG:Setting("deposit")
end

-- Fills in profit, return on investment, and profit per bag slot on an opportunity
-- that has cost (total paid), revenue (total received, after fees), and slots.
function Profit:Finish(o)
	o.profit = o.revenue - o.cost
	o.roi = o.cost > 0 and o.profit / o.cost or 0
	o.slots = math.max(1, o.slots or 1)
	o.perSlot = o.profit / o.slots
	o.score = o.profit * (o.confidence or 1)
	return o
end

------------------------------------------------------------------------------
-- Confidence: 0 to 1, with the reasons it isn't 1.
------------------------------------------------------------------------------

local HOUR = 3600

-- e: the item's history entry. sellThrough: share of your listings that sold (or nil).
function Profit:Confidence(e, now, sellThrough)
	now = now or APG:Now()
	local score, reasons = 1, {}
	if not e then return 0.2, { "no price data" } end

	local age = e.seen and (now - e.seen) or nil
	if not age or age > 24 * HOUR then
		score = score * 0.5
		reasons[#reasons + 1] = "prices over a day old"
	elseif age > 2 * HOUR then
		score = score * 0.8
		reasons[#reasons + 1] = "prices a few hours old"
	end

	local days = History:DaysSeen(e, 7, now)
	if days < 3 then
		score = score * (0.5 + days * 0.15)
		reasons[#reasons + 1] = days .. (days == 1 and " day" or " days") .. " of price history"
	end

	local swing = History:Volatility(e, 7, now)
	if swing and swing > 0.25 then
		score = score * math.max(0.4, 1 - (swing - 0.25))
		reasons[#reasons + 1] = "price swings a lot"
	end

	if e.qty and e.qty < 3 then
		score = score * 0.8
		reasons[#reasons + 1] = "thin market"
	end

	-- Does it actually sell? Listings vanishing are a sign it does; the same listing
	-- sitting for days is a sign it doesn't.
	local demand = History:Demand(e, now)
	if demand then
		if demand.tracked < 2 then
			score = score * 0.85
			reasons[#reasons + 1] = "too new to tell if it sells"
		elseif demand.sold == 0 then
			score = score * 0.4
			reasons[#reasons + 1] = string.format("no sales seen in %d days", math.min(7, demand.tracked))
		elseif demand.still >= 2 then
			score = score * 0.6
			reasons[#reasons + 1] = string.format("cheapest listing unchanged for %d days", demand.still)
		end
	end

	if sellThrough then
		if sellThrough < 0.5 then
			score = score * (0.4 + sellThrough)
			reasons[#reasons + 1] = string.format("only %d%% of your listings sold", sellThrough * 100)
		end
	end

	return math.max(0.05, math.min(1, score)), reasons
end
