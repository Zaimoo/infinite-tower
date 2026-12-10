-- Run on the Studio server. Exercises the visual swap on a detached copy of the real plot forge.
return function()
	local smithy = require(game:GetService("ServerScriptService").Core.CrownfireSmithy)
	local plots = workspace:WaitForChild("WaitingRoomPlots")
	local original = assert(plots:FindFirstChild("Building_Blacksmith", true), "Load an occupied plot first")
	local model, template = original:Clone(), Instance.new("Model")
	local importedCF = CFrame.new(80, 16, -30) * CFrame.Angles(0.26, -0.85, 0.49)
	local function mesh(name: string, localPosition: Vector3)
		local m = Instance.new("MeshPart")
		m.Name = name
		m.Size = Vector3.new(0.5, 0.5, 0.5)
		m.CFrame = importedCF * CFrame.new(localPosition * 1.37)
		m.Anchored = true
		m.Parent = template
		return m
	end
	local ok, err = pcall(function()
		mesh("Crown_Origin", Vector3.zero)
		mesh("Crown_Right", Vector3.xAxis * 10)
		mesh("Crown_Front", Vector3.zAxis * 10)
		mesh("Crown_Terrace", Vector3.new(0, 0.265, 0))
		mesh("Crown_HearthStone", Vector3.new(-10.5, 5.3, -9.35))
		mesh("Crown_Anvil", Vector3.new(-11.5, 2.48, 5.2))
		local installed = model:FindFirstChild("CrownfireArt")
		if installed then installed:Destroy() end
		local anchors, prompts = {}, {}
		for i, offset in smithy.SlotOffsets do
			local slot = model.Pedestals["Pedestal_" .. i]
			local earlier = slot:FindFirstChild("Crown_Pedestal_" .. i)
			if earlier then earlier:Destroy() end
			mesh("Crown_Pedestal_" .. i, offset + Vector3.yAxis * 2.065)
			mesh("Crown_Rune_" .. i, offset + Vector3.yAxis * 3.60)
			slot:SetAttribute("Unlocked", i <= 2)
			slot:SetAttribute("RollSeq", 73)
			anchors[i] = { slot.PedestalRoot.DisplayAnchor, slot.PedestalRoot.DisplayAnchor.WorldCFrame }
			prompts[i] = assert(slot:FindFirstChild("BuyArtifactPrompt", true))
		end
		local anvil = assert(model.AnvilClickBox:FindFirstChildOfClass("ClickDetector"))
		local smelter = assert(model.FacilityInteraction:FindFirstChildOfClass("ProximityPrompt"))
		local strike = model.AnvilFace.AnvilStrikeBurst
		smithy.Mount(model, template)
		for i=1,6 do
			local slot = model.Pedestals["Pedestal_" .. i]
			local stone = slot["Crown_Pedestal_" .. i]
			local anchor = slot.PedestalRoot.DisplayAnchor
			assert(anchor == anchors[i][1] and anchor.WorldCFrame == anchors[i][2])
			assert(slot:FindFirstChild("BuyArtifactPrompt", true) == prompts[i])
			assert(slot:GetAttribute("RollSeq") == 73)
			assert(stone.Transparency == (if i <= 2 then 0 else 1))
			assert(slot.RuneRing:IsA("MeshPart") and slot.RuneRing.Material == Enum.Material.Neon)
			local offset = slot.PedestalRoot.CFrame:PointToObjectSpace(stone.Position) / model:GetScale()
			assert((offset - Vector3.new(0, -0.015, 0)).Magnitude < 0.01)
		end
		local shell = model.CrownfireArt
		local root = model.PrimaryPart :: BasePart
		local center = root.CFrame * CFrame.new(0, -root.Size.Y/2, 0)
		local localAnvil = center:PointToObjectSpace(shell.Crown_Anvil.Position) / model:GetScale()
		assert((localAnvil - Vector3.new(-11.5,2.48,5.2)).Magnitude < 0.01)
		assert(not shell.Crown_Anvil.CanQuery and anvil.Parent == model.AnvilClickBox)
		assert(smelter.Parent == model.FacilityInteraction and strike.Parent == model.AnvilFace)
		smithy.Mount(model, template)
		assert(model.CrownfireArt == shell and not model:FindFirstChild("Crown_Origin",true))
	end)
	model:Destroy()
	template:Destroy()
	assert(ok, err)
	return "All six display transforms, unlocks, roll attributes, click detector, prompts, rune inlays and anvil effect survived the swap"
end
