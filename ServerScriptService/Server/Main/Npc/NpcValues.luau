local NpcValues = {}

local metadata_by_instance = {}

function NpcValues.get_metadata(parent)
	if not parent then
		return nil
	end

	if not metadata_by_instance[parent] then
		metadata_by_instance[parent] = {}
	end
	return metadata_by_instance[parent]
end

function NpcValues.set_metadata(parent, metadata)
	if not parent then
		return nil
	end

	metadata_by_instance[parent] = metadata or {}
	return metadata_by_instance[parent]
end

function NpcValues.clear_metadata(parent)
	if parent then
		metadata_by_instance[parent] = nil
	end
end

function NpcValues.read_string(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "string" then
		return value
	end
	return fallback or ""
end

function NpcValues.read_number(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "number" then
		return value
	end
	return fallback
end

function NpcValues.read_bool(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "boolean" then
		return value
	end
	return fallback
end

function NpcValues.write_string(parent, name, text)
	local metadata = NpcValues.get_metadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = tostring(text or "")
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.write_number(parent, name, number)
	local metadata = NpcValues.get_metadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = number
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.write_bool(parent, name, bool)
	local metadata = NpcValues.get_metadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = bool == nil and true or bool
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.clear(parent, name)
	local metadata = metadata_by_instance[parent]
	if metadata then
		metadata[name] = nil
	end
	if parent then
		parent:SetAttribute(name, nil)
	end
end

function NpcValues.get_part(model, names)
	for _, name in names do
		local part = model:FindFirstChild(name, true)

		if part and part:IsA("BasePart") then
			return part
		end
	end
	return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

function NpcValues.get_or_create_animator(humanoid)
	local animator = humanoid:FindFirstChildWhichIsA("Animator")

	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	return animator
end
return NpcValues


