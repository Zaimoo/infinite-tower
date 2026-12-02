-- tests/weapon-auto-promote.spec.luau
-- Economy Step 6 (E2, docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md §9): promotion donors are 1★ weapons of the same
-- rarity (Option A, 22 copies to 7★), and Batch Auto-Promote climbs as far as spare 1★ weapons, Gold and Gems allow,
-- never touching the target or a locked, equipped or enchanted weapon.
local P=require(nodes["ReplicatedStorage.Shared.Util.WeaponPromotion"])
local B=require(nodes["ReplicatedStorage.Shared.Config.StatBalance"])
local Catalog=require(nodes["ReplicatedStorage.Shared.Config.ArtifactCatalog"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function profile(spares,gold,gems)
	local p={Currencies={Gold=gold,Gems=gems},Heroes={},Artifacts={target={UUID="target",TemplateId="art_astral_executioner",Type="SWORD_SHIELD",Rarity=7,Star=1}}}
	for i=1,spares do
		local id=string.format("s%02d",i)
		p.Artifacts[id]={UUID=id,TemplateId="art_astral_executioner",Type=if i%2==0 then "BOW" else "AXE",Rarity=7,Star=1}
	end
	return p
end
local function costTo(rarity,from,to)
	local gold,gems,donors=0,0,0
	for s=from,to-1 do local r=B.WeaponPromotionCost(s,rarity);gold+=r.Gold;gems+=r.Gems;donors+=r.Donors end
	return gold,gems,donors
end

test("22 copies make a 7-star: the target plus 21 spare 1-star weapons",function()
	local gold,gems,donors=costTo(7,1,7)
	assert(donors==21,"1+2+3+4+5+6 donors")
	local p=profile(21,gold+5,gems)
	local ok,message,star,steps=P.AutoPromote(p,"target")
	assert(ok and star==7 and steps==6,message)
	assert(p.Artifacts.target.Star==7 and p.Artifacts.target.Rarity==7)
	assert(p.Currencies.Gold==5 and p.Currencies.Gems==0,"charged exactly once per star")
	local left=0;for _ in p.Artifacts do left+=1 end
	assert(left==1,"every spare consumed")
end)

test("Protected, mismatched and 2-star weapons are never consumed",function()
	local p=profile(1,1e9,1e6)
	local a=p.Artifacts
	a.locked={UUID="locked",TemplateId="art_astral_executioner",Rarity=7,Star=1,Locked=true}
	a.worn={UUID="worn",TemplateId="art_astral_executioner",Rarity=7,Star=1,EquippedHeroUUID="h"}
	a.held={UUID="held",TemplateId="art_astral_executioner",Rarity=7,Star=1}
	p.Heroes.h2={EquippedArtifactUUID="held"}
	a.enchanted={UUID="enchanted",TemplateId="art_astral_executioner",Rarity=7,Star=1,Enchantment={Id="KEEN",Grade=1}}
	a.lower={UUID="lower",TemplateId="art_astral_executioner",Rarity=6,Star=1}
	a.twostar={UUID="twostar",TemplateId="art_astral_executioner",Rarity=7,Star=2}
	local plan=P.AutoPromotePlan(a,p.Heroes,p.Currencies.Gold,p.Currencies.Gems,"target")
	assert(#plan.Steps==1 and plan.Star==2 and plan.Steps[1].Donors[1]=="s01","only the one free spare")
	assert(plan.Reason and string.find(plan.Reason,"2 more spare"),tostring(plan.Reason))
	local ok=P.AutoPromote(p,"target")
	assert(ok and a.target.Star==2 and a.s01==nil)
	for _,id in {"locked","worn","held","enchanted","lower","twostar"} do assert(a[id]~=nil,id.." kept") end
end)

test("It stops where the Gold runs out and says so",function()
	local gold=costTo(7,1,3)
	local p=profile(21,gold,1e6)
	local plan=P.AutoPromotePlan(p.Artifacts,p.Heroes,p.Currencies.Gold,p.Currencies.Gems,"target")
	assert(plan.Star==3 and plan.Gold==gold and string.find(plan.Reason or "","Gold"),tostring(plan.Reason))
	local ok,_,star=P.AutoPromote(p,"target")
	assert(ok and star==3 and p.Currencies.Gold==0)
end)

test("Nothing to do: no spares, max stars or a missing target change nothing",function()
	local p=profile(0,1e9,1e6)
	local ok,message=P.AutoPromote(p,"target")
	assert(not ok and p.Artifacts.target.Star==1 and p.Currencies.Gold==1e9,message)
	p.Artifacts.target.Star=7
	assert(P.AutoPromotePlan(p.Artifacts,p.Heroes,1e9,1e6,"target").Reason=="Maximum 7-star rank reached")
	assert(not P.AutoPromote(p,"missing"))
	assert(not P.AutoPromote(nil,"target"))
end)

test("The weakest spares go first",function()
	local std,enh=Catalog.GetTierPair(5,"BOW")
	assert(std and enh and std.RarityTier==enh.RarityTier)
	local weak,strong=std,enh
	if Catalog.CalculateEffectiveStats(1,std.RarityTier,nil,std.TemplateId)>Catalog.CalculateEffectiveStats(1,enh.RarityTier,nil,enh.TemplateId) then weak,strong=enh,std end
	local a={target={UUID="target",TemplateId=strong.TemplateId,Rarity=strong.RarityTier,Star=1},
		a={UUID="a",TemplateId=strong.TemplateId,Rarity=strong.RarityTier,Star=1},
		b={UUID="b",TemplateId=weak.TemplateId,Rarity=weak.RarityTier,Star=1}}
	local plan=P.AutoPromotePlan(a,{},1e9,1e6,"target")
	assert(plan.Steps[1].Donors[1]=="b","consumes the weaker variant first")
end)

assert(failed==0,failed.." weapon auto-promote test(s) failed")
print(passed.." weapon auto-promote tests passed")
