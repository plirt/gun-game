local SpawnProtectionService = require(script.Parent.Parent.SpawnProtectionService)

local CombatDamageService = {}

function CombatDamageService.Apply(damage_recorder, attacker, applications, item_id)
	for _, application in applications do
		local character = application.humanoid.Parent
		if SpawnProtectionService.IsProtected(character) then
			continue
		end
		if application.hit_model then
			damage_recorder.npc_hit_data[application.hit_model] = {
				origin = application.origin,
				position = application.position,
				direction = application.direction,
			}
		end
		local health_before = application.humanoid.Health
		damage_recorder.RecordDamage(attacker, application.humanoid)
		application.humanoid:TakeDamage(application.damage)
		local health_after = application.humanoid.Health
		if damage_recorder.RecordApplication then
			damage_recorder.RecordApplication(attacker, application, item_id, health_before, health_after)
		end
		if health_before > 0 and health_after <= 0 then
			damage_recorder.RecordLethalShot(attacker, application.humanoid, application, item_id)
			damage_recorder.RecordDeath(application.humanoid)
		end
	end
end

return CombatDamageService
