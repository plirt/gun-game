return function(test_context)
	local WeaponSession = require(game.StarterPlayer.StarterPlayerScripts.Client.Main.WeaponSession)
	local expect = test_context.expect

	local function create_manager()
		local calls = { fire = 0, aim = 0 }
		return {
			calls = calls,
			EndFire = function()
				calls.fire += 1
			end,
			EndAim = function()
				calls.aim += 1
			end,
			Unequip = function()
				return true
			end,
			Destroy = function() end,
		}
	end

	-- Firearm and utility transitions remain mutually exclusive behind the owner API.
	test_context.Test("weapon lifecycle preserves one active item", function()
		local session = WeaponSession.New()
		local manager = create_manager()
		session:SetFirearm(1, "TEST", manager)
		expect.Equal(session:GetInputConsumer(), manager)
		expect.Truthy(session:IsEquipped())
		session:SetUtility(3, "GRENADE")
		expect.Falsy(session:IsEquipped())
		expect.Equal(session:GetActiveUtilityId(), "GRENADE")
		expect.Equal(session:GetActiveSlot(), 3)
	end)

	-- Pending utility intent is consumed exactly once.
	test_context.Test("pending utility use has explicit consumption", function()
		local session = WeaponSession.New()
		session:SetPendingUtility(3)
		session:SetPendingUtilityUse(true)
		expect.Equal(session:GetPendingUtilitySlot(), 3)
		expect.Truthy(session:ConsumePendingUtilityUse())
		expect.Falsy(session:ConsumePendingUtilityUse())
	end)

	-- Stopping input delegates only to the active semantic consumer.
	test_context.Test("active input consumer receives release commands", function()
		local session = WeaponSession.New()
		local manager = create_manager()
		session:SetFirearm(1, "TEST", manager)
		session:StopActiveInput()
		expect.Equal(manager.calls.fire, 1)
		expect.Equal(manager.calls.aim, 1)
	end)

	-- Attachment snapshots cannot mutate the session without an owner operation.
	test_context.Test("attachment state is copied across the owner boundary", function()
		local session = WeaponSession.New()
		local source = { TEST = { Sight = "RedDot" } }
		session:ReplaceWeaponAttachments(source)
		source.TEST.Sight = "ExternalMutation"
		local snapshot = session:GetAttachments("TEST")
		expect.Equal(snapshot.Sight, "RedDot")
		snapshot.Sight = "ViewMutation"
		expect.Equal(session:GetAttachments("TEST").Sight, "RedDot")
		expect.Truthy(session:ConfigureAttachment("TEST", "Sight", "HolographicA"))
		expect.Equal(session:GetAttachments("TEST").Sight, "HolographicA")
	end)

	-- Authoritative weapon payloads update only the matching registered manager.
	test_context.Test("authoritative state is applied by the weapon owner", function()
		local session = WeaponSession.New()
		local manager = create_manager()
		manager.last_server_weapon_sequence = 2
		manager.reloading = false
		session:SetManager("TEST", manager)
		session:ApplyAuthoritativeState({ gun_name = "TEST", sequence = 3, magazine = 7.9, reserve = 20.4 })
		expect.Equal(manager.last_server_weapon_sequence, 3)
		expect.Equal(manager.magazine, 7)
		expect.Equal(manager.reserve, 20)
		session:ApplyAuthoritativeState({ gun_name = "TEST", sequence = 2, magazine = 1 })
		expect.Equal(manager.magazine, 7)
	end)
end
