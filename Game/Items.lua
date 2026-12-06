-- Auctionator Profit Guide
-- Items: item info (quality, item level, stack size, vendor price), loaded on demand.
-- C_Item lookups return nil until the item is cached; we request it and the info shows up
-- on a later call once ITEM_DATA_LOAD_RESULT has fired.

local ADDON, APG = ...

local Items = {}
APG.Items = Items

local cache, pending = {}, {}
Items.cache = cache

function Items:IDFromLink(link)
	link = APG:Readable(link)
	if type(link) ~= "string" then return nil end
	return tonumber(link:match("item:(%d+)"))
end

-- Remembers item names, so mail (which only names items) can be matched to item IDs.
function Items:Learn(name, itemID)
	if type(name) == "string" and type(itemID) == "number" and APG.db then
		APG.db.names = APG.db.names or {}
		APG.db.names[name] = itemID
	end
end

function Items:IDFromName(name)
	name = APG:Readable(name)
	return type(name) == "string" and APG.db and APG.db.names and APG.db.names[name] or nil
end

-- { name, link, quality, ilvl, stack, sellPrice, classID } or nil while loading.
function Items:Get(itemID)
	if type(itemID) ~= "number" then return nil end
	if cache[itemID] then return cache[itemID] end
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, name, link, quality, ilvl, _, _, _, stack, _, _, sellPrice, classID = pcall(C_Item.GetItemInfo, itemID)
	name = ok and APG:Readable(name)
	if type(name) ~= "string" then
		if not pending[itemID] and C_Item.RequestLoadItemDataByID then
			pending[itemID] = true
			pcall(C_Item.RequestLoadItemDataByID, itemID)
		end
		return nil
	end
	local info = {
		name = name,
		link = APG:Readable(link),
		quality = APG:Number(quality),
		ilvl = APG:Number(ilvl),
		stack = APG:Number(stack),
		sellPrice = APG:Number(sellPrice),
		classID = APG:Number(classID),
	}
	cache[itemID] = info
	self:Learn(name, itemID)
	return info
end

function Items:Name(itemID)
	local info = self:Get(itemID)
	return info and info.name or ("item " .. tostring(itemID))
end

-- What a vendor pays for one: the item's sell price, or Auctionator's vendor price cache.
-- Grey (poor quality) items: junk that only sells to vendors.
function Items:IsJunk(itemID)
	local info = self:Get(itemID)
	return info ~= nil and info.quality == 0
end

function Items:VendorSell(itemID)
	local info = self:Get(itemID)
	if info and info.sellPrice and info.sellPrice > 0 then return info.sellPrice end
	local p = APG.Auctionator and APG.Auctionator:VendorPrice(itemID)
	return p and p > 0 and p or nil
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, _, itemID)
	itemID = APG:Readable(itemID)
	if itemID and pending[itemID] then
		pending[itemID] = nil
		if APG.Panel then APG.Panel:RefreshSoon() end
	end
end)
