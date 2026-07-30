local replay_visibility_controller = {}
replay_visibility_controller.__index = replay_visibility_controller

function replay_visibility_controller.is_visual_instance(instance)
	return instance:IsA("BasePart")
		or instance:IsA("Decal")
		or instance:IsA("DataModelMesh")
		or instance:IsA("SurfaceAppearance")
		or instance:IsA("Attachment")
		or instance:IsA("ParticleEmitter")
		or instance:IsA("Trail")
		or instance:IsA("Beam")
		or instance:IsA("Highlight")
		or instance:IsA("BillboardGui")
end

local function is_effect(instance)
	return instance:IsA("ParticleEmitter")
		or instance:IsA("Trail")
		or instance:IsA("Beam")
		or instance:IsA("Highlight")
		or instance:IsA("BillboardGui")
end

function replay_visibility_controller.new(clone_attribute, decal_attribute)
	return setmetatable({
		clone_attribute = clone_attribute,
		decal_attribute = decal_attribute,
		records = {},
	}, replay_visibility_controller)
end

local function restore_instance(self, record, instance)
	local part_transparency = record.hidden_parts[instance]
	if part_transparency ~= nil and instance:IsA("BasePart") then
		instance.LocalTransparencyModifier = part_transparency
		record.hidden_parts[instance] = nil
	end
	local decal_transparency = record.hidden_decals[instance]
	if decal_transparency ~= nil and instance:IsA("Decal") then
		instance.Transparency = if record.force_decals_visible then 0 else decal_transparency
		instance:SetAttribute(self.decal_attribute, nil)
		record.hidden_decals[instance] = nil
	end
	local effect_enabled = record.hidden_effects[instance]
	if effect_enabled ~= nil and is_effect(instance) then
		instance.Enabled = effect_enabled
		record.hidden_effects[instance] = nil
	end
end

local function hide_instance(self, record, instance)
	if instance:IsA("BasePart") then
		if record.hidden_parts[instance] == nil then
			record.hidden_parts[instance] = instance.LocalTransparencyModifier
		end
		instance.LocalTransparencyModifier = 1
	elseif instance:IsA("Decal") then
		if record.hidden_decals[instance] == nil then
			record.hidden_decals[instance] = instance.Transparency
		end
		if instance:GetAttribute(self.decal_attribute) == nil then
			instance:SetAttribute(self.decal_attribute, record.hidden_decals[instance])
		end
		instance.Transparency = 1
	elseif is_effect(instance) then
		if record.hidden_effects[instance] == nil then
			record.hidden_effects[instance] = instance.Enabled
		end
		instance.Enabled = false
	end
end

local function add_instance(self, record, instance)
	if instance:IsA("BasePart") then
		record.parts[instance] = true
	elseif instance:IsA("Decal") then
		record.decals[instance] = true
	elseif is_effect(instance) then
		record.effects[instance] = true
	end
	if record.hidden then
		hide_instance(self, record, instance)
	end
end

local function remove_instance(self, record, instance)
	restore_instance(self, record, instance)
	record.parts[instance] = nil
	record.decals[instance] = nil
	record.effects[instance] = nil
end

function replay_visibility_controller:register(model, force_decals_visible)
	if not model or not model:IsA("Model") or model:GetAttribute(self.clone_attribute) then
		return nil
	end
	local record = self.records[model]
	if record then
		record.force_decals_visible = record.force_decals_visible or force_decals_visible == true
		return record
	end
	record = {
		model = model,
		force_decals_visible = force_decals_visible == true,
		hidden = false,
		parts = {},
		decals = {},
		effects = {},
		hidden_parts = {},
		hidden_decals = {},
		hidden_effects = {},
		connections = {},
	}
	self.records[model] = record
	for _, descendant in model:GetDescendants() do
		add_instance(self, record, descendant)
	end
	table.insert(record.connections, model.DescendantAdded:Connect(function(descendant)
		add_instance(self, record, descendant)
	end))
	table.insert(record.connections, model.DescendantRemoving:Connect(function(descendant)
		remove_instance(self, record, descendant)
	end))
	table.insert(record.connections, model.Destroying:Connect(function()
		self:unregister(model)
	end))
	return record
end

function replay_visibility_controller:hide(model)
	local record = self.records[model]
	if not record or record.hidden or not model.Parent then
		return
	end
	record.hidden = true
	for instance in record.parts do
		hide_instance(self, record, instance)
	end
	for instance in record.decals do
		hide_instance(self, record, instance)
	end
	for instance in record.effects do
		hide_instance(self, record, instance)
	end
end

function replay_visibility_controller:hide_all()
	for model in self.records do
		self:hide(model)
	end
end

function replay_visibility_controller:restore(model)
	local record = self.records[model]
	if not record then
		return
	end
	record.hidden = false
	for instance in record.parts do
		restore_instance(self, record, instance)
	end
	for instance in record.decals do
		restore_instance(self, record, instance)
	end
	for instance in record.effects do
		restore_instance(self, record, instance)
	end
	table.clear(record.hidden_parts)
	table.clear(record.hidden_decals)
	table.clear(record.hidden_effects)
	if record.force_decals_visible then
		for decal in record.decals do
			if decal.Parent then
				decal.Transparency = 0
				decal:SetAttribute(self.decal_attribute, nil)
			end
		end
	end
end

function replay_visibility_controller:restore_all()
	for model in self.records do
		self:restore(model)
	end
end

function replay_visibility_controller:unregister(model)
	local record = self.records[model]
	if not record then
		return
	end
	self:restore(model)
	self.records[model] = nil
	for _, connection in record.connections do
		connection:Disconnect()
	end
	table.clear(record.connections)
end

function replay_visibility_controller:clear()
	local models = {}
	for model in self.records do
		table.insert(models, model)
	end
	for _, model in models do
		self:unregister(model)
	end
end

return replay_visibility_controller
