local GunCatalog = {}

local ROTATION_SECONDS = 300
local SHOP_SIZE = 3

export type WeaponDefinition = {
	id: string,
	display_name: string,
	category: string,
	price: number,
	rarity: string,
	tagline: string,
	width: number,
	height: number,
	shop_enabled: boolean?,
}

export type PublicWeaponDefinition = {
	id: string,
	display_name: string,
	category: string,
	price: number,
	rarity: string,
	tagline: string,
	width: number,
	height: number,
}

local WEAPONS: { WeaponDefinition } = {
	{
		id = "GLOCK",
		display_name = "Glock",
		category = "firearm",
		price = 0,
		rarity = "Starter",
		tagline = "Back to basics lol",
		width = 2,
		height = 1,
	},
	{
		id = "MUTANT",
		display_name = "Mutant",
		category = "firearm",
		price = 250,
		rarity = "Starter",
		tagline = "The Glocks humble upgrade.",
		width = 4,
		height = 2,
	},
	{
		id = "REMINGTON",
		display_name = "Remington 870",
		category = "firearm",
		price = 500,
		rarity = "Starter",
		tagline = "Shotgun",
		width = 5,
		height = 1,
	},
	{
		id = "GRENADE",
		display_name = "Frag Grenade",
		category = "utility",
		price = 0,
		rarity = "Utility",
		tagline = "Three second fuse",
		width = 1,
		height = 1,
		shop_enabled = false,
	},
}

local by_id: { [string]: WeaponDefinition } = {}
local public_catalog: { PublicWeaponDefinition } = {}

for _, weapon in WEAPONS do
	table.freeze(weapon)
	by_id[weapon.id] = weapon
	table.insert(public_catalog, table.freeze({
		id = weapon.id,
		display_name = weapon.display_name,
		category = weapon.category,
		price = weapon.price,
		rarity = weapon.rarity,
		tagline = weapon.tagline,
		width = weapon.width,
		height = weapon.height,
	}))
end

table.freeze(WEAPONS)
table.freeze(public_catalog)

function GunCatalog.GetWeapon(gun_id: string): WeaponDefinition?
	return by_id[gun_id]
end

function GunCatalog.GetAll(): { WeaponDefinition }
	return WEAPONS
end

function GunCatalog.SerializePublic(): { PublicWeaponDefinition }
	return public_catalog
end

function GunCatalog.GetRotationIndex(now: number?): number
	return math.floor((now or os.time()) / ROTATION_SECONDS)
end

function GunCatalog.GetRotationEndsAt(now: number?): number
	return (GunCatalog.GetRotationIndex(now) + 1) * ROTATION_SECONDS
end

function GunCatalog.GetShop(now: number?): { string }
	local available = {}
	for _, weapon in WEAPONS do
		if weapon.shop_enabled ~= false then
			table.insert(available, weapon)
		end
	end

	local start_index = GunCatalog.GetRotationIndex(now) % #available + 1
	local shop = {}
	for offset = 0, math.min(SHOP_SIZE, #available) - 1 do
		local index = (start_index + offset - 1) % #available + 1
		table.insert(shop, available[index].id)
	end
	return shop
end

function GunCatalog.IsInShop(gun_id: string, now: number?): boolean
	for _, shop_gun_id in GunCatalog.GetShop(now) do
		if shop_gun_id == gun_id then
			return true
		end
	end
	return false
end

return GunCatalog
