-- Auctionator Profit Guide
-- Auctionator: everything we use from Auctionator, through its public API (Auctionator.API.v1)
-- only. Each call is checked before use, so a missing function turns a feature off instead
-- of erroring. The probe (/apg probe) reports which of these exist on Forever.

local ADDON, APG = ...

local A = {}
APG.Auctionator = A

local function api()
	local a = type(Auctionator) == "table" and Auctionator.API
	return type(a) == "table" and type(a.v1) == "table" and a.v1 or nil
end

local function callV1(name, ...)
	local v1 = api()
	local fn = v1 and v1[name]
	if type(fn) ~= "function" then return false end
	return pcall(fn, ADDON, ...)
end

function A:Has(name)
	local v1 = api()
	return v1 and type(v1[name]) == "function" or false
end

local function number(ok, value)
	value = ok and APG:Number(value)
	return value or nil
end

-- Auctionator's current price for an item (copper), or nil.
function A:Price(itemID)
	return number(callV1("GetAuctionPriceByItemID", itemID))
end

function A:VendorPrice(itemID)
	return number(callV1("GetVendorPriceByItemID", itemID))
end

-- Days since Auctionator last saw the item on the AH.
function A:Age(itemID)
	return number(callV1("GetAuctionAgeByItemID", itemID))
end

function A:DisenchantPrice(link)
	if not link then return nil end
	return number(callV1("GetDisenchantPriceByItemLink", link))
end

-- Calls fn() whenever Auctionator's price database changes (after a scan).
function A:OnUpdate(fn)
	return (callV1("RegisterForDBUpdate", fn))
end

-- Search terms for item names. Exact matches, so "Linen Cloth" doesn't find "Bolt of Linen Cloth".
local function searchStrings(names)
	local out = {}
	for _, name in ipairs(names) do
		local ok, s = callV1("ConvertToSearchString", { searchString = name, isExact = true })
		out[#out + 1] = (ok and type(s) == "string") and s or ('"' .. name .. '"')
	end
	return out
end

-- Makes (or replaces) an Auctionator shopping list. Returns true on success.
function A:ShoppingList(listName, names)
	if not self:Has("CreateShoppingList") or #names == 0 then return false end
	callV1("DeleteShoppingList", listName)
	local ok = callV1("CreateShoppingList", listName, searchStrings(names))
	return ok
end

-- Runs a search in Auctionator's Shopping tab for these item names.
function A:Search(names)
	if self:Has("MultiSearchExact") then
		return (callV1("MultiSearchExact", names))
	end
	if self:Has("MultiSearch") then
		return (callV1("MultiSearch", names))
	end
	return false
end
