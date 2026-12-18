-- Auctionator Profit Guide
-- Spending: every drop in your gold that isn't an item purchase goes in the ledger as an
-- expense, named by the window that was open (or just closed) when it happened:
--   merchant -> repairs (vendor purchases themselves are recorded by Merchant)
--   trainer -> training, flight master -> flights, mailbox -> postage and COD,
--   trade -> trades with players, guild bank, barber; anything else -> other
-- The auction house is skipped: purchases arrive by mail, deposits are tracked per listing.

local ADDON, APG = ...

local Spending = {}
APG.Spending = Spending

Spending.NAMES = {
	repairs = "Repairs",
	training = "Training",
	flights = "Flights",
	mail = "Postage and COD",
	trades = "Trades with players",
	guildbank = "Guild bank",
	barber = "Barber",
	other = "Other",
}
Spending.ORDER = { "repairs", "training", "flights", "mail", "trades", "guildbank", "barber", "other" }

-- Which expense each window explains; false: spending there is recorded elsewhere.
local CATEGORY = {
	auction = false, merchant = "repairs", trainer = "training", taxi = "flights", mail = "mail",
	trade = "trades", guildbank = "guildbank", barber = "barber",
}
-- When two apply, the first wins.
local PRIORITY = { "auction", "merchant", "mail", "trade", "trainer", "taxi", "guildbank", "barber" }
-- Seconds after a window closes that a drop in gold still belongs to it (a flight is paid
-- as the map closes, a trade as its window does).
local GRACE = 10

Spending.open, Spending.closed = {}, {}
Spending.explained, Spending.explainedAt = 0, 0

function Spending:Open(context)
	self.open[context], self.closed[context] = true, nil
end

function Spending:Close(context, now)
	if self.open[context] then
		self.open[context], self.closed[context] = nil, now or APG:Now()
	end
end

-- The window a drop in gold right now belongs to, or nil.
function Spending:Context(now)
	for _, c in ipairs(PRIORITY) do
		if self.open[c] or (self.closed[c] and now - self.closed[c] <= GRACE) then return c end
	end
	return nil
end

-- Money about to leave for something recorded elsewhere (a vendor purchase).
function Spending:Explain(copper, now)
	now = now or APG:Now()
	if now - self.explainedAt > GRACE then self.explained = 0 end
	self.explained, self.explainedAt = self.explained + copper, now
end

-- Your gold is now `money`. Returns the expense it recorded, if any.
function Spending:OnMoney(money, now)
	if type(money) ~= "number" then return nil end
	now = now or APG:Now()
	local last = self.last
	self.last = money
	if not last or money >= last then return nil end
	local spent = last - money
	if now - self.explainedAt <= GRACE and self.explained > 0 then
		local covered = math.min(spent, self.explained)
		self.explained, spent = self.explained - covered, spent - covered
	end
	if spent <= 0 then return nil end
	local category = CATEGORY[self:Context(now) or ""]
	if category == false then return nil end
	return APG.Ledger:Expense(category or "other", spent, now)
end

local function money()
	if type(GetMoney) ~= "function" then return nil end
	local ok, m = pcall(GetMoney)
	return ok and APG:Number(m) or nil
end

local frame = CreateFrame("Frame")
local handlers = {}

local function opens(context) return function() Spending:Open(context) end end
local function closes(context) return function() Spending:Close(context) end end

handlers.MERCHANT_SHOW, handlers.MERCHANT_CLOSED = opens("merchant"), closes("merchant")
handlers.AUCTION_HOUSE_SHOW, handlers.AUCTION_HOUSE_CLOSED = opens("auction"), closes("auction")
handlers.MAIL_SHOW, handlers.MAIL_CLOSED = opens("mail"), closes("mail")
handlers.TRADE_SHOW, handlers.TRADE_CLOSED = opens("trade"), closes("trade")
handlers.TRAINER_SHOW, handlers.TRAINER_CLOSED = opens("trainer"), closes("trainer")
handlers.TAXIMAP_OPENED, handlers.TAXIMAP_CLOSED = opens("taxi"), closes("taxi")
handlers.GUILDBANKFRAME_OPENED, handlers.GUILDBANKFRAME_CLOSED = opens("guildbank"), closes("guildbank")
handlers.BARBER_SHOP_OPEN, handlers.BARBER_SHOP_CLOSE = opens("barber"), closes("barber")

-- The modern client opens most of these windows through the interaction manager.
local INTERACTIONS = {
	Merchant = "merchant", Auctioneer = "auction", MailInfo = "mail", TradePartner = "trade",
	Trainer = "trainer", TaxiNode = "taxi", GuildBanker = "guildbank", Barber = "barber",
}
local function interaction(kind)
	kind = APG:Number(kind)
	local enum = Enum and Enum.PlayerInteractionType
	if not kind or type(enum) ~= "table" then return nil end
	for name, context in pairs(INTERACTIONS) do
		if enum[name] == kind then return context end
	end
	return nil
end
function handlers.PLAYER_INTERACTION_MANAGER_FRAME_SHOW(kind)
	local c = interaction(kind)
	if c then Spending:Open(c) end
end
function handlers.PLAYER_INTERACTION_MANAGER_FRAME_HIDE(kind)
	local c = interaction(kind)
	if c then Spending:Close(c) end
end

function handlers.PLAYER_ENTERING_WORLD()
	Spending.last = money()
end

function handlers.PLAYER_MONEY()
	if APG.db then Spending:OnMoney(money()) end
end

for event in pairs(handlers) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if fn then fn(...) end
end)

table.insert(APG.onLoad, function() Spending.last = money() end)
