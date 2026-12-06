-- Auctionator Profit Guide
-- Panel: the Profit panel. Sits beside the auction house (or opens anywhere with /apg).
-- Lists opportunities best first, filtered by strategy; click a row to search for it in
-- Auctionator, shift-click to link it. Also shows a buying plan and the ledger.

local ADDON, APG = ...

local Panel = {}
APG.Panel = Panel

local ROWS = 14
local ROW_HEIGHT = 20
local WIDTH, HEIGHT = 600, 450

Panel.filter = "all"   -- "all", a strategy name, "plan", or "ledger"
Panel.offset = 0
Panel.attached = false

-- tip: what the tab shows, for its tooltip (first line is the title).
Panel.TABS = {
	{ key = "all", label = "All", tip = { "All opportunities",
		"Every strategy together, best first. Ranked by profit times how sure the numbers are." } },
	{ key = "snipe", label = "Snipes", tip = { "Vendor snipes",
		"AH listings cheaper than a vendor pays for them. Buy, then sell to any vendor. Almost no risk." } },
	{ key = "underpriced", label = "Cheap", tip = { "Underpriced",
		"The cheapest listing is well below the item's usual price. Buy and relist. Needs a few days of scans." } },
	{ key = "vendorFlip", label = "Vendor", tip = { "Vendor to AH",
		"Things vendors sell that go for more on the AH. Vendors you visit are learned automatically." } },
	{ key = "craft", label = "Craft", tip = { "Crafting",
		"Recipes you know where the materials cost less than the finished item sells for. Open your profession window once so it learns them." } },
	{ key = "disenchant", label = "DE", tip = { "Disenchant",
		"Armor and weapons worth more as disenchanting materials than as they are." } },
	{ key = "factionGap", label = "Gap", tip = { "Faction gap",
		"Cheaper here than at the other house (faction vs neutral), after the other house's cut. Needs scans at both." } },
	{ key = "plan", label = "Plan", tip = { "Plan",
		"The best set of flips for the gold you have and your free bag space." } },
	{ key = "ledger", label = "Ledger", tip = { "Ledger",
		"How your flips turned out: profit by strategy for today, the last 7 days, and all time." } },
}

------------------------------------------------------------------------------
-- What to show (plain data, testable without frames)
------------------------------------------------------------------------------

local function freeBagSlots()
	local free = 0
	if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		local ok, n = pcall(C_Container.GetContainerNumFreeSlots, bag)
		free = free + (ok and APG:Number(n) or 0)
	end
	return free
end
Panel.FreeBagSlots = freeBagSlots

function Panel:List()
	local all = APG.opportunities or {}
	if self.filter == "all" then return all end
	if self.filter == "plan" then
		local gold = APG:Number(GetMoney and GetMoney()) or 0
		local picks, total = APG.Planner:Plan(all, gold, freeBagSlots())
		self.planTotal = total
		return picks
	end
	local out = {}
	for _, o in ipairs(all) do
		if o.strategy == self.filter then out[#out + 1] = o end
	end
	return out
end

-- Cells for one opportunity row.
function Panel:RowData(o)
	return {
		name = APG.Items:Name(o.itemID) .. (o.qty and o.qty > 1 and (" x" .. o.qty) or ""),
		strategy = APG.Strategies.NAMES[o.strategy] or o.strategy,
		cost = APG:Money(o.cost),
		profit = APG:Money(o.profit),
		roi = string.format("%d%%", (o.roi or 0) * 100),
		confidence = string.format("%d%%", (o.confidence or 0) * 100),
	}
end

-- Lines for the ledger view: { label, amount }.
function Panel:LedgerLines(now)
	now = now or APG:Now()
	local lines = {}
	for _, period in ipairs({ { "Today", now - 86400 }, { "Last 7 days", now - 7 * 86400 }, { "All time", 0 } }) do
		local by, total = APG.Ledger:Summary(period[2])
		lines[#lines + 1] = { label = "|cffffd100" .. period[1] .. "|r: profit", amount = total.profit }
		for _, name in ipairs(APG.Strategies.ORDER) do
			local b = by[name]
			if b and (b.sales > 0 or b.spent > 0) then
				lines[#lines + 1] = { label = "   " .. APG.Strategies.NAMES[name] ..
					string.format(" (%d sales, spent %s)", b.sales, APG:Money(b.spent)), amount = b.profit }
			end
		end
		if period[2] == 0 then
			lines[#lines + 1] = { label = "   Bought, not sold yet", amount = total.holding }
			lines[#lines + 1] = { label = "   Other AH sales (bought before tracking)", amount = total.untracked }
		end
	end
	local best = APG.Ledger:ByItem(0)
	if #best > 0 then
		lines[#lines + 1] = { label = "|cffffd100Best item|r: " .. APG.Items:Name(best[1].item), amount = best[1].profit }
		if #best > 1 and best[#best].profit < 0 then
			lines[#lines + 1] = { label = "|cffffd100Worst item|r: " .. APG.Items:Name(best[#best].item), amount = best[#best].profit }
		end
	end
	return lines
end

function Panel:Status()
	local scan = APG.db.lastScan
	local parts = {}
	if scan then
		local mins = math.floor((APG:Now() - scan.time) / 60)
		parts[#parts + 1] = string.format("Scan: %s, %d min ago", scan.key, mins)
	else
		parts[#parts + 1] = "No scan yet: run Auctionator's full scan at the AH"
	end
	parts[#parts + 1] = string.format("%s AH, %d%% cut", APG.Market.house, APG.Market:Cut() * 100)
	if self.filter == "plan" and self.planTotal then
		parts[#parts + 1] = string.format("Plan: spend %s for %s profit, %d slots",
			APG:Money(self.planTotal.cost), APG:Money(self.planTotal.profit), self.planTotal.slots)
	end
	return table.concat(parts, "  |  ")
end

------------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------------

local function text(parent, layer, font, justify)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	return fs
end

-- Column layout: key, x, width, justify.
local COLUMNS = {
	{ "name", 30, 200, "LEFT" },
	{ "strategy", 235, 95, "LEFT" },
	{ "cost", 330, 80, "RIGHT" },
	{ "profit", 415, 80, "RIGHT" },
	{ "roi", 500, 40, "RIGHT" },
	{ "confidence", 545, 40, "RIGHT" },
}

-- Help tooltips sit outside the panel (above it for the tabs, below it for the bottom
-- buttons), so they never cover the tabs or rows you might click next.
function Panel:ShowHelp(button, lines, below)
	if not GameTooltip or not self.frame then return end
	GameTooltip:SetOwner(button, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	if below then
		GameTooltip:SetPoint("TOPLEFT", self.frame, "BOTTOMLEFT", 0, -2)
	else
		GameTooltip:SetPoint("BOTTOMLEFT", self.frame, "TOPLEFT", 0, 2)
	end
	GameTooltip:SetText(lines[1], 1, 0.82, 0)
	for i = 2, #lines do GameTooltip:AddLine(lines[i], 1, 1, 1, true) end
	GameTooltip:Show()
end

local function hideTooltip() if GameTooltip then GameTooltip:Hide() end end

function Panel:ShowTooltip(row)
	local o = row.opportunity
	if not o or not GameTooltip then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local info = APG.Items:Get(o.itemID)
	if info and info.link then GameTooltip:SetHyperlink(info.link) else GameTooltip:SetText(APG.Items:Name(o.itemID)) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(o.action, 1, 0.82, 0)
	GameTooltip:AddDoubleLine("Buy", string.format("%d at %s", o.qty or 1, APG:Money(o.buyUnit or 0)), 1, 1, 1, 1, 1, 1)
	if o.sellUnit then
		GameTooltip:AddDoubleLine("Sell", string.format("%s each (%s)", APG:Money(o.sellUnit), o.basis or o.sellWhere or ""), 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine("Profit", APG:Money(o.profit), 1, 1, 1, 0.2, 1, 0.2)
	for _, reason in ipairs(o.reasons or {}) do GameTooltip:AddLine("- " .. reason, 0.7, 0.7, 0.7) end
	GameTooltip:AddLine("Click: search in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

function Panel:ClickRow(row)
	local o = row.opportunity
	if not o then return end
	local info = APG.Items:Get(o.itemID)
	if IsModifiedClick and IsModifiedClick() and info and info.link and HandleModifiedItemClick then
		HandleModifiedItemClick(info.link)
		return
	end
	if not APG.Auctionator:Search({ APG.Items:Name(o.itemID) }) then
		APG:Print("Auctionator's search isn't available here. Open the AH and try again.")
	end
end

function Panel:MakeShoppingList()
	local names, seen = {}, {}
	for _, o in ipairs(self:List()) do
		local name = APG.Items:Name(o.itemID)
		if not seen[name] and #names < 100 then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	local tab = self.filter
	local label = tab == "all" and "All" or tab == "plan" and "Plan" or APG.Strategies.NAMES[tab] or tab
	local listName = "Profit Guide: " .. label
	if APG.Auctionator:ShoppingList(listName, names) then
		APG:Print("made the Auctionator shopping list %q (%d items).", listName, #names)
	else
		APG:Print("couldn't make a shopping list: Auctionator's shopping list API isn't available.")
	end
end

function Panel:Build()
	if self.frame then return self.frame end
	local f = CreateFrame("Frame", "AuctionatorProfitGuideFrame", UIParent, "BasicFrameTemplateWithInset")
	self.frame = f
	f:SetSize(WIDTH, HEIGHT)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()
	if UISpecialFrames then table.insert(UISpecialFrames, "AuctionatorProfitGuideFrame") end

	local title = text(f, "OVERLAY", "GameFontHighlight", "CENTER")
	title:SetPoint("TOP", f, "TOP", 0, -5)
	title:SetText("Profit Guide")

	-- Tabs
	self.tabs = {}
	local tabWidth = (WIDTH - 20) / #self.TABS
	for i, tab in ipairs(self.TABS) do
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(tabWidth - 2, 22)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + (i - 1) * tabWidth, -28)
		b:SetText(tab.label)
		b:SetScript("OnClick", function()
			Panel.filter, Panel.offset = tab.key, 0
			Panel:Refresh()
		end)
		b:SetScript("OnEnter", function(btn) Panel:ShowHelp(btn, tab.tip) end)
		b:SetScript("OnLeave", hideTooltip)
		self.tabs[tab.key] = b
	end

	self.status = text(f, "OVERLAY", "GameFontNormalSmall")
	self.status:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -56)
	self.status:SetWidth(WIDTH - 28)

	-- Column headers
	local headers = { name = "Item", strategy = "Strategy", cost = "Cost", profit = "Profit", roi = "ROI", confidence = "Sure" }
	self.headers = {}
	for _, col in ipairs(COLUMNS) do
		local h = text(f, "OVERLAY", "GameFontNormalSmall", col[4])
		h:SetPoint("TOPLEFT", f, "TOPLEFT", col[2], -74)
		h:SetWidth(col[3])
		h:SetText(headers[col[1]])
		self.headers[col[1]] = h
	end

	-- Rows
	self.rows = {}
	for i = 1, ROWS do
		local row = CreateFrame("Button", nil, f)
		row:SetSize(WIDTH - 24, ROW_HEIGHT)
		row:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -88 - (i - 1) * ROW_HEIGHT)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(16, 16)
		row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
		row.cells = {}
		for _, col in ipairs(COLUMNS) do
			local cell = text(row, "OVERLAY", "GameFontHighlightSmall", col[4])
			cell:SetPoint("LEFT", row, "LEFT", col[2] - 10, 0)
			cell:SetWidth(col[3])
			cell:SetWordWrap(false)
			row.cells[col[1]] = cell
		end
		row:SetScript("OnEnter", function(r) Panel:ShowTooltip(r) end)
		row:SetScript("OnLeave", hideTooltip)
		row:SetScript("OnClick", function(r) Panel:ClickRow(r) end)
		self.rows[i] = row
	end

	f:EnableMouseWheel(true)
	f:SetScript("OnMouseWheel", function(_, delta)
		local count = Panel.count or 0
		Panel.offset = math.max(0, math.min(math.max(0, count - ROWS), Panel.offset - delta * 3))
		Panel:Refresh()
	end)

	-- Bottom buttons
	local list = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	list:SetSize(150, 22)
	list:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 10)
	list:SetText("Make shopping list")
	list:SetScript("OnClick", function() Panel:MakeShoppingList() end)
	list:SetScript("OnEnter", function(btn) Panel:ShowHelp(btn, { "Make shopping list",
		"Turns this tab's items into an Auctionator shopping list, so you can buy them from Auctionator's Shopping tab." }, true) end)
	list:SetScript("OnLeave", hideTooltip)
	self.listButton = list

	self.footer = text(f, "OVERLAY", "GameFontDisableSmall", "RIGHT")
	self.footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 16)
	self.footer:SetText("Every purchase is your click.")

	f:SetScript("OnShow", function() APG.Analyze:Run() end)
	return f
end

function Panel:Refresh()
	local f = self.frame
	if not f or not f:IsShown() then return end
	for key, b in pairs(self.tabs) do
		if key == self.filter then b:LockHighlight() else b:UnlockHighlight() end
	end
	local ledger = self.filter == "ledger"
	local list = ledger and self:LedgerLines() or self:List()
	self.count = #list
	self.status:SetText(self:Status())
	for _, key in ipairs({ "strategy", "cost", "roi", "confidence" }) do self.headers[key]:SetShown(not ledger) end
	self.headers.name:SetText(ledger and "Ledger" or "Item")
	self.listButton:SetShown(not ledger)

	for i, row in ipairs(self.rows) do
		local entry = list[i + self.offset]
		row.opportunity = nil
		if not entry then
			row:Hide()
		elseif ledger then
			row:Show()
			row.icon:Hide()
			for key, cell in pairs(row.cells) do cell:SetText("") end
			row.cells.name:SetWidth(380)
			row.cells.name:SetText(entry.label)
			row.cells.profit:SetText(APG:Money(entry.amount))
		else
			row:Show()
			row.opportunity = entry
			local data = self:RowData(entry)
			row.cells.name:SetWidth(200)
			for key, cell in pairs(row.cells) do cell:SetText(data[key] or "") end
			local icon
			if C_Item and C_Item.GetItemIconByID then
				local ok, id = pcall(C_Item.GetItemIconByID, entry.itemID)
				icon = ok and APG:Readable(id) or nil
			end
			row.icon:SetTexture(icon)
			row.icon:Show()
		end
	end
	if #list == 0 and not ledger then
		self.status:SetText(self:Status() .. "  |  Nothing here yet")
	end
end

local refreshQueued = false
function Panel:RefreshSoon()
	if refreshQueued or not self.frame or not self.frame:IsShown() then return end
	refreshQueued = true
	C_Timer.After(0.5, function()
		refreshQueued = false
		Panel:Refresh()
	end)
end

function Panel:Toggle()
	local f = self:Build()
	if f:IsShown() then
		f:Hide()
	else
		self.attached = false
		f:Show()
		self:Refresh()
	end
end

function Panel:AttachToAuctionHouse()
	local f = self:Build()
	local ah = AuctionHouseFrame or AuctionFrame
	if not ah then return end
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", ah, "TOPRIGHT", 4, 0)
	self.attached = true
	f:Show()
	self:Refresh()
end

function Panel:Detach()
	if self.frame and self.attached then
		self.frame:Hide()
		self.frame:ClearAllPoints()
		self.frame:SetPoint("CENTER")
		self.attached = false
	end
end

APG:AddCommand("plan", "show the best flips for your gold and bag space", function()
	Panel.filter, Panel.offset = "plan", 0
	local f = Panel:Build()
	if not f:IsShown() then f:Show() end
	Panel:Refresh()
end)

APG:AddCommand("ledger", "show your profit by strategy", function()
	Panel.filter, Panel.offset = "ledger", 0
	local f = Panel:Build()
	if not f:IsShown() then f:Show() end
	Panel:Refresh()
end)
