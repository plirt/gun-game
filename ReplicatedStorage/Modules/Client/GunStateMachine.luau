local GunStateMachine = {}

export type WeaponState = "idle" | "equipping" | "reloading" | "unequipping" | "blocked"

local ALLOWED: { [WeaponState]: { [WeaponState]: boolean } } = {
	idle = { equipping = true, reloading = true, unequipping = true, blocked = true },
	equipping = { idle = true, unequipping = true, blocked = true },
	reloading = { idle = true, unequipping = true, blocked = true },
	unequipping = { idle = true, blocked = true },
	blocked = { idle = true },
}

function GunStateMachine.set(manager, next_state: WeaponState): boolean
	local current_state = manager.weapon_state or "idle"
	if current_state == next_state then
		return true
	end
	if not ALLOWED[current_state] or not ALLOWED[current_state][next_state] then
		return false
	end
	manager.weapon_state = next_state
	return true
end

function GunStateMachine.is_busy(manager): boolean
	return manager.weapon_state == "equipping" or manager.weapon_state == "reloading" or manager.weapon_state == "unequipping" or manager.weapon_state == "blocked"
end

function GunStateMachine.can_fire(manager): boolean
	return manager.weapon_state == "idle" and manager.equipped and not manager.reloading and not manager.equipping and not manager.unequipping
end

return GunStateMachine
