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
	{ key = "reset", label = "Reset", tip = { "Market reset (risky)",
		"Thin markets selling below their usual price: buy the cheap listings and relist at the usual price. Only items that sell. Click a row to search it, which reads every listing for the exact cost. Others can relist under you, and it ties up gold until it sells." } },
	{ key = "gather", label = "Gather", tip = { "Gathering",
		"For Skinning, Mining, Herbalism, and Fishing: track a farming session's gold per hour, see what's worth gathering at your skill, and whether to sell materials raw or craft them first." } },
	{ key = "plan", label = "Plan", tip = { "Plan",
		"The best set of flips for the gold you have and your free bag space." } },
	{ key = "ledger", label = "Ledger", tip = { "Ledger",
		"How your flips are doing, like a shop's books: Summary, Strategies, Items, and Stock views (buttons at the bottom)." } },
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
		each = APG:Money(o.buyUnit, true),
		total = APG:Money(o.cost, true),
		profit = APG:Money(o.profit, true),
		roi = string.format("%d%%", (o.roi or 0) * 100),
		confidence = string.format("%d%%", (o.confidence or 0) * 100),
	}
end

-- Column headers for opportunity tabs, with what each one means (shown on hover).
Panel.HEADERS = {
	name = { "Item", "Item", "What to buy. \"x4\" means buy 4 of them." },
	strategy = { "Strategy", "Strategy", "How you make money on it. Hover over a tab to read about each one." },
	each = { "Each", "Price each", "What you pay for one. For crafting, the materials for one craft." },
	total = { "Total cost", "Total cost", "What you'd spend to buy the whole amount (each times the x number). This is the gold you need on hand." },
	profit = { "Profit", "Profit", "What you'd keep after selling all of it and paying the AH cut, minus the total cost." },
	roi = { "ROI", "Return on investment", "Profit as a share of the total cost. 50% means every 1g you spend comes back as 1g 50s." },
	confidence = { "Sure", "How sure", "How much to trust the numbers: fresh prices, days of price history, steady prices, and how often your listings sell. Low means risky." },
}

------------------------------------------------------------------------------
-- Ledger views
------------------------------------------------------------------------------
-- Each returns { headers = { column = text }, rows = { { cells = { column = text }, wide, color } } }.
-- A wide row's label spans the table, with its value in the Profit column.

Panel.LEDGER_VIEWS = {
	{ key = "summary", label = "Summary", tip = { "Summary",
		"The headline numbers: profit, sales, margin, and fees for today, the last 7 days, and all time, plus this session, your stock, a 7-day chart, and your weekly goal." } },
	{ key = "strategies", label = "Strategies", tip = { "Strategies",
		"How each strategy is doing: sales, profit, return on investment, how long things take to sell, and how much of what you list actually sells." } },
	{ key = "items", label = "Items", tip = { "Items",
		"Your best and worst items, and a restock list: items that sold quickly at a profit, worth buying again." } },
	{ key = "stock", label = "Stock", tip = { "Stock on hand",
		"Everything you bought that hasn't sold yet: what you paid, what it's worth now, and how long you've held it. Older than 3 days gets advice." } },
	{ key = "spending", label = "Spending", tip = { "Spending",
		"Everywhere your gold went: crafting materials, things bought to resell, things bought for yourself, and upkeep (repairs, training, flights, postage, trades...). Gold you spend with no window open counts as Other." } },
}

Panel.GATHER_VIEWS = {
	{ key = "session", label = "Session", tip = { "Farming session",
		"Press Start farming, then go gather. Everything you loot is added up at its AH value (after the cut) or vendor price, whichever is more, with your gold per hour." } },
	{ key = "worth", label = "Worth farming", tip = { "Worth farming",
		"What your gathering professions can gather at your skill, by AH price, with how many are listed (a lot listed means it sells, but slower). Items you loot while farming are added too." } },
	{ key = "rawcraft", label = "Raw or craft", tip = { "Raw or craft",
		"For materials you gather that go into a recipe you know: what each one is worth sold raw, and worth crafted (the finished item minus the other materials)." } },
	{ key = "history", label = "History", tip = { "Farming history",
		"Your best zones by gold per hour, and your recent sessions." } },
	{ key = "dungeons", label = "Dungeons", tip = { "Dungeons to farm",
		"Every dungeon ranked by what its boss drops are worth per run (drop chance times price), from Adventure Guide Forever's loot tables. Tradeable items at their AH value, soulbound at vendor. Your own farming sessions inside a dungeon show next to it. Click one to open it in the Adventure Guide." } },
}

-- Tabs that show views (buttons along the bottom) instead of opportunities.
Panel.VIEWS = { ledger = Panel.LEDGER_VIEWS, gather = Panel.GATHER_VIEWS }
Panel.view = { ledger = "summary", gather = "session" }

local GOLD = "|cffffd100%s|r"
local DAY = 86400

local function heading(label) return { cells = { name = GOLD:format(label) }, wide = true } end
local function wide(label, value) return { cells = { name = label, profit = value }, wide = true } end
local function pct(part, whole)
	if not whole or whole <= 0 then return "-" end
	return string.format("%d%%", part / whole * 100 + 0.5)
end
local function days(held, timed)
	if not timed or timed == 0 then return "-" end
	return string.format("%.1fd", held / timed / DAY)
end
local function money(copper) return APG:Money(copper, true) end

function Panel:LedgerSummary(now)
	now = now or APG:Now()
	local periods = { now - DAY, now - 7 * DAY, 0 }
	local t = {}
	for i, since in ipairs(periods) do
		local _, total = APG.Ledger:Summary(since)
		t[i] = total
	end
	local function row(label, fn) return { cells = { name = label, each = fn(t[1]), total = fn(t[2]), profit = fn(t[3]) } } end
	local rows = {
		row(GOLD:format("Profit"), function(x) return money(x.profit) end),
		row("Sales", function(x) return tostring(x.sales) end),
		row("Sold for", function(x) return money(x.earned) end),
		row("Margin", function(x) return pct(x.profit, x.cost) end),
		row("Fees (cut + lost deposits)", function(x) return money(x.fees) end),
	}
	-- This session
	local session = APG.session and APG.session.start
	if session then
		local _, s = APG.Ledger:Summary(session)
		local hours = (now - session) / 3600
		local rate = hours >= 1 / 6 and (" (" .. money(s.profit / hours) .. " an hour)") or ""
		rows[#rows + 1] = wide("This session: " .. money(s.profit) .. rate, "")
	end
	-- Stock
	local stock = self:StockRows(now)
	local paid, worth = 0, 0
	for _, r in ipairs(stock) do paid, worth = paid + r.cost, worth + (r.worth or 0) end
	rows[#rows + 1] = wide(string.format("Stock on hand: %d items, paid %s, worth %s now", #stock, money(paid), money(worth)), "")
	-- The neutral house's bigger cut, when it's cost something this week
	local neutral = t[2].cutBy.neutral or 0
	if neutral > 0 then
		rows[#rows + 1] = wide(string.format("The neutral AH's %d%% cut took %s this week", APG.Market:Cut("neutral") * 100, money(neutral)), "")
	end
	if t[3].untracked > 0 then
		rows[#rows + 1] = wide("Other AH sales (bought before tracking)", money(t[3].untracked))
	end
	local spent = APG.Ledger:Spending(now - 7 * DAY)
	if spent.total > 0 then
		rows[#rows + 1] = wide("Spent this week, everything included (see Spending): " .. money(spent.total), "")
	end
	if t[3].estimated > 0 then
		rows[#rows + 1] = wide(string.format("%d crafted sales costed at today's material prices (materials bought before tracking)", t[3].estimated), "")
	end
	return { headers = { name = "Summary", each = "Today", total = "7 days", profit = "All time" }, rows = rows, chart = true }
end

function Panel:LedgerStrategies()
	local by, total = APG.Ledger:Summary(0)
	local speedBy = APG.Ledger:Data().speedBy
	local rows = {}
	local function add(label, b, sp)
		local listed = sp and (sp.sold + sp.expired) or 0
		rows[#rows + 1] = { cells = {
			name = label,
			each = tostring(b.sales),
			total = days(b.held, b.timed),
			profit = money(b.profit),
			roi = pct(b.profit, b.cost),
			confidence = listed > 0 and pct(sp.sold, listed) or "-",
		}, color = b.profit < 0 and "red" or nil }
	end
	for _, name in ipairs(APG.Strategies.ORDER) do
		local b = by[name]
		if b and (b.sales > 0 or b.spent > 0) then add(APG.Strategies.NAMES[name], b, speedBy[name]) end
	end
	if #rows == 0 then rows[1] = wide("No tracked sales yet. Buy something from an opportunity, then sell it.", "") end
	if total.sales > 0 then
		local sold, expired = 0, 0
		for _, sp in pairs(speedBy) do sold, expired = sold + sp.sold, expired + sp.expired end
		add(GOLD:format("All strategies"), total, { sold = sold, expired = expired })
	end
	return { headers = { name = "Strategy", each = "Sales", total = "Avg days", profit = "Profit", roi = "ROI", confidence = "Sold %" }, rows = rows }
end

function Panel:LedgerItems()
	local list = APG.Ledger:ByItem(0)
	local rows = {}
	local function item(p, extra)
		rows[#rows + 1] = { cells = { name = APG.Items:Name(p.item), each = extra or "", profit = money(p.profit) },
			color = p.profit < 0 and "red" or nil }
	end
	rows[#rows + 1] = heading("Best items")
	for i = 1, math.min(5, #list) do if list[i].profit > 0 then item(list[i]) end end
	local losers = {}
	for i = #list, 1, -1 do
		if list[i].profit < 0 and #losers < 5 then losers[#losers + 1] = list[i] end
	end
	if #losers > 0 then
		rows[#rows + 1] = heading("Worst items")
		for _, p in ipairs(losers) do item(p) end
	end
	local crafted = APG.Ledger:Crafted(0)
	if #crafted > 0 then
		rows[#rows + 1] = heading("Crafted: materials to sale")
		for i = 1, math.min(8, #crafted) do
			local c = crafted[i]
			local note = string.format("%s sold, mats %s", tostring(math.floor(c.sold + 0.5)), money(c.cost))
			if c.estimated > 0 then note = note .. " *" end
			item(c, note)
		end
		rows[#rows + 1] = wide("   * some materials costed at today's prices (not seen bought)", "")
	end
	local restock = APG.Ledger:Restock(0)
	rows[#rows + 1] = heading("Restock: sold fast at a profit")
	if #restock == 0 then rows[#rows + 1] = wide("   Nothing yet: needs 2+ quick, profitable sales of an item.", "") end
	for i = 1, math.min(5, #restock) do
		local r = restock[i]
		item(r, string.format("%d sold%s", r.sales, r.days and string.format(", %.1fd", r.days) or ""))
	end
	if #list == 0 and #crafted == 0 then rows = { wide("No tracked sales yet.", "") } end
	return { headers = { name = "Item", each = "", profit = "Profit" }, rows = rows }
end

-- Stock with what it's worth now and advice: list of { item, qty, cost, worth, vendor, age, advice }.
function Panel:StockRows(now)
	now = now or APG:Now()
	local key, cut = APG.Market:Key(), APG.Market:Cut()
	local out = {}
	for _, r in ipairs(APG.Ledger:Stock()) do
		local e = APG.History:Get(key, r.item)
		local unit = (e and e.last) or APG.Auctionator:Price(r.item)
		r.worth = unit and unit * r.qty * (1 - cut) or nil
		local v = APG.Items:VendorSell(r.item)
		r.vendor = v and v * r.qty or nil
		r.age = r.since and (now - r.since) / DAY or nil
		r.advice = APG.Ledger.Advice(r.cost, r.worth, r.vendor, r.age)
		out[#out + 1] = r
	end
	return out
end

function Panel:LedgerStock(now)
	local rows = {}
	for _, r in ipairs(self:StockRows(now)) do
		local diff = r.worth and (r.worth - r.cost)
		rows[#rows + 1] = { cells = {
			name = APG.Items:Name(r.item) .. (r.qty > 1 and (" x" .. r.qty) or ""),
			strategy = r.advice,
			each = money(r.cost),
			total = r.worth and money(r.worth) or "?",
			profit = diff and money(diff) or "?",
			roi = r.age and string.format("%dd", r.age) or "?",
		}, color = (r.advice ~= "Fresh") and "warn" or nil }
	end
	if #rows == 0 then rows[1] = wide("Nothing held: everything you bought through the guide has sold.", "") end
	return { headers = { name = "Item", strategy = "Advice", each = "Paid", total = "Worth now", profit = "Gain", roi = "Held" }, rows = rows }
end

function Panel:LedgerSpending(now)
	now = now or APG:Now()
	local t = { APG.Ledger:Spending(now - DAY), APG.Ledger:Spending(now - 7 * DAY), APG.Ledger:Spending(0) }
	local rows = {}
	local function row(label, fn)
		local a, b, c = fn(t[1]), fn(t[2]), fn(t[3])
		if c > 0 then
			rows[#rows + 1] = { cells = { name = label, each = money(a), total = money(b), profit = money(c) } }
		end
	end
	rows[#rows + 1] = heading("Bought")
	row("   Crafting materials", function(x) return x.materials end)
	row("   To resell", function(x) return x.trading end)
	row("   For yourself", function(x) return x.personal end)
	rows[#rows + 1] = heading("Upkeep")
	for _, key in ipairs(APG.Spending.ORDER) do
		row("   " .. APG.Spending.NAMES[key], function(x) return x.expenses[key] or 0 end)
	end
	if t[3].total == 0 then
		rows = { wide("Nothing spent yet. Purchases, repairs, flights and the rest show up here as you play.", "") }
	else
		row(GOLD:format("Total spent"), function(x) return x.total end)
	end
	return { headers = { name = "Spending", each = "Today", total = "7 days", profit = "All time" }, rows = rows }
end

function Panel:ViewData(now)
	local v = self.view[self.filter]
	if self.filter == "gather" then
		if v == "worth" then return self:GatherWorth() end
		if v == "rawcraft" then return self:GatherRawCraft() end
		if v == "history" then return self:GatherHistory(now) end
		if v == "dungeons" then return self:GatherDungeons() end
		return self:GatherSession(now)
	end
	if v == "strategies" then return self:LedgerStrategies() end
	if v == "items" then return self:LedgerItems() end
	if v == "stock" then return self:LedgerStock(now) end
	if v == "spending" then return self:LedgerSpending(now) end
	return self:LedgerSummary(now)
end

------------------------------------------------------------------------------
-- Gather views
------------------------------------------------------------------------------

local function minutes(secs)
	local m = math.floor(secs / 60)
	if m >= 60 then return string.format("%dh %dm", math.floor(m / 60), m % 60) end
	return m .. "m"
end

-- The running session, or a finished session's report (Panel.farmSession picks which;
-- nil means the running one, or else the latest).
------------------------------------------------------------------------------
-- Sorting: click a column header. Panel.sortBy[context] = { key, desc }.
------------------------------------------------------------------------------

Panel.sortBy = {}

-- Sorts list in place by the chosen column (or defaultKey, biggest first). getters maps
-- column -> function(row) returning a number or string.
function Panel:SortRows(context, list, getters, defaultKey)
	local choice = self.sortBy[context]
	local key = choice and getters[choice.key] and choice.key or defaultKey
	if not key then return list end
	local get = getters[key]
	local desc = true
	if choice and choice.key == key then desc = choice.desc end
	table.sort(list, function(a, b)
		local x, y = get(a), get(b)
		if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
		if x == y then return false end
		if desc then return x > y end
		return x < y
	end)
	return list
end

-- Which sort context the current tab uses, or nil if it can't be sorted.
function Panel:SortContext()
	if self.filter == "gather" then
		local v = self.view.gather
		if v == "session" or v == "dungeons" then return "gather:" .. v end
		return nil
	end
	if self.VIEWS[self.filter] then return nil end
	return self.filter
end

-- A header was clicked: sort by it, or flip the order if it already is.
function Panel:SortBy(key)
	local context = self:SortContext()
	if not context then return end
	local choice = self.sortBy[context]
	if choice and choice.key == key then
		choice.desc = not choice.desc
	else
		-- Names read best A to Z; numbers biggest first.
		self.sortBy[context] = { key = key, desc = not (key == "name" or key == "strategy") }
	end
	self.offset = 0
	self:Refresh()
end

-- Opportunity columns, for sorting.
Panel.OPPORTUNITY_SORT = {
	name = function(o) return APG.Items:Name(o.itemID) end,
	strategy = function(o) return APG.Strategies.NAMES[o.strategy] or o.strategy end,
	each = function(o) return o.buyUnit or 0 end,
	total = function(o) return o.cost or 0 end,
	profit = function(o) return o.profit or 0 end,
	roi = function(o) return o.roi or 0 end,
	confidence = function(o) return o.confidence or 0 end,
}

function Panel:GatherSession(now)
	now = now or APG:Now()
	local Farm = APG.Farm
	local sessions = Farm:Data().sessions
	local s, live = Farm:Current(), true
	if self.farmSession or not s then
		s, live = sessions[self.farmSession or #sessions], false
	end
	local rows = {}
	local headers = { name = "Loot", strategy = "Sell to", each = "Each", total = "Worth", profit = "If vendored" }
	if not s then
		rows[#rows + 1] = wide("Press |cffffd100Start farming|r, then go gather. Everything you loot is counted.", "")
		rows[#rows + 1] = wide("Or type /apg farm, or right-click Profit Guide in the minimap's addons menu.", "")
		return { headers = headers, rows = rows }
	end
	local st = Farm:Stats(s, now)
	if live then
		rows[#rows + 1] = wide(string.format("Farming in %s for %s", st.zone or "?", minutes(st.secs)), "")
	else
		local when = ""
		if type(date) == "function" then
			local ok, d = pcall(date, "%a %b %d, %H:%M", s.start)
			when = ok and (", " .. d) or ""
		end
		rows[#rows + 1] = wide(GOLD:format("Session report") .. string.format(": %s%s, %s", st.zone or "?", when, minutes(st.secs)), "")
	end
	-- Two columns: the best price per item (AH after the cut, or vendor), and the
	-- guaranteed floor if everything went to a vendor.
	local function pair(label, best, floor)
		rows[#rows + 1] = { cells = { name = label, total = best, profit = floor }, labelWidth = 255 }
	end
	pair("Loot", money(st.value - (s.coin or 0)), money(st.vendor - (s.coin or 0)))
	if (s.coin or 0) > 0 then pair("Coin looted", money(s.coin), money(s.coin)) end
	pair(GOLD:format("Total"), money(st.value), money(st.vendor))
	pair(GOLD:format("Gold per hour"), st.perHour and money(st.perHour) or "after 1 min",
		st.vendorPerHour and money(st.vendorPerHour) or "")
	if st.unpriced > 0 then rows[#rows + 1] = wide(string.format("|cff888888%d items have no price yet (scan the AH)|r", st.unpriced), "") end
	rows[#rows + 1] = wide("|cff888888AH (new): too little history to know if it sells. Slow: counted at vendor.|r", "")
	local items = {}
	for itemID, qty in pairs(s.items) do
		local unit, where, note, vendor
		-- A finished session uses the prices from when it ended (older ones: today's).
		local p = not live and s.prices and s.prices[itemID]
		if p and p.unit then
			unit, where, note, vendor = p.unit, p.where, p.note, p.vendor
		else
			unit, where, note = Farm:UnitValue(itemID)
			vendor = APG.Items:VendorSell(itemID)
		end
		items[#items + 1] = { item = itemID, qty = qty, unit = unit, where = where, note = note,
			worth = unit and unit * qty or 0, vendorWorth = (vendor or 0) * qty,
			name = APG.Items:Name(itemID) }
	end
	self:SortRows("gather:session", items, {
		name = function(it) return it.name end,
		strategy = function(it) return (it.where or "") .. (it.note or "") end,
		each = function(it) return it.unit or 0 end,
		total = function(it) return it.worth end,
		profit = function(it) return it.vendorWorth end,
	}, "total")
	for _, it in ipairs(items) do
		rows[#rows + 1] = { cells = {
			name = it.name .. (it.qty > 1 and (" x" .. it.qty) or ""),
			strategy = (it.note == "slow" and "Vendor (AH slow)") or (it.where == "ah" and (it.note == "new" and "AH (new)" or "AH"))
				or (it.where == "vendor" and "Vendor") or "?",
			each = it.unit and money(it.unit) or "?",
			total = it.unit and money(it.worth) or "?",
			profit = it.vendorWorth > 0 and money(it.vendorWorth) or "-",
		}, itemID = it.item, color = (it.note == "slow" and "warn") or (it.note == "new" and "dim") or nil }
	end
	if #items == 0 then rows[#rows + 1] = wide("No loot recorded.", "") end
	return { headers = headers, rows = rows, sort = "gather:session" }
end

function Panel:GatherWorth()
	local rows = {}
	for _, r in ipairs(APG.Farm:WorthFarming()) do
		rows[#rows + 1] = { cells = {
			name = APG.Items:Name(r.item),
			strategy = r.profession == "Your farming" and "You looted" or (r.profession .. " " .. (r.skill or "")),
			each = r.price and money(r.price) or "-",
			total = r.listed and tostring(r.listed) or "-",
			profit = r.vendor and money(r.vendor) or "-",
			confidence = r.canGather and "Yes" or "No",
		}, color = not r.canGather and "dim" or nil }
	end
	if #rows == 0 then rows[1] = wide("No gathering data yet.", "") end
	return { headers = { name = "Item", strategy = "Gathered by", each = "AH price", total = "Listed", profit = "Vendor", confidence = "You?" }, rows = rows }
end

function Panel:GatherRawCraft()
	local rows = {}
	for _, r in ipairs(APG.Farm:RawOrCraft()) do
		rows[#rows + 1] = { cells = {
			name = APG.Items:Name(r.item),
			strategy = APG.Items:Name(r.product),
			each = money(r.raw),
			total = money(r.crafted),
			profit = money(r.gain),
			confidence = r.gain > 0 and "Craft" or "Raw",
		}, color = r.gain > 0 and "good" or nil }
	end
	if #rows == 0 then
		rows[1] = wide("Nothing to compare yet: needs prices (scan the AH) and recipes", "")
		rows[2] = wide("you know that use something you gather (open your profession windows).", "")
	end
	return { headers = { name = "Material", strategy = "Best craft", each = "Raw each", total = "Crafted", profit = "Gain each", confidence = "Do" }, rows = rows }
end

-- Every dungeon by boss-loot value per run (Adventure Guide Forever's API), with your own
-- farming sessions there.
function Panel:GatherDungeons()
	local headers = { name = "Dungeon", strategy = "Levels", total = "Boss loot", profit = "Your avg", confidence = "Runs" }
	local api = AdventureGuideForeverAPI
	if type(api) ~= "table" or type(api.Instances) ~= "function" then
		return { headers = headers, rows = {
			wide("This needs Adventure Guide Forever (it has every dungeon's loot table).", ""),
			wide("Install it and this lists each dungeon's loot value per run.", ""),
		} }
	end
	-- Your sessions, by zone (a dungeon's zone name is the dungeon's name).
	local mine = {}
	for _, s in ipairs(APG.Farm:Data().sessions) do
		local z = s.zone
		if z then
			local m = mine[z] or { value = 0, runs = 0 }
			mine[z] = m
			m.value, m.runs = m.value + (s.value or 0), m.runs + 1
		end
	end
	local level = APG:Number(UnitLevel and select(2, pcall(UnitLevel, "player"))) or 0
	local list = {}
	local ok, instances = pcall(api.Instances)
	for _, inst in ipairs(ok and instances or {}) do
		local okV, v = pcall(api.LootValue, inst.key)
		if okV and type(v) == "table" and (v.total or 0) > 0 then
			local m = mine[inst.name]
			list[#list + 1] = { key = inst.key, name = inst.name, min = inst.minLevel or 0, max = inst.maxLevel or 0,
				raid = inst.isRaid, value = v.total, pending = v.pending or 0, bosses = v.bosses,
				avg = m and m.value / m.runs or nil, runs = m and m.runs or 0,
				fits = level > 0 and level >= (inst.minLevel or 0) - 2 and level <= (inst.maxLevel or 99) + 5 }
		end
	end
	self:SortRows("gather:dungeons", list, {
		name = function(d) return d.name end,
		strategy = function(d) return d.min end,
		total = function(d) return d.value end,
		profit = function(d) return d.avg or 0 end,
		confidence = function(d) return d.runs end,
	}, "total")
	local rows = {}
	for _, d in ipairs(list) do
		local tip = { d.name, string.format("About %s per full clear from boss drops.", money(d.value)) }
		for i = 1, math.min(3, #d.bosses) do
			local b = d.bosses[i]
			if b.value > 0 then tip[#tip + 1] = string.format("%s: %s", b.name, money(b.value)) end
		end
		if d.pending > 0 then tip[#tip + 1] = string.format("|cff888888%d items still loading|r", d.pending) end
		tip[#tip + 1] = "|cff888888Click to open it in the Adventure Guide.|r"
		local key = d.key
		rows[#rows + 1] = { cells = {
			name = d.name .. (d.raid and " (raid)" or ""),
			strategy = d.min == d.max and tostring(d.min) or (d.min .. "-" .. d.max),
			total = money(d.value),
			profit = d.avg and money(d.avg) or "-",
			confidence = d.runs > 0 and tostring(d.runs) or "",
		}, color = (level > 0 and not d.fits) and "dim" or nil, tipLines = tip,
			onClick = function() pcall(api.Open, key) end }
	end
	if #rows == 0 then rows[1] = wide("No loot values yet (item data may still be loading; try again in a moment).", "") end
	return { headers = headers, rows = rows }
end

function Panel:GatherHistory()
	local Farm = APG.Farm
	local rows = { heading("Best zones (gold per hour)") }
	local zones = Farm:Zones()
	for i = 1, math.min(5, #zones) do
		local z = zones[i]
		rows[#rows + 1] = { cells = { name = z.zone, each = money(z.value), total = minutes(z.secs),
			profit = money(z.perHour), confidence = tostring(z.sessions) } }
	end
	if #zones == 0 then rows[#rows + 1] = wide("   None yet: finish a farming session.", "") end
	rows[#rows + 1] = heading("Recent sessions (click one for its report)")
	local sessions = Farm:Data().sessions
	for i = #sessions, math.max(1, #sessions - 7), -1 do
		local st = Farm:Stats(sessions[i])
		local when = ""
		if type(date) == "function" then
			local ok, d = pcall(date, "%a %H:%M", sessions[i].start)
			when = ok and (d .. "  ") or ""
		end
		local index = i
		rows[#rows + 1] = { cells = { name = when .. (st.zone or "?"), each = money(st.value), total = minutes(st.secs),
			profit = st.perHour and money(st.perHour) or "-" },
			onClick = function() APG.FarmTracker:ShowReport(index) end,
			tip = "Click to see this session's report" }
	end
	return { headers = { name = "Zone", each = "Worth", total = "Time", profit = "Per hour", confidence = "Runs" }, rows = rows }
end

-- Weekly goal progress: goal, profit over the last 7 days, share (0..1), or nil without a goal.
function Panel:Goal(now)
	local goal = APG:Setting("goal")
	if not goal or goal <= 0 then return nil end
	local _, total = APG.Ledger:Summary((now or APG:Now()) - 7 * DAY)
	return goal, total.profit, math.max(0, math.min(1, total.profit / goal))
end

function Panel:Status()
	local parts = {}
	-- Prices arrive from the full scan list or from AH searches (Forever: searches).
	local scan, browse = APG.db.lastScan, APG.db.browse
	local last = math.max(scan and scan.time or 0, browse and browse.last or 0)
	if last > 0 then
		local count = 0
		for _ in pairs((APG.db.history or {})[APG.Market:Key()] or {}) do count = count + 1 end
		parts[#parts + 1] = string.format("Prices for %d items, updated %d min ago", count, math.floor((APG:Now() - last) / 60))
	else
		parts[#parts + 1] = "No prices yet: run Auctionator's full scan at the AH"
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
	{ "name", 30, 170, "LEFT" },
	{ "strategy", 205, 85, "LEFT" },
	{ "each", 292, 68, "RIGHT" },
	{ "total", 362, 72, "RIGHT" },
	{ "profit", 438, 72, "RIGHT" },
	{ "roi", 512, 36, "RIGHT" },
	{ "confidence", 550, 38, "RIGHT" },
}
local NAME_WIDTH, WIDE_WIDTH = 170, 400
local CHART_ROWS = 9 -- the Summary uses this many rows; the chart fills the space below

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
	local e = row.entry
	if e and GameTooltip then
		if e.itemID then
			local info = APG.Items:Get(e.itemID)
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			if info and info.link then GameTooltip:SetHyperlink(info.link) else GameTooltip:SetText(APG.Items:Name(e.itemID)) end
			GameTooltip:Show()
		elseif e.tipLines then
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			GameTooltip:SetText(e.tipLines[1], 1, 0.82, 0)
			for i = 2, #e.tipLines do GameTooltip:AddLine(e.tipLines[i], 1, 1, 1, true) end
			GameTooltip:Show()
		elseif e.tip then
			GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
			GameTooltip:SetText(e.tip, 1, 1, 1)
			GameTooltip:Show()
		end
		return
	end
	local o = row.opportunity
	if not o or not GameTooltip then return end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local info = APG.Items:Get(o.itemID)
	if info and info.link then GameTooltip:SetHyperlink(info.link) else GameTooltip:SetText(APG.Items:Name(o.itemID)) end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(o.action, 1, 0.82, 0)
	if o.strategy == "craft" then
		GameTooltip:AddDoubleLine("Craft", string.format("%d, materials %s each", o.qty or 1, APG:Money(o.buyUnit or 0)), 1, 1, 1, 1, 1, 1)
	else
		GameTooltip:AddDoubleLine("Buy", string.format("%d at %s", o.qty or 1, APG:Money(o.buyUnit or 0)), 1, 1, 1, 1, 1, 1)
	end
	if o.sellUnit then
		GameTooltip:AddDoubleLine("Sell", string.format("%s each (%s)", APG:Money(o.sellUnit), o.basis or o.sellWhere or ""), 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine("Profit", APG:Money(o.profit), 1, 1, 1, 0.2, 1, 0.2)
	if o.sold and o.sold > 0 then
		GameTooltip:AddLine(string.format("About %d gone from the AH this week (bought or expired)", o.sold), 0.4, 1, 0.4)
	elseif o.tracked and o.tracked >= 2 then
		GameTooltip:AddLine("None gone from the AH this week: may not sell", 1, 0.5, 0.3)
	end
	for _, reason in ipairs(o.reasons or {}) do GameTooltip:AddLine("- " .. reason, 0.7, 0.7, 0.7) end
	GameTooltip:AddLine("Click: search in Auctionator. Shift-click: link.", 0.5, 0.5, 0.5)
	GameTooltip:Show()
end

function Panel:ClickRow(row)
	if row.entry and row.entry.onClick then
		row.entry.onClick()
		return
	end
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

------------------------------------------------------------------------------
-- Craft filter: one Filter button with a dropdown of choices, like Blizzard's own
-- profession and auction house windows. The menu stays open while you tick boxes.
------------------------------------------------------------------------------

-- Menu entries: { text, checked, radio, heading, onClick }. The noise filter is on every
-- opportunity tab; the Craft tab adds its recipe choices.
function Panel:FilterEntries()
	local noise = APG:Setting("noise")
	local entries = {
		{ text = "Noise", heading = true },
		{ text = "Hide items with no sign of selling", checked = noise.hideDead,
			onClick = function() noise.hideDead = not noise.hideDead end },
		{ text = "Minimum Sure", heading = true },
	}
	for _, pct in ipairs({ 0, 25, 50, 75 }) do
		entries[#entries + 1] = { text = pct == 0 and "Any" or (pct .. "% or more"), radio = true,
			checked = math.floor((noise.minSure or 0) * 100 + 0.5) == pct,
			onClick = function() noise.minSure = pct / 100 end }
	end
	if self.filter == "craft" then
		for _, e in ipairs(self:CraftFilterEntries()) do entries[#entries + 1] = e end
	end
	return entries
end

function Panel:CraftFilterEntries()
	local craft = APG:Setting("craft")
	local P = APG.Professions
	local mine = P:Mine()
	local entries = {
		{ text = "Recipes", heading = true },
		{ text = "My recipes (" .. P:CharacterName() .. ")", radio = true, checked = craft.mine,
			onClick = function() craft.mine = true end },
		{ text = "All recipes I've seen", radio = true, checked = not craft.mine,
			onClick = function() craft.mine = false end },
		{ text = "Professions", heading = true },
	}
	local names, seen = {}, {}
	for _, r in ipairs(APG.Analyze:Recipes()) do
		if r.profession and not seen[r.profession] then
			seen[r.profession] = true
			names[#names + 1] = r.profession
		end
	end
	table.sort(names, function(a, b)
		if (mine[a] and true or false) ~= (mine[b] and true or false) then return mine[a] and true or false end
		return a < b
	end)
	for _, name in ipairs(names) do
		entries[#entries + 1] = { text = name .. (mine[name] and " |cff888888(yours)|r" or ""),
			checked = not craft.hide[name], onClick = function()
				craft.hide[name] = not craft.hide[name] or nil
			end }
	end
	if #names == 0 then entries[#entries + 1] = { text = "|cff888888None yet: open a profession window|r" } end
	entries[#entries + 1] = { text = "Show all professions", onClick = function() wipe(craft.hide) end }
	return entries
end

function Panel:CraftFilterLabel()
	local craft = APG:Setting("craft")
	local hidden = 0
	for _ in pairs(craft.hide) do hidden = hidden + 1 end
	return "Filter: " .. (craft.mine and "My recipes" or "All") .. (hidden > 0 and (", " .. hidden .. " hidden") or "")
end

function Panel:FilterLabel()
	if self.filter == "craft" then return self:CraftFilterLabel() end
	local noise = APG:Setting("noise")
	local parts = {}
	if noise.hideDead then parts[#parts + 1] = "Selling only" end
	if (noise.minSure or 0) > 0 then parts[#parts + 1] = string.format("Sure %d%%+", noise.minSure * 100) end
	return "Filter: " .. (#parts > 0 and table.concat(parts, ", ") or "Everything")
end

function Panel:BuildMenu()
	if self.menu then return self.menu end
	local m = CreateFrame("Frame", nil, UIParent)
	m:SetFrameStrata("FULLSCREEN_DIALOG")
	m:SetClampedToScreen(true)
	m:EnableMouse(true)
	local bg = m:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
	m.buttons = {}
	m:Hide()
	self.menu = m
	return m
end

function Panel:ShowMenu(owner, entries)
	local m = self:BuildMenu()
	local width = 200
	for i, e in ipairs(entries) do
		local b = m.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, m)
			b:SetHeight(18)
			b:SetHighlightTexture("Interface\QuestFrame\UI-QuestTitleHighlight", "ADD")
			b.text = text(b, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetPoint("LEFT", b, "LEFT", 8, 0)
			m.buttons[i] = b
		end
		local mark = ""
		if e.checked ~= nil then
			mark = e.checked and (e.radio and "|cffffd100(o)|r " or "|cffffd100[x]|r ") or (e.radio and "( ) " or "[  ] ")
		end
		b.text:SetText(e.heading and ("|cffffd100" .. e.text .. "|r") or (mark .. e.text))
		b:EnableMouse(e.onClick and true or false)
		b:SetScript("OnClick", function()
			if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
			e.onClick()
			APG.Analyze:Run()
			Panel:ShowMenu(owner, Panel:FilterEntries()) -- redraw with the new ticks
		end)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -4 - (i - 1) * 18)
		b:Show()
		local w = b.text.GetStringWidth and b.text:GetStringWidth()
		if type(w) == "number" then width = math.max(width, w + 24) end
	end
	for i = #entries + 1, #m.buttons do m.buttons[i]:Hide() end
	for i = 1, #entries do m.buttons[i]:SetWidth(width) end
	m:SetSize(width + 8, 8 + #entries * 18)
	m:ClearAllPoints()
	m:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
	m.owner = owner
	m:Show()
	if owner.SetText then owner:SetText(self:FilterLabel()) end
end

function Panel:CloseMenu()
	if self.menu then self.menu:Hide() end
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

	-- Column headers (hover for what each means)
	self.headers = {}
	for _, col in ipairs(COLUMNS) do
		local key = col[1]
		local hover = CreateFrame("Frame", nil, f)
		hover:SetPoint("TOPLEFT", f, "TOPLEFT", col[2], -72)
		hover:SetSize(col[3], 14)
		hover:EnableMouse(true)
		local h = text(hover, "OVERLAY", "GameFontNormalSmall", col[4])
		h:SetAllPoints()
		hover:SetScript("OnEnter", function(frame)
			if Panel.VIEWS[Panel.filter] then
				if Panel:SortContext() then Panel:ShowHelp(frame, { "Sort", "Click to sort by this column; click again to flip the order." }) end
				return
			end
			local info = Panel.HEADERS[key]
			Panel:ShowHelp(frame, { info[2], info[3], "|cff888888Click to sort by this column; click again to flip the order.|r" })
		end)
		hover:SetScript("OnLeave", hideTooltip)
		hover:SetScript("OnMouseDown", function() Panel:SortBy(key) end)
		self.headers[key] = h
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

	local filter = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	filter:SetSize(190, 22)
	filter:SetPoint("LEFT", list, "RIGHT", 6, 0)
	filter:SetScript("OnClick", function(btn)
		if Panel.menu and Panel.menu:IsShown() and Panel.menu.owner == btn then
			Panel:CloseMenu()
		else
			hideTooltip()
			Panel:ShowMenu(btn, Panel:FilterEntries())
		end
	end)
	filter:SetScript("OnEnter", function(btn) Panel:ShowHelp(btn, { "Filter",
		"Hide the noise: items that show no sign of selling (the same listings sit for days and none disappear), or anything below a minimum Sure. On the Craft tab, also choose which recipes to show." }, true) end)
	filter:SetScript("OnLeave", hideTooltip)
	self.filterButton = filter

	-- View buttons for the Ledger and Gather tabs (where the shopping list button is on others)
	self.viewButtons = {}
	for tabKey, views in pairs(self.VIEWS) do
		self.viewButtons[tabKey] = {}
		-- Five views leave room for the farming button on the right.
		local w = #views > 4 and 86 or 92
		for i, view in ipairs(views) do
			local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
			b:SetSize(w, 22)
			b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12 + (i - 1) * (w + 2), 10)
			b:SetText(view.label)
			b:SetScript("OnClick", function()
				Panel.view[tabKey], Panel.offset = view.key, 0
				if view.key == "session" then Panel.farmSession = nil end
				Panel:Refresh()
			end)
			b:SetScript("OnEnter", function(btn) Panel:ShowHelp(btn, view.tip, true) end)
			b:SetScript("OnLeave", hideTooltip)
			self.viewButtons[tabKey][view.key] = b
		end
	end

	-- Start or stop a farming session (Gather tab)
	local farm = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	farm:SetSize(120, 22)
	farm:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
	farm:SetScript("OnClick", function() APG.Farm:Toggle() end)
	farm:SetScript("OnEnter", function(btn) Panel:ShowHelp(btn, { "Farming session",
		"Start before you go gathering, stop when you're done. The guide adds up your loot and works out your gold per hour. Same as /apg farm." }, true) end)
	farm:SetScript("OnLeave", hideTooltip)
	self.farmButton = farm

	self:BuildChart(f)

	self.footer = text(f, "OVERLAY", "GameFontDisableSmall", "RIGHT")
	self.footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 16)
	self.footer:SetText("Every purchase is your click.")

	f:SetScript("OnShow", function() APG.Analyze:Run() end)
	f:SetScript("OnHide", function() Panel:CloseMenu() end)
	return f
end

-- The Summary's 7-day profit chart and weekly goal bar.
function Panel:BuildChart(f)
	local c = CreateFrame("Frame", nil, f)
	c:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -96 - CHART_ROWS * ROW_HEIGHT)
	c:SetSize(WIDTH - 40, 112)
	c:Hide()
	self.chart = c
	c.title = text(c, "OVERLAY", "GameFontNormalSmall")
	c.title:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
	c.title:SetText("Profit, last 7 days")
	c.bars, c.labels, c.values = {}, {}, {}
	local barWidth = 50
	for i = 1, 7 do
		local x = 20 + (i - 1) * 70
		local bar = c:CreateTexture(nil, "ARTWORK")
		bar:SetColorTexture(0.2, 0.8, 0.2, 0.8)
		bar:SetWidth(barWidth)
		c.bars[i] = bar
		bar.x = x
		local label = text(c, "OVERLAY", "GameFontDisableSmall", "CENTER")
		label:SetWidth(barWidth + 16)
		label:SetPoint("TOPLEFT", c, "TOPLEFT", x - 8, -72)
		c.labels[i] = label
		local value = text(c, "OVERLAY", "GameFontHighlightSmall", "CENTER")
		value:SetWidth(barWidth + 16)
		c.values[i] = value
	end
	c.goalBack = c:CreateTexture(nil, "BACKGROUND")
	c.goalBack:SetColorTexture(0, 0, 0, 0.6)
	c.goalBack:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -88)
	c.goalBack:SetSize(WIDTH - 40, 16)
	c.goalFill = c:CreateTexture(nil, "ARTWORK")
	c.goalFill:SetColorTexture(1, 0.82, 0, 0.7)
	c.goalFill:SetPoint("TOPLEFT", c.goalBack, "TOPLEFT", 0, 0)
	c.goalFill:SetHeight(16)
	c.goalText = text(c, "OVERLAY", "GameFontHighlightSmall", "CENTER")
	c.goalText:SetAllPoints(c.goalBack)
end

local function dayLabel(t)
	if type(date) ~= "function" then return "" end
	local ok, s = pcall(date, "%a", t)
	return ok and s or ""
end

function Panel:DrawChart(now)
	local c = self.chart
	now = now or APG:Now()
	local daily = APG.Ledger:Daily(7, now)
	local top = 1
	for _, v in ipairs(daily) do top = math.max(top, math.abs(v)) end
	local height = 42
	for i, v in ipairs(daily) do
		local bar, h = c.bars[i], math.max(1, math.abs(v) / top * height)
		bar:ClearAllPoints()
		bar:SetPoint("BOTTOMLEFT", c, "TOPLEFT", bar.x, -68)
		bar:SetHeight(h)
		if v < 0 then bar:SetColorTexture(0.9, 0.2, 0.2, 0.8) else bar:SetColorTexture(0.2, 0.8, 0.2, 0.8) end
		c.labels[i]:SetText(i == 7 and "Today" or dayLabel(now - (7 - i) * DAY))
		c.values[i]:ClearAllPoints()
		c.values[i]:SetPoint("BOTTOMLEFT", c, "TOPLEFT", bar.x - 8, -66 + h)
		c.values[i]:SetText(v ~= 0 and money(v) or "")
	end
	local goal, profit, share = self:Goal(now)
	if goal then
		c.goalFill:SetWidth(math.max(1, (WIDTH - 40) * share))
		c.goalFill:Show()
		c.goalText:SetText(string.format("Weekly goal: %s of %s (%d%%)", money(profit), money(goal), share * 100))
	else
		c.goalFill:Hide()
		c.goalText:SetText("No weekly goal yet. Set one with /apg goal 50g")
	end
end

local COLORS = { red = { 1, 0.3, 0.3 }, warn = { 1, 0.7, 0.3 }, good = { 0.4, 1, 0.4 }, dim = { 0.55, 0.55, 0.55 } }

function Panel:Refresh()
	local f = self.frame
	if not f or not f:IsShown() then return end
	for key, b in pairs(self.tabs) do
		if key == self.filter then b:LockHighlight() else b:UnlockHighlight() end
	end
	local ledger = self.VIEWS[self.filter] ~= nil -- a tab with views (Ledger, Gather)
	local view = ledger and self:ViewData() or nil
	local list = ledger and view.rows or self:List()
	local sortContext = self:SortContext()
	if not ledger and self.sortBy[sortContext] then
		local copy = {}
		for i, o in ipairs(list) do copy[i] = o end
		list = self:SortRows(sortContext, copy, self.OPPORTUNITY_SORT)
	end
	self.count = #list
	self.status:SetText(self:Status())
	for _, col in ipairs(COLUMNS) do
		local key = col[1]
		local label = ledger and (view.headers[key] or "") or self.HEADERS[key][1]
		local choice = sortContext and self.sortBy[sortContext]
		if choice and choice.key == key and label ~= "" then label = label .. (choice.desc and " v" or " ^") end
		self.headers[key]:SetText(label)
	end
	self.listButton:SetShown(not ledger)
	local craftTab = self.filter == "craft"
	self.filterButton:SetShown(not ledger)
	self.filterButton:SetText(self:FilterLabel())
	if ledger then self:CloseMenu() end
	for tabKey, buttons in pairs(self.viewButtons) do
		for key, b in pairs(buttons) do
			b:SetShown(tabKey == self.filter)
			if key == self.view[tabKey] then b:LockHighlight() else b:UnlockHighlight() end
		end
	end
	local gatherTab = self.filter == "gather"
	self.farmButton:SetShown(gatherTab)
	self.farmButton:SetText(APG.Farm:Current() and "Stop farming" or "Start farming")
	self.footer:SetShown(not gatherTab)
	local chart = ledger and view.chart
	self.chart:SetShown(chart and true or false)
	if chart then self:DrawChart() end

	for i, row in ipairs(self.rows) do
		local entry = list[i + self.offset]
		row.opportunity, row.entry = nil, nil
		if not entry or (chart and i > CHART_ROWS) then
			row:Hide()
		elseif ledger then
			row:Show()
			row.entry = entry
			row.icon:Hide()
			row.cells.name:SetWidth(entry.labelWidth or (entry.wide and WIDE_WIDTH or NAME_WIDTH))
			local color = COLORS[entry.color] or { 1, 1, 1 }
			for key, cell in pairs(row.cells) do
				cell:SetText(entry.cells[key] or "")
				cell:SetTextColor(color[1], color[2], color[3])
			end
		else
			row:Show()
			row.opportunity = entry
			local data = self:RowData(entry)
			row.cells.name:SetWidth(NAME_WIDTH)
			for key, cell in pairs(row.cells) do
				cell:SetText(data[key] or "")
				cell:SetTextColor(1, 1, 1)
			end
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
		if craftTab and APG:Setting("craft").mine and not next(APG.Professions:Known()) then
			self.status:SetText("Open each of your profession windows once so the guide learns your recipes.")
		else
			self.status:SetText(self:Status() .. "  |  Nothing here yet")
		end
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
