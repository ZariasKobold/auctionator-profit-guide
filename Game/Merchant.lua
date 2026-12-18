-- Auctionator Profit Guide
-- Merchant: learns what vendors sell and for how much, marks items worth reselling on the
-- vendor window, and puts vendor flips and vendor sales in the ledger.
--   db.vendors[itemID] = { price, per, limited, vendor, zone, seen }
--     price is for `per` items; limited is the stock of a limited-supply item

local ADDON, APG = ...

local Merchant = {}
APG.Merchant = Merchant

-- Reads merchant item i: itemID, price, per, stock (or -1 if unlimited), extended cost.
function Merchant:Read(i)
	local itemID
	if type(GetMerchantItemID) == "function" then
		local ok, id = pcall(GetMerchantItemID, i)
		itemID = ok and APG:Number(id)
	end
	if not itemID and type(GetMerchantItemLink) == "function" then
		local ok, link = pcall(GetMerchantItemLink, i)
		itemID = ok and APG.Items:IDFromLink(link) or nil
	end
	if not itemID then return nil end

	local price, per, stock, extended
	if C_MerchantFrame and type(C_MerchantFrame.GetItemInfo) == "function" then
		local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
		if ok and type(info) == "table" and not APG:IsSecret(info) then
			price, per, stock = APG:Number(info.price), APG:Number(info.stackCount), APG:Number(info.numAvailable)
			extended = APG:Readable(info.hasExtendedCost)
		end
	end
	if not price and type(GetMerchantItemInfo) == "function" then
		local ok, _, _, p, q, n, _, _, ext = pcall(GetMerchantItemInfo, i)
		if ok then
			price, per, stock, extended = APG:Number(p), APG:Number(q), APG:Number(n), APG:Readable(ext)
		end
	end
	if not price then return nil end
	return itemID, price, per or 1, stock or -1, extended == true
end

local function numItems()
	if type(GetMerchantNumItems) ~= "function" then return 0 end
	local ok, n = pcall(GetMerchantNumItems)
	return ok and APG:Number(n) or 0
end

-- Learns everything this vendor sells for gold.
function Merchant:Learn(now)
	now = now or APG:Now()
	APG.db.vendors = APG.db.vendors or {}
	local okV, vendor = pcall(UnitName, "npc")
	local okZ, zone = pcall(GetZoneText)
	vendor, zone = okV and APG:Readable(vendor), okZ and APG:Readable(zone)
	local learned = 0
	for i = 1, numItems() do
		local itemID, price, per, stock, extended = self:Read(i)
		if itemID and price > 0 and not extended then
			APG.db.vendors[itemID] = {
				price = price, per = per, limited = stock >= 0 and stock or nil,
				vendor = type(vendor) == "string" and vendor or nil,
				zone = type(zone) == "string" and zone or nil, seen = now,
			}
			learned = learned + 1
		end
	end
	return learned
end

------------------------------------------------------------------------------
-- Vendor window marks
------------------------------------------------------------------------------

local marks = {}

function Merchant:UpdateMarks()
	local perPage = MERCHANT_ITEMS_PER_PAGE or 10
	local page = (MerchantFrame and MerchantFrame.page) or 1
	for i = 1, perPage do
		local button = _G["MerchantItem" .. i .. "ItemButton"]
		if button then
			local index = (page - 1) * perPage + i
			local itemID = self:Read(index)
			local o = itemID and APG.byItem[itemID]
			local show = o and o.strategy == "vendorFlip"
			local mark = marks[i]
			if show and not mark then
				mark = button:CreateTexture(nil, "OVERLAY")
				mark:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
				mark:SetSize(14, 14)
				mark:SetPoint("TOPRIGHT", button, "TOPRIGHT", 2, 2)
				marks[i] = mark
			end
			if mark then mark:SetShown(show and true or false) end
		end
	end
end

------------------------------------------------------------------------------
-- Ledger: everything bought from vendors, and items you bought or crafted sold back to them
-- (from the buyback list)
------------------------------------------------------------------------------

local function buybackList()
	local list = {}
	if type(GetNumBuybackItems) ~= "function" then return list end
	local ok, n = pcall(GetNumBuybackItems)
	n = ok and APG:Number(n) or 0
	for i = 1, n do
		local okInfo, _, _, price, qty = pcall(GetBuybackItemInfo, i)
		local okLink, link = pcall(GetBuybackItemLink, i)
		local itemID = okLink and APG.Items:IDFromLink(link)
		price, qty = okInfo and APG:Number(price), okInfo and APG:Number(qty)
		if itemID and price and qty then
			list[#list + 1] = { itemID = itemID, price = price, qty = qty }
		end
	end
	return list
end

local function signature(l) return l.itemID .. ":" .. l.price .. ":" .. l.qty end

-- Sales this visit = buyback entries that weren't there when the window opened.
function Merchant:RecordVendorSales(before, after, now)
	local counts = {}
	for _, l in ipairs(before or {}) do counts[signature(l)] = (counts[signature(l)] or 0) + 1 end
	local lots = APG.Ledger:Data().lots
	for _, l in ipairs(after) do
		local sig = signature(l)
		if (counts[sig] or 0) > 0 then
			counts[sig] = counts[sig] - 1
		elseif lots[l.itemID] or (APG.Ledger.inferRecipe and APG.Ledger.inferRecipe(l.itemID)) then
			-- Only items you bought or can craft: selling looted junk isn't a trade.
			APG.Ledger:Sell(l.itemID, l.qty, l.price, "vendor", now)
		end
	end
end

local buybackAtOpen

-- Which strategy a vendor purchase is for: a vendor flip, a material of your recipes, or yourself.
function Merchant:BuyStrategy(itemID)
	local o = APG.byItem[itemID]
	if o and o.strategy == "vendorFlip" then return "vendorFlip" end
	if APG.Professions:Materials()[itemID] then return "craft" end
	return "personal"
end

function Merchant:OnBuy(index, qty, now)
	local itemID, price, per = self:Read(index)
	if not itemID or not price or price <= 0 then return end
	qty = APG:Number(qty) or per
	local total = price / per * qty
	APG.Spending:Explain(total, now)
	APG.Ledger:Buy(itemID, qty, total, self:BuyStrategy(itemID), now)
end

local function onBuy(index, qty)
	if APG.db then pcall(Merchant.OnBuy, Merchant, index, qty) end
end

-- Buying back something you sold costs money, but it's your own item: not spending.
local function onBuyback(index)
	if not APG.db or type(GetBuybackItemInfo) ~= "function" then return end
	-- The buyback price is for the whole stack.
	local ok, _, _, price = pcall(GetBuybackItemInfo, index)
	price = ok and APG:Number(price)
	if price then APG.Spending:Explain(price) end
end

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.MERCHANT_SHOW()
	if not APG.db then return end
	buybackAtOpen = buybackList()
	Merchant:Learn()
	APG.Analyze:Run()
	pcall(Merchant.UpdateMarks, Merchant)
	local flips = {}
	for i = 1, numItems() do
		local itemID = Merchant:Read(i)
		local o = itemID and APG.byItem[itemID]
		if o and o.strategy == "vendorFlip" then flips[#flips + 1] = o end
	end
	table.sort(flips, function(a, b) return a.profit > b.profit end)
	if #flips > 0 then
		APG:Print("%d items here sell for more on the AH (marked with a coin). Best:", #flips)
		for i = 1, math.min(3, #flips) do
			local o = flips[i]
			print(string.format("  %s: buy %d for %s, about %s profit", APG.Items:Name(o.itemID),
				o.qty, APG:Money(o.cost), APG:Money(o.profit)))
		end
	end
end

function handlers.MERCHANT_CLOSED()
	if not APG.db or not buybackAtOpen then return end
	Merchant:RecordVendorSales(buybackAtOpen, buybackList())
	buybackAtOpen = nil
end

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

table.insert(APG.onLoad, function()
	if type(hooksecurefunc) ~= "function" then return end
	if type(BuyMerchantItem) == "function" then hooksecurefunc("BuyMerchantItem", onBuy) end
	if type(BuybackItem) == "function" then hooksecurefunc("BuybackItem", onBuyback) end
	if type(MerchantFrame_UpdateMerchantInfo) == "function" then
		hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function() pcall(Merchant.UpdateMarks, Merchant) end)
	end
end)
