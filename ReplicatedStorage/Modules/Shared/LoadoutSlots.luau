local LoadoutSlots = {}

local SLOTS = {
	{ id = 1, key = "primary", display_name = "Primary", category = "firearm", key_code = Enum.KeyCode.One },
	{ id = 2, key = "secondary", display_name = "Secondary", category = "firearm", key_code = Enum.KeyCode.Two },
	{ id = 3, key = "utility", display_name = "Utility", category = "utility", key_code = Enum.KeyCode.Three },
}

local by_id = {}
for _, slot in SLOTS do
	by_id[slot.id] = slot
end

function LoadoutSlots.get_all()
	return SLOTS
end

function LoadoutSlots.get(slot_id)
	return by_id[slot_id]
end

function LoadoutSlots.get_count()
	return #SLOTS
end

function LoadoutSlots.create_empty()
	local loadout = {}
	for _, slot in SLOTS do
		loadout[slot.id] = ""
	end
	return loadout
end

function LoadoutSlots.accepts(slot_id, category)
	local slot = by_id[slot_id]
	return slot ~= nil and slot.category == category
end

function LoadoutSlots.find_other_slot(slot_id, category)
	for _, slot in SLOTS do
		if slot.id ~= slot_id and slot.category == category then
			return slot.id
		end
	end
	return nil
end

return LoadoutSlots
