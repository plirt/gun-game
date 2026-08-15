local NpcValues = {}

local metadata_by_instance = {}

function NpcValues.GetMetadata(parent)
	if not parent then
		return nil
	end

	if not metadata_by_instance[parent] then
		metadata_by_instance[parent] = {}
	end
	return metadata_by_instance[parent]
end

function NpcValues.SetMetadata(parent, metadata)
	if not parent then
		return nil
	end

	metadata_by_instance[parent] = metadata or {}
	return metadata_by_instance[parent]
end

function NpcValues.ClearMetadata(parent)
	if parent then
		metadata_by_instance[parent] = nil
	end
end

function NpcValues.ReadString(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "string" then
		return value
	end
	return fallback or ""
end

function NpcValues.ReadNumber(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "number" then
		return value
	end
	return fallback
end

function NpcValues.ReadBool(parent, name, fallback)
	local metadata = metadata_by_instance[parent]
	local value = metadata and metadata[name] or parent and parent:GetAttribute(name)

	if type(value) == "boolean" then
		return value
	end
	return fallback
end

function NpcValues.WriteString(parent, name, text)
	local metadata = NpcValues.GetMetadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = tostring(text or "")
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.WriteNumber(parent, name, number)
	local metadata = NpcValues.GetMetadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = number
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.WriteBool(parent, name, bool)
	local metadata = NpcValues.GetMetadata(parent)

	if not metadata then
		return nil
	end

	metadata[name] = bool == nil and true or bool
	parent:SetAttribute(name, metadata[name])
	return metadata[name]
end

function NpcValues.Clear(parent, name)
	local metadata = metadata_by_instance[parent]
	if metadata then
		metadata[name] = nil
	end
	if parent then
		parent:SetAttribute(name, nil)
	end
end

function NpcValues.GetPart(model, names)
	for _, name in names do
		local part = model:FindFirstChild(name, true)

		if part and part:IsA("BasePart") then
			return part
		end
	end
	return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

function NpcValues.GetOrCreateAnimator(humanoid)
	local animator = humanoid:FindFirstChildWhichIsA("Animator")

	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	return animator
end
return NpcValues


