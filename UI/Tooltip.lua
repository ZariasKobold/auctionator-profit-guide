-- Auctionator Profit Guide
-- Tooltip: adds the usual price, how steady it is, your sale speed, and the best current
-- opportunity to item tooltips.

local ADDON, APG = ...

local Tooltip = {}
APG.Tooltip = Tooltip

-- Lines for an item: list of { left, right }.
function Tooltip:Lines(itemID, now)
	now = now or APG:Now()
	local lines = {}
	local e = APG.History:Get(APG.Market:Key(), itemID)
	if e then
		local med = APG.History:Median(e, 7, now)
		if med then
			lines[#lines + 1] = { "Usual price (7 days)", APG:Money(med) }
		end
		local swing = APG.History:Volatility(e, 7, now)
		if swing then
			lines[#lines + 1] = { "Price swings", swing < 0.1 and "steady" or swing < 0.25 and "some" or "a lot" }
		end
	end
	local speed = APG.db.ledger and APG.db.ledger.speed[itemID]
	if speed and speed.sold + speed.expired > 0 then
		lines[#lines + 1] = { "Your listings sold", string.format("%d of %d", speed.sold, speed.sold + speed.expired) }
	end
	local o = APG.byItem and APG.byItem[itemID]
	if o then
		lines[#lines + 1] = { APG.Strategies.NAMES[o.strategy] or o.strategy, APG:Money(o.profit) .. " profit" }
	end
	return lines
end

local function addLines(tooltip, data)
	if not APG.db or not data then return end
	local itemID = APG:Number(data.id)
	if not itemID then return end
	local lines = Tooltip:Lines(itemID)
	if #lines == 0 then return end
	tooltip:AddLine("Profit Guide", 1, 0.82, 0)
	for _, l in ipairs(lines) do tooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1) end
end

table.insert(APG.onLoad, function()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			pcall(addLines, tooltip, data)
		end)
	end
end)
