-- Auctionator Profit Guide
-- Planner: given your gold and free bag slots, the best set of flips to make right now.
-- Greedy by return on investment (risk-adjusted), which is close to optimal when each
-- flip is small next to your budget, the usual case.

local ADDON, APG = ...

local Planner = {}
APG.Planner = Planner

-- Returns picks (best first) and totals { cost, profit, slots }.
function Planner:Plan(opportunities, gold, slots)
	local list = {}
	for _, o in ipairs(opportunities) do
		if o.profit > 0 then list[#list + 1] = o end
	end
	local function value(o)
		return (o.cost > 0 and o.profit / o.cost or math.huge) * (o.confidence or 1)
	end
	table.sort(list, function(a, b)
		local va, vb = value(a), value(b)
		if va ~= vb then return va > vb end
		return a.profit > b.profit
	end)
	local picks, total = {}, { cost = 0, profit = 0, slots = 0 }
	local seen = {}
	for _, o in ipairs(list) do
		-- One opportunity per item: two strategies buying the same listing would double count.
		if not seen[o.itemID] and total.cost + o.cost <= gold and (not slots or total.slots + o.slots <= slots) then
			seen[o.itemID] = true
			picks[#picks + 1] = o
			total.cost = total.cost + o.cost
			total.profit = total.profit + o.profit
			total.slots = total.slots + o.slots
		end
	end
	return picks, total
end
