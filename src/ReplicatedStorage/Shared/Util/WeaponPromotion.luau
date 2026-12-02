--!strict
-- Atomic, non-yielding star promotion. Acquisition and rarity never change here.
local B=require(script.Parent.Parent.Config.StatBalance)
local Catalog=require(script.Parent.Parent.Config.ArtifactCatalog)
local P={}
-- Economy Step 6 (E2, Option A): a donor is any other 1★ weapon of the same rarity tier (regardless of weapon type), so
-- a 7★ takes 1 + (1+2+3+4+5+6) = 22 copies instead of the old same-star chain's 5,040. Existing 2★+ weapons keep their
-- stars but are no longer donors.
function P.IsDonorFor(target: any, donor: any): boolean
	return type(target)=="table" and type(donor)=="table" and donor~=target
		and donor.Rarity==target.Rarity and (donor.Star or 1)==1
end
function P.Promote(profile: any, targetUUID: any, donors: any): (boolean,string,number?)
	if type(profile)~="table" or type(targetUUID)~="string" or type(donors)~="table" then return false,"Invalid promotion request",nil end
	local inventory=profile.Artifacts
	local target=inventory and inventory[targetUUID]
	if not target then return false,"Weapon not found",nil end
	if not B.Integer(target.Star,1,7) or not B.Integer(target.Rarity,1,16) then return false,"Invalid weapon progression",nil end
	local rule=B.WeaponPromotionCost(target.Star,target.Rarity)
	if not rule then return false,"Maximum 7-star rank reached",target.Star end
	local count=0
	for key in pairs(donors) do
		if not B.Integer(key,1,rule.Donors) then return false,"Invalid donor list",target.Star end
		count+=1
	end
	if count~=rule.Donors then return false,string.format("Promotion requires exactly %d copies",rule.Donors),target.Star end
	local seen={}
	for i=1,rule.Donors do
		local uuid=donors[i]
		if type(uuid)~="string" or uuid==targetUUID or seen[uuid] then return false,"Invalid or duplicate donor",target.Star end
		seen[uuid]=true
		local donor=inventory[uuid]
		if not donor or not P.IsDonorFor(target,donor) then return false,"Donors must be 1-star weapons of the same rarity",target.Star end
		if donor.Locked or donor.EquippedHeroUUID then return false,"Cannot consume locked or equipped weapons",target.Star end
		for _,hero in pairs(profile.Heroes or {}) do
			if hero.EquippedArtifactUUID==uuid then return false,"Cannot consume an equipped weapon",target.Star end
		end
	end
	local currencies=profile.Currencies
	if not currencies or not B.Finite(currencies.Gold) or not B.Finite(currencies.Gems)
		or currencies.Gold<rule.Gold or currencies.Gems<rule.Gems then return false,"Not enough Gold or Gems",target.Star end
	-- All checks precede every mutation. No callbacks or yields in this commit.
	currencies.Gold-=rule.Gold;currencies.Gems-=rule.Gems
	for i=1,rule.Donors do inventory[donors[i]]=nil end
	target.Star+=1
	return true,string.format("Promoted to %d stars",target.Star),target.Star
end

-- Batch Auto-Promote (economy Step 6): how far `targetUUID` can climb on its spare 1★ same-rarity weapons and the
-- current Gold and Gems. Spares never include the target or a locked, equipped or enchanted weapon, and the weakest go
-- first. Pure: the Forge UI previews with its snapshot (Gold/Gems passed in) and the server runs the same plan.
export type AutoStep = { Star: number, Donors: { string }, Gold: number, Gems: number }
export type AutoPlan = { Steps: { AutoStep }, Star: number, Gold: number, Gems: number, Reason: string? }
function P.AutoPromotePlan(artifacts: any, heroes: any, gold: number, gems: number, targetUUID: string): AutoPlan
	local target=type(artifacts)=="table" and artifacts[targetUUID]
	local plan: AutoPlan={Steps={},Star=if target then (target.Star or 1) else 1,Gold=0,Gems=0,Reason=nil}
	if not target then plan.Reason="Weapon not found";return plan end
	local equipped={}
	for _,hero in pairs(heroes or {}) do if type(hero)=="table" and hero.EquippedArtifactUUID then equipped[hero.EquippedArtifactUUID]=true end end
	local spares={}
	for uuid,artifact in pairs(artifacts) do
		if uuid~=targetUUID and P.IsDonorFor(target,artifact) and not artifact.Locked and not artifact.EquippedHeroUUID
			and not equipped[uuid] and artifact.Enchantment==nil then
			table.insert(spares,{UUID=uuid,Power=(Catalog.CalculateEffectiveStats(1,artifact.Rarity,nil,artifact.TemplateId))})
		end
	end
	table.sort(spares,function(a,b) if a.Power~=b.Power then return a.Power<b.Power end;return a.UUID<b.UUID end)
	local star,used,goldLeft,gemsLeft=plan.Star,0,if B.Finite(gold) then gold else 0,if B.Finite(gems) then gems else 0
	while true do
		local rule=B.WeaponPromotionCost(star,target.Rarity)
		if not rule then plan.Reason=if #plan.Steps==0 then "Maximum 7-star rank reached" else nil;break end
		if #spares-used<rule.Donors then
			local missing=rule.Donors-(#spares-used)
			plan.Reason=string.format("%d more spare 1-star %s of this rarity for %d stars",missing,if missing==1 then "weapon" else "weapons",star+1)
			break
		end
		if goldLeft<rule.Gold or gemsLeft<rule.Gems then
			plan.Reason=string.format("Not enough %s for %d stars",if goldLeft<rule.Gold then "Gold" else "Gems",star+1)
			break
		end
		local donors={}
		for i=1,rule.Donors do donors[i]=spares[used+i].UUID end
		used+=rule.Donors;goldLeft-=rule.Gold;gemsLeft-=rule.Gems
		plan.Gold+=rule.Gold;plan.Gems+=rule.Gems;star+=1
		table.insert(plan.Steps,{Star=star,Donors=donors,Gold=rule.Gold,Gems=rule.Gems})
	end
	plan.Star=star
	return plan
end

-- Runs the plan through Promote, one star at a time (each step is atomic and re-validated). Non-yielding.
function P.AutoPromote(profile: any, targetUUID: any): (boolean,string,number?,number)
	if type(profile)~="table" or type(targetUUID)~="string" or type(profile.Artifacts)~="table" or type(profile.Currencies)~="table" then
		return false,"Invalid promotion request",nil,0
	end
	local plan=P.AutoPromotePlan(profile.Artifacts,profile.Heroes,profile.Currencies.Gold,profile.Currencies.Gems,targetUUID)
	if #plan.Steps==0 then return false,plan.Reason or "Nothing to promote",nil,0 end
	local done,star=0,nil
	for _,step in plan.Steps do
		local ok,message,newStar=P.Promote(profile,targetUUID,step.Donors)
		if not ok then
			if done==0 then return false,message,newStar,0 end
			break
		end
		done+=1;star=newStar
	end
	return true,string.format("Auto-promoted to %d stars (%d %s)",star or 0,done,if done==1 then "step" else "steps"),star,done
end
return P
