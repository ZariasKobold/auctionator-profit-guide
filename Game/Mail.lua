-- Auctionator Profit Guide
-- Mail: reads AH mail into the ledger.
--   sale invoices      -> a sale (price minus the AH cut) and a "sold" for sale speed
--   "Auction expired"  -> an "expired" for sale speed
--   won auctions       -> a purchase, when the item was one of our opportunities
-- Each mail is read once: we remember a fingerprint of it until it would expire.
-- Commodities bought outright (no mail) are caught by a hook on the purchase confirm.

local ADDON, APG = ...

local Mail = {}
APG.Mail = Mail

-- "Auction expired: %s" -> pattern capturing the item name.
local function subjectPattern(fmt)
	if type(fmt) ~= "string" then return nil end
	-- Escape magic characters (including %, so "%s" becomes "%%s"), then turn "%%s" into a capture.
	return "^" .. fmt:gsub("([%%%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end
Mail.subjectPattern = subjectPattern

local function header(i)
	local ok, _, _, sender, subject, money, _, daysLeft = pcall(GetInboxHeaderInfo, i)
	if not ok then return nil end
	return APG:Readable(sender), APG:Readable(subject), APG:Number(money), APG:Number(daysLeft)
end

local function invoice(i)
	if type(GetInboxInvoiceInfo) ~= "function" then return nil end
	local ok, kind, itemName, _, bid, _, _, consignment, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
	if not ok then return nil end
	return APG:Readable(kind), APG:Readable(itemName), APG:Number(bid), APG:Number(consignment), APG:Number(count)
end

-- Item attached to a mail (a won auction), as an ID.
local function attachment(i)
	if type(GetInboxItemLink) == "function" then
		local ok, link = pcall(GetInboxItemLink, i, 1)
		local id = ok and APG.Items:IDFromLink(link)
		if id then return id end
	end
	return nil
end

-- Reads one mail. Returns true if it was AH mail we recorded.
function Mail:ReadOne(i, now)
	local _, subject, money, daysLeft = header(i)
	if type(subject) ~= "string" then return false end
	local seen = APG.db.mailSeen
	local expires = now + (daysLeft or 30) * 86400
	local fingerprint = subject .. "|" .. tostring(money) .. "|" .. math.floor(expires / 3600)
	-- Allow an hour either way, since daysLeft is rounded.
	local fpPrev = subject .. "|" .. tostring(money) .. "|" .. (math.floor(expires / 3600) - 1)
	local fpNext = subject .. "|" .. tostring(money) .. "|" .. (math.floor(expires / 3600) + 1)
	if seen[fingerprint] or seen[fpPrev] or seen[fpNext] then return false end

	local kind, itemName, bid, consignment, count = invoice(i)
	local recorded = false
	if kind == "seller" and bid then
		local itemID = APG.Items:IDFromName(itemName)
		APG.Ledger:Listing(itemID, "sold", now)
		APG.Ledger:Sell(itemID or itemName, count or 1, bid - (consignment or 0), "ah", now)
		-- The cut tells us which house sold it: the neutral house takes far more.
		local house = (consignment and bid > 0 and consignment / bid > 0.1) and "neutral" or "faction"
		APG.Ledger:Fee("cut", consignment, itemID, house, now)
		recorded = true
	elseif kind == "buyer" and bid then
		local itemID = attachment(i) or APG.Items:IDFromName(itemName)
		local o = itemID and APG.byItem[itemID]
		if o then
			APG.Ledger:Buy(itemID, count or o.qty or 1, bid, o.strategy, now)
		end
		recorded = true
	else
		local expired = subjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
		local name = expired and subject:match(expired)
		if name then
			APG.Ledger:Listing(APG.Items:IDFromName(name), "expired", now)
			recorded = true
		end
	end
	if recorded then seen[fingerprint] = expires end
	return recorded
end

function Mail:ReadInbox(now)
	if type(GetInboxNumItems) ~= "function" or type(GetInboxHeaderInfo) ~= "function" then return 0 end
	now = now or APG:Now()
	APG.db.mailSeen = APG.db.mailSeen or {}
	for fp, expires in pairs(APG.db.mailSeen) do
		if expires < now then APG.db.mailSeen[fp] = nil end
	end
	local ok, n = pcall(GetInboxNumItems)
	n = ok and APG:Number(n) or 0
	local count = 0
	for i = 1, n do
		if self:ReadOne(i, now) then count = count + 1 end
	end
	return count
end

------------------------------------------------------------------------------
-- Commodity purchases (stackable goods go straight to your bags, with no mail)
------------------------------------------------------------------------------

local lastQuote -- { unit, total } from the latest commodity price quote

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.MAIL_INBOX_UPDATE()
	if APG.db then Mail:ReadInbox() end
end

function handlers.COMMODITY_PRICE_UPDATED(unit, total)
	lastQuote = { unit = APG:Number(unit), total = APG:Number(total) }
end

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

function Mail:OnCommodityPurchase(itemID, qty)
	itemID, qty = APG:Number(itemID), APG:Number(qty)
	local o = itemID and APG.byItem[itemID]
	if not (o and qty and lastQuote and lastQuote.total) then return end
	APG.Ledger:Buy(itemID, qty, lastQuote.total, o.strategy)
	lastQuote = nil
end

------------------------------------------------------------------------------
-- Posting: remembers each listing and its deposit, so an expired one counts as a fee.
-- Auctionator posts through the same C_AuctionHouse calls.
------------------------------------------------------------------------------

local function locationItemID(location)
	if not (C_Item and C_Item.GetItemID) then return nil end
	local ok, id = pcall(C_Item.GetItemID, location)
	return ok and APG:Number(id) or nil
end

local function deposit(fn, ...)
	if type(fn) ~= "function" then return 0 end
	local ok, d = pcall(fn, ...)
	return ok and APG:Number(d) or 0
end

function Mail:OnPostCommodity(location, duration, qty)
	local itemID = locationItemID(location)
	qty = APG:Number(qty) or 1
	if not itemID then return end
	local d = deposit(C_AuctionHouse.CalculateCommodityDeposit, itemID, duration, qty)
	APG.Ledger:Posted(itemID, qty, d, APG.Market.house)
end

function Mail:OnPostItem(location, duration, qty)
	local itemID = locationItemID(location)
	qty = APG:Number(qty) or 1
	if not itemID then return end
	local d = deposit(C_AuctionHouse.CalculateItemDeposit, location, duration, qty)
	APG.Ledger:Posted(itemID, qty, d, APG.Market.house)
end

table.insert(APG.onLoad, function()
	if type(hooksecurefunc) == "function" and C_AuctionHouse then
		if type(C_AuctionHouse.PostCommodity) == "function" then
			hooksecurefunc(C_AuctionHouse, "PostCommodity", function(...)
				if APG.db then pcall(Mail.OnPostCommodity, Mail, ...) end
			end)
		end
		if type(C_AuctionHouse.PostItem) == "function" then
			hooksecurefunc(C_AuctionHouse, "PostItem", function(...)
				if APG.db then pcall(Mail.OnPostItem, Mail, ...) end
			end)
		end
	end
	if type(hooksecurefunc) == "function" and C_AuctionHouse and type(C_AuctionHouse.ConfirmCommoditiesPurchase) == "function" then
		hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty)
			if APG.db then Mail:OnCommodityPurchase(itemID, qty) end
		end)
	end
end)
