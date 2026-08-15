local EconomyService = {}
EconomyService.__index = EconomyService

export type TransactionFailureReason = "invalid_amount" | "insufficient_funds" | "profile_read_only"
export type TransactionResult =
	{ success: true, previous_balance: number, current_balance: number }
	| { success: false, reason: TransactionFailureReason }

export type CurrencyStore = {
	GetBalance: (player: Player) -> number,
	ApplyCashDelta: (player: Player, amount: number) -> {
		success: boolean,
		previous_balance: number?,
		current_balance: number?,
		reason: string?,
	},
}

export type Economy = {
	GetBalance: (self: Economy, player: Player) -> number,
	AddCash: (self: Economy, player: Player, amount: number, reason: string) -> TransactionResult,
	TrySpendCash: (self: Economy, player: Player, amount: number, reason: string) -> TransactionResult,
}

local function is_valid_amount(amount: number): boolean
	return amount > 0 and amount % 1 == 0 and amount == amount and amount < math.huge
end

function EconomyService.New(currency_store: CurrencyStore, publish_balance: (Player, string, number, number) -> ()): Economy
	assert(currency_store, "EconomyService requires a currency store")
	assert(publish_balance, "EconomyService requires a balance publisher")
	return setmetatable({
		currency_store = currency_store,
		publish_balance = publish_balance,
	}, EconomyService)
end

function EconomyService:GetBalance(player: Player): number
	return self.currency_store.GetBalance(player)
end

function EconomyService:AddCash(player: Player, amount: number, reason: string): TransactionResult
	if not is_valid_amount(amount) then
		return { success = false, reason = "invalid_amount" }
	end
	local result = self.currency_store.ApplyCashDelta(player, amount)
	if not result.success then
		return { success = false, reason = result.reason :: TransactionFailureReason }
	end
	self.publish_balance(player, reason, amount, result.current_balance)
	return result :: TransactionResult
end

function EconomyService:TrySpendCash(player: Player, amount: number, reason: string): TransactionResult
	if not is_valid_amount(amount) then
		return { success = false, reason = "invalid_amount" }
	end
	if self.currency_store.GetBalance(player) < amount then
		return { success = false, reason = "insufficient_funds" }
	end
	local result = self.currency_store.ApplyCashDelta(player, -amount)
	if not result.success then
		return { success = false, reason = result.reason :: TransactionFailureReason }
	end
	self.publish_balance(player, reason, -amount, result.current_balance)
	return result :: TransactionResult
end

return EconomyService
