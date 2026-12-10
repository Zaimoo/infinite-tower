local Layout=require(nodes["ServerScriptService.Core.TowerLayout"])
local Floors=require(nodes["ReplicatedStorage.Shared.Config.TowerFloorConfig"])
local Mobs=require(nodes["ReplicatedStorage.Shared.Config.MobCatalog"])
local Combat=require(nodes["ReplicatedStorage.Shared.Config.FirstBiomeCombat"])
local Rules=require(nodes["ReplicatedStorage.Shared.Util.TowerSanctuaryRules"])
local RelicConfig=require(nodes["ReplicatedStorage.Shared.Config.RelicConfig"])
local passed=0
local function test(name,fn) fn(); passed+=1; print("PASS "..name) end
test("Canonical biome progression and all five room envelopes",function()
	local order={"verdant_ruins","fungal_hollow","ashen_dunes","frozen_citadel","infernal_foundry","thunder_highlands","corrupted_grove","sunken_sanctuary","astral_archives","abyssal_throne"}
	local widths,depths,heights={380,420,460,510,560},{420,470,520,580,640},{130,140,155,170,190}
	for b,id in order do
		assert(Mobs.Biomes[b].Id==id)
		for i=1,5 do
			assert(Floors.Get((b-1)*5+i).BiomeId==id)
			local room=Layout.Get(i)
			assert(room.Width==widths[i] and room.Depth==depths[i] and room.Height==heights[i])
		end
	end
end)
test("Every terrace connects to sanctuary with broad slopes at most fifteen degrees",function()
	for i=1,5 do
		local room=Layout.Get(i)
		local visited={Sanctuary=true}
		for _=1,10 do
			for _,link in room.Links do
				local length=math.sqrt((link.BX-link.AX)^2+(link.BZ-link.AZ)^2)
				assert(length>0 and link.Width>=24 and math.abs(link.BY-link.AY)/length<=math.tan(math.rad(15)))
				if visited[link.From] or visited[link.To] then visited[link.From]=true; visited[link.To]=true end
			end
		end
		for id,p in room.Platforms do
			assert(visited[id],"Unreachable terrace "..id)
			assert(math.abs(p.X)+p.Width/2<=room.Width/2 and math.abs(p.Z)+p.Depth/2<=room.Depth/2)
		end
	end
end)
test("Every walkway is covered by a clear lane with landing pads, the causeway and the Sanctuary exit",function()
	for i=1,5 do
		local room=Layout.Get(i)
		local lanes=Layout.Lanes(i)
		local byId={}
		for _,lane in lanes do
			assert(not byId[lane.Id],"Duplicate lane "..lane.Id)
			byId[lane.Id]=lane
			assert(lane.HalfWidth>=10 and lane.Below>0 and lane.Above>=14)
			assert(math.abs(lane.AX)<=room.Width/2 and math.abs(lane.BX)<=room.Width/2)
			assert(math.abs(lane.AZ)<=room.Depth/2 and math.abs(lane.BZ)<=room.Depth/2)
		end
		for _,link in room.Links do
			local id=link.From.."_"..link.To
			local lane=assert(byId[id],"Missing lane "..id)
			assert(lane.HalfWidth>=link.Width/2+3 and lane.AY==link.AY and lane.BY==link.BY)
			assert(byId[id.."_LandingA"] and byId[id.."_LandingB"])
		end
		assert(#lanes==(#room.Links+#room.ReturnLinks)*3+4)
		assert(byId.BasinCauseway.HalfWidth>=20 and byId.SanctuaryExit.HalfWidth>=18)
	end
end)

test("Connectors have full width landings and keep inclined shoulders outside upper slabs",function()
	for index=1,5 do
		local room=Layout.Get(index)
		for _,link in room.Links do
			assert(link.Id==link.From.."_"..link.To and link.UsableWidth>20)
			for _,name in {"LandingA","LandingB"}do
				local pad=link[name]
				assert(pad.Width>=link.Width+8 and pad.AY==pad.BY)
				assert(math.sqrt((pad.BX-pad.AX)^2+(pad.BZ-pad.AZ)^2)>=20)
				local terrace=room.Platforms[if name=="LandingA" then link.From else link.To]
				local x,z=if name=="LandingA" then pad.AX else pad.BX,if name=="LandingA" then pad.AZ else pad.BZ
				for _,side in {-1,0,1}do
					local px,pz=x-link.UZ*side*pad.Width/2,z+link.UX*side*pad.Width/2
					assert(math.abs(px-terrace.X)<=terrace.Width/2 and math.abs(pz-terrace.Z)<=terrace.Depth/2,"Landing shoulder fails to overlap terrace: "..link.Id)
				end
			end
			if link.AY~=link.BY then
				local from=link.AY>link.BY
				local upper=room.Platforms[if from then link.From else link.To]
				local x,z=if from then link.AX else link.BX,if from then link.AZ else link.BZ
				for _,side in {-1,0,1}do
					local px,pz=x-link.UZ*side*link.Width/2,z+link.UX*side*link.Width/2
					assert(math.abs(px-upper.X)>upper.Width/2 or math.abs(pz-upper.Z)>upper.Depth/2,"Upper deck intersects terrace: "..link.Id)
				end
			end
		end
		for _,link in room.ReturnLinks do
			assert(link.AY==room.Bottom-4 and link.BY==0)
			assert(math.abs(link.BY-link.AY)/(link.BZ-link.AZ)<=math.tan(math.rad(15)))
		end
	end
end)
test("All fifty floors have supported isolated camps and matching encounter manifests",function()
	local totals,campCounts={20,26,29,39,40},{5,6,6,8,8}
	for id=1,50 do
		local floor=Floors.Get(id)
		local room=Layout.Get(floor.IndexInBiome,id) -- each floor's own layout variation
		local camps,counts,extras={},{},0
		for _,camp in room.Camps do
			camps["CAMP_"..camp.Id]=camp
			-- Denser floors: extra 4-member Regular camps (TowerLayout EXTRA_CAMPS) on top of the core camps.
			if string.find(camp.Id,"^EXTRA_") or string.find(camp.Id,"^BASIN_FAR_") then
				extras+=1
				assert(camp.Size==4 and not camp.Elite and not camp.Boss,camp.Id.." is a plain 4-member camp")
			end
		end
		local placements=Combat.Floors[id]
		assert(#placements==totals[floor.IndexInBiome]+4*extras and #room.Camps==campCounts[floor.IndexInBiome]+extras)
		local bosses,elites=0,0
		for _,p in placements do
			local camp=assert(camps[p.CampId])
			local terrace=room.Platforms[camp.Platform]
			assert(p.Y==terrace.Y and math.abs(p.X-terrace.X)+4<terrace.Width/2 and math.abs(p.Z-terrace.Z)+4<terrace.Depth/2)
			local s=room.Sanctuary
			assert(math.abs(p.X)>s.Width/2 or math.abs(p.Z-s.Z)>s.Depth/2)
			assert(p.LeashRadius==(camp.Boss and 95 or 60))
			counts[p.EnemyId]=(counts[p.EnemyId] or 0)+1
			local role=Mobs.Get(p.EnemyId).Role
			if role=="BOSS" then bosses+=1 elseif role=="ELITE" then elites+=1 end
		end
		assert(bosses==(floor.IndexInBiome==5 and 1 or 0))
		assert(elites==({2,3,4,5,6})[floor.IndexInBiome])
		for _,e in floor.Encounters do assert(counts[e.EnemyId]==e.Count); counts[e.EnemyId]=nil end
		assert(next(counts)==nil)
	end
end)
test("Floor sanctuary extraction rejects unarmed stale expired transitioning or unsafe cargo",function()
	for id=1,50 do
		local location={FloorId=id,RoomGeneration=7,BankArmed=true}
		local cargo={FloorId=id,RoomGeneration=7,DespawnAt=100}
		local safe={CanBankCargo=true}
		assert(Rules.CanExtractFloor(location,cargo,safe,false,50))
		assert(not Rules.CanExtractFloor(location,cargo,{},false,50))
		assert(not Rules.CanExtractFloor(location,cargo,safe,true,50))
		assert(not Rules.CanExtractFloor(location,cargo,safe,false,100))
		location.BankArmed=false; assert(not Rules.CanExtractFloor(location,cargo,safe,false,50)); location.BankArmed=true
		cargo.RoomGeneration=6; assert(not Rules.CanExtractFloor(location,cargo,safe,false,50)); cargo.RoomGeneration=7
		cargo.FloorId=id+1; assert(not Rules.CanExtractFloor(location,cargo,safe,false,50))
	end
	local hub={FloorId=0,RoomGeneration=1,BankArmed=true}
	local cargo={FloorId=0,RoomGeneration=1,DespawnTime=100}
	assert(Rules.CanBank(hub,cargo,{CanBankCargo=true},false,50))
	assert(not Rules.CanExtractFloor(hub,cargo,{CanBankCargo=true},false,50))
	local carriedCargo={FloorId=0,RoomGeneration=1,DespawnTime=math.huge}
	assert(Rules.CanBank(hub,carriedCargo,{CanBankCargo=true},false,100000))
end)
test("Kill gems scale by role and +2%/floor while gold and relic odds/value rise on every floor",function()
 local topTierIndex = { REGULAR = 2, ELITE = 3, ALPHA = 4, BOSS = 4 }
 for _,role in {"REGULAR","ELITE","ALPHA","BOSS"} do
  local previous=nil
  for floor=1,50 do
   local reward=Floors.GetKillRewards(floor,role)
   local baseGems=({REGULAR=1,ELITE=5,ALPHA=10,BOSS=50})[role]
   local tableGems=baseGems*(1+0.02*(floor-1))
   assert(reward.BaseGems==math.round(tableGems) and reward.Gems==math.round(tableGems*Floors.KillGemMultiplier) and reward.RelicChance>0 and reward.RelicChance<1)
   if previous then assert(reward.Gems>=previous.Gems) end
   if previous then
    assert(reward.Gold>previous.Gold)
    -- Drop odds rise to Floor 11; past it, Regulars and Elites taper (fewer, richer late relics), Alphas and Bosses rise.
    local tapers = floor > 11 and (role == "REGULAR" or role == "ELITE")
    assert(if tapers then reward.RelicChance<previous.RelicChance else reward.RelicChance>previous.RelicChance)
    assert(reward.GemMultiplier>previous.GemMultiplier)
    -- Relic Gold scaling restarts at each biome's first floor (the biome table carries the climb between biomes).
    if (floor-1)%Floors.FloorsPerBiome==0 then assert(reward.RelicMultiplier==1) else assert(reward.RelicMultiplier>previous.RelicMultiplier) end
   end
   local biome = RelicConfig.GetBiomeForFloor(floor)
   local expectedTop = biome and biome.DropTable[topTierIndex[role]] or "CURSED_URN"
   local expectedBottom = biome and biome.DropTable[1] or "MANA_GEODE"
   -- Each role's best relic sits at the bottom of the tier roll; a high roll is always the biome shard.
   assert(Floors.RollRelic(floor,role,0,0)==expectedTop,role.." top relic on floor "..floor)
   assert(Floors.RollRelic(floor,role,0,.99)==expectedBottom,role.." baseline shard on floor "..floor)
   -- Every role can miss now, camp Elites included; a dropRoll of 0 always drops (boss first clears).
   assert(Floors.RollRelic(floor,role,reward.RelicChance,0)==nil)
   previous=reward
  end
 end
end)
test("Relic tiers are role-exclusive: Cores from Elites, Hearts from Alphas and Biome Bosses",function()
 for floor=1,50 do
  local r,e,a,b=Floors.GetKillRewards(floor,"REGULAR"),Floors.GetKillRewards(floor,"ELITE"),Floors.GetKillRewards(floor,"ALPHA"),Floors.GetKillRewards(floor,"BOSS")
  assert(r.RelicChance<e.RelicChance and e.RelicChance<a.RelicChance,"drop chance rises Regular < Elite < Alpha")
  assert(e.CoreChance>0 and r.CoreChance==0 and a.CoreChance==0 and b.CoreChance==0,"only Elites drop Cores")
  assert(a.HeartChance>0 and b.HeartChance>a.HeartChance and r.HeartChance==0 and e.HeartChance==0,"Hearts come from Alphas and Biome Bosses")
 end
 assert(Floors.GetKillRewards(50,"BOSS").Gems==297 and Floors.GetKillRewards(50,"REGULAR").Gems==6)
 assert(Floors.GetKillRewards(50,"BOSS").BaseGems==99 and Floors.GetKillRewards(50,"REGULAR").BaseGems==2)
end)

test("Relic Gem payouts rise with depth and step up at each biome", function()
 local previous = {0, 0, 0, 0}
 for floor = 1, Floors.FloorCount do
  local _, gemMultiplier = Floors.RelicFloorMultipliers(floor)
  local biome = RelicConfig.GetBiomeForFloor(floor)
  for tier, relicId in ipairs(biome.DropTable) do
   local payout = math.round(RelicConfig.GetItem(relicId).Payout.Gems * gemMultiplier)
   assert(payout >= previous[tier], string.format("Tier %d Gems fell on Floor %d", tier, floor))
   if floor == biome.FloorRange[1] then
    assert(payout > previous[tier], string.format("Tier %d Gems must increase at the start of Floor %d's biome", tier, floor))
   end
   previous[tier] = payout
  end
 end
 local gold1, gems1 = Floors.RelicFloorMultipliers(1)
 local gold50 = Floors.RelicFloorMultipliers(50)
 assert(gold1 == 1 and gems1 == 1 and math.abs(gold50 - 1.2) < 1e-9)
 assert(Floors.RelicFloorMultipliers(6) == 1 and math.abs(Floors.RelicFloorMultipliers(30) - 1.2) < 1e-9, "Gold scaling restarts each biome")
 assert(previous[4] == 10430, "Floor 50 Tier 4 payout before streak")
 assert(select(2, Floors.RelicFloorMultipliers(0)) == 1, "hub relics are unscaled")
end)
test("Re-anchored relic Gems with the biome scale never fall from one floor to the next", function()
 local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
 Tuning.Override("GemReanchor", true)
 local previous = {0, 0, 0, 0}
 for floor = 1, Floors.FloorCount do
  local _, gemMultiplier = Floors.RelicFloorMultipliers(floor)
  local biome = RelicConfig.GetBiomeForFloor(floor)
  for tier, relicId in ipairs(biome.DropTable) do
   local spec = RelicConfig.GetItem(relicId)
   local gems = RelicConfig.PayoutOf(spec).Gems * gemMultiplier * RelicConfig.GemScale(spec)
   assert(gems > previous[tier], string.format("Tier %d Gems fell on Floor %d", tier, floor))
   previous[tier] = gems
  end
 end
 local heart = RelicConfig.GetItem(RelicConfig.Biomes[1].DropTable[4])
 assert(RelicConfig.GemScale(heart) == 3.5 and RelicConfig.GemScale(heart, 0) == 3.5 and RelicConfig.GemScale(heart, 5) == 3.5)
 assert(RelicConfig.GemScale(heart, 6) == 3.28 and RelicConfig.GemScale(heart, 45) == 1.72 and RelicConfig.GemScale(heart, 999) == 1.51,
  "a Master past the relic's biome is paid their own biome's scale")
 local throne = RelicConfig.GetItem(RelicConfig.Biomes[10].DropTable[1])
 assert(RelicConfig.GemScale(throne, 0) == 1.51, "a newcomer never raises a deep relic's scale")
 assert(RelicConfig.GemScale(RelicConfig.MANA_GEODE, 0) == 1, "base tiers are unscaled")
 Tuning.Override("ReanchorGemScale", 2)
 assert(RelicConfig.GemScale(heart) == 7, "the live multiplier scales the table")
 Tuning.Override("ReanchorGemScale", nil)
 Tuning.Override("GemReanchor", nil)
 assert(RelicConfig.GemScale(heart, 50) == 1, "off without GemReanchor")
end)
test("Relic Gold still rises on every floor for every tier, with either payout table", function()
 local Tuning = require(nodes["ReplicatedStorage.Shared.Config.EconomyTuning"])
 for _, reanchor in { false, true } do
  Tuning.Override("GemReanchor", reanchor)
  local previous = {0, 0, 0, 0}
  for floor = 1, Floors.FloorCount do
   local goldMultiplier = Floors.RelicFloorMultipliers(floor)
   local biome = RelicConfig.GetBiomeForFloor(floor)
   for tier, relicId in ipairs(biome.DropTable) do
    local gold = RelicConfig.PayoutOf(RelicConfig.GetItem(relicId)).Gold * goldMultiplier
    assert(gold > previous[tier], string.format("Tier %d Gold fell on Floor %d (reanchor %s)", tier, floor, tostring(reanchor)))
    previous[tier] = gold
   end
  end
 end
 Tuning.Override("GemReanchor", nil)
end)
test("Kills pay 3x Gold and Gems; income prices stay on the base table; Store packs follow patrol income", function()
 local Frontier=require(nodes["ReplicatedStorage.Shared.Util.FrontierIncome"])
 local Shop=require(nodes["ReplicatedStorage.Shared.Config.ShopConfig"])
 assert(Floors.KillGoldMultiplier==3 and Floors.KillGemMultiplier==3)
 for _,role in {"REGULAR","ELITE","ALPHA","BOSS"} do for _,f in {1,10,25,50} do
  local r=Floors.GetKillRewards(f,role)
  assert(math.abs(r.Gold-3*r.BaseGold)<=2,"kill Gold is 3x the table at F"..f.." "..role)
  assert(math.abs(r.Gems-3*r.BaseGems)<=1,"kill Gems are 3x the table at F"..f.." "..role)
 end end
 -- Floor 1: 30 Regulars (80 Gold) and 3 Elites (210 Gold) a minute, plus the banked relic.
 local relic=Frontier.PatrolGoldPerMinute(1)-3*(30*80+3*210)
 assert(math.abs(Frontier.GoldPerMinute(1)-(30*80+3*210+relic))<1e-6,"income minutes price kills at the base table")
 for _,f in {1,10,25,50} do
  assert(Frontier.PatrolGoldPerMinute(f)>Frontier.GoldPerMinute(f)*1.1,"patrol Gold beats the base income at F"..f)
  assert(Frontier.PatrolGemsPerMinute(f)>Frontier.PatrolGemsPerMinute(math.max(1,f-9))-1e-6)
 end
 for _,list in {Shop.Gems,Shop.Gold} do for _,offer in list do
  assert(offer.IncomeMinutes,"every Gem and Gold pack scales: "..offer.Id)
  local perMinute=if offer.Grant.Kind=="Gold" then Frontier.PatrolGoldPerMinute else Frontier.PatrolGemsPerMinute
  local last=0
  for _,f in {0,1,10,20,30,40,50} do
   local amount=Shop.GrantAmount(offer,f)
   assert(amount>=offer.Grant.Amount and amount>=last,"never below the listed Amount and never shrinks: "..offer.Id)
   assert(amount==math.max(offer.Grant.Amount,Frontier.Round(offer.IncomeMinutes*perMinute(f))))
   last=amount
  end
  assert(Shop.GrantAmount(offer,50)>offer.Grant.Amount,"a Floor 50 Master gets more than the floor amount: "..offer.Id)
 end end
 -- 1,000 Gems was about 7 minutes of Floor 1 patrol Gems before the boost; it stays 7 minutes after it.
 assert(Shop.GrantAmount(Shop.ById("gems_1000") :: any,1)==Frontier.Round(7*Frontier.PatrolGemsPerMinute(1)))
 local summon=Shop.ById("pack_summon_1") :: any
 assert(Shop.GrantAmount(summon,50)==1,"summon packs never scale")
end)
print(string.format("Tower rework tests: %d passed",passed))
