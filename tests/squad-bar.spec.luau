-- tests/squad-bar.spec.luau
-- docs/squad-patrol-plan PR-7: the sent squad's bar shows where the squad is and what it has earned, the hybrid
-- relic chip says when relics drop, and recall asks first.
local Rules=require(nodes["ReplicatedStorage.Shared.Util.SquadBarRules"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end
local function eq(a,b,what) if a~=b then error(("%s: expected %s, got %s"):format(what,tostring(b),tostring(a)),2) end end

test("Numbers and durations read short",function()
	eq(Rules.Short(0),"0","zero");eq(Rules.Short(999),"999","hundreds");eq(Rules.Short(1234),"1.2K","thousands")
	eq(Rules.Short(412650),"412.6K","rounds down, never up");eq(Rules.Short(1204000),"1.20M","millions");eq(Rules.Short(3.4e9),"3.40B","billions")
	eq(Rules.Duration(45),"45s","seconds");eq(Rules.Duration(192),"3m 12s","minutes");eq(Rules.Duration(4320),"1h 12m","hours")
end)

test("The headline says where the squad is and whether the Master is with it",function()
	eq(Rules.Headline(12,0,false),"F12 · PATROLLING","away")
	eq(Rules.Headline(12,12,false),"F12 · YOU'RE HERE","present")
	eq(Rules.Headline(12,3,true),"VIEWING F12","viewing")
end)

test("The relic chip: off while away, on while present, then the satchel",function()
	local off=Rules.RelicChip(12,0,0,4)
	eq(off.Text,"RELICS OFF","away");eq(off.Tone,"Slate","away tone")
	assert(off.Tooltip:find("Floor 12"),"the tooltip names the floor")
	local on=Rules.RelicChip(12,12,0,4)
	eq(on.Text,"RELICS ON","present");eq(on.Tone,"Gold","present tone")
	eq(Rules.RelicChip(12,12,2,4).Text,"SATCHEL 2/4","carrying")
	local full=Rules.RelicChip(12,12,4,4)
	eq(full.Text,"SATCHEL FULL · BANK AT SANCTUARY","full");eq(full.Tone,"Warn","full tone")
	eq(Rules.RelicChip(12,7,1,4).Text,"SATCHEL 1/4","a relic from another floor still needs banking")
end)

test("Only the live ledger for this assignment shows",function()
	local live={AssignmentId=2,FloorId=12,Elapsed=30,Totals={Gold=10}}
	assert(Rules.LiveLedger(live,12)==live,"matching floor")
	assert(Rules.LiveLedger(live,7)==nil,"another floor")
	assert(Rules.LiveLedger({AssignmentId=1,FloorId=12,Elapsed=30,Totals={},Ended="RECALL"},12)==nil,"an ended ledger")
	assert(Rules.LiveLedger(nil,12)==nil and Rules.LiveLedger(live,nil)==nil,"nothing to show")
end)

test("Elapsed time ticks on the client between updates, and stops once ended",function()
	eq(Rules.Elapsed({Elapsed=60},100,105),65,"ticks")
	eq(Rules.Elapsed({Elapsed=60,Ended="RECALL"},100,500),60,"ended")
	eq(Rules.Elapsed({Elapsed=60},nil,500),60,"no receive time")
	eq(Rules.Elapsed({Elapsed=60},100,90),60,"never goes back")
end)

test("Per-hour rates wait two minutes",function()
	local totals={Gold=1000,Gems=10}
	assert(Rules.PerHour(totals,"Gold",119)==nil,"too early")
	eq(Rules.PerHour(totals,"Gold",1800),2000,"half an hour")
	assert(Rules.GoldRate(totals,60)==nil,"no rate chip yet")
	eq(Rules.GoldRate(totals,1800),"+2.0K/h","rate chip")
	assert(Rules.GoldRate({Gold=0},1800)==nil,"nothing earned, no chip")
end)

test("The ledger rows: Gold, Gems and Hero XP always, Stones and Pass XP once earned",function()
	local rows=Rules.Rows({Gold=412650,Gems=0,HeroXp=86100,Stones=0,PassXp=0},60)
	eq(#rows,3,"three rows")
	eq(rows[1].Label,"Gold","first row");eq(rows[1].Total,"412.6K","gold total");eq(rows[1].PerHour,"Calculating…","before two minutes")
	rows=Rules.Rows({Gold=3600,Gems=36,HeroXp=0,Stones=7,PassXp=120},3600)
	eq(#rows,5,"stones and pass XP appear")
	eq(rows[4].Label,"Promotion Stones","stones row");eq(rows[1].PerHour,"3.6K","gold per hour")
	eq(Rules.CountsLine({Kills=1880}),"Kills 1,880","kills only")
	eq(Rules.CountsLine({Kills=1880,Bosses=14,Relics=4}),"Kills 1,880 · Bosses 14 · Relics banked 4","all counts")
end)

test("Recall asks first and says what it ends",function()
	local ask=Rules.RecallConfirm(12,{Gold=412650})
	eq(ask.Title,"Recall squad?","title")
	eq(ask.Body,"Ends the Floor 12 assignment · +412.6K Gold so far","body with gold")
	eq(Rules.RecallConfirm(12,nil).Body,"Ends the Floor 12 assignment","body without a ledger")
end)

test("While you were away: ten minutes hidden opens the sheet once, with what changed",function()
	assert(not Rules.ShouldAutoExpand(nil,1000),"never hidden")
	assert(not Rules.ShouldAutoExpand(500,1099),"under ten minutes")
	assert(Rules.ShouldAutoExpand(400,1000),"ten minutes")
	eq(Rules.AwayLine({Gold=1000,Gems=5,HeroXp=0},{Gold=13400,Gems=45,HeroXp=3200}),"+12.4K Gold · +40 Gems · +3.2K Hero XP","the difference")
	eq(Rules.AwayLine(nil,{Gold=500}),"+500 Gold","no earlier totals")
	eq(Rules.AwayLine({Gold=500},{Gold=500}),"","nothing new")
end)

test("The Floor Selector offers JOIN SQUAD on the squad's floor",function()
	eq(Rules.TravelLabel(12,12,0),"JOIN SQUAD · F12","from the hub")
	eq(Rules.TravelLabel(12,12,7),"JOIN SQUAD · F12","from another floor")
	assert(Rules.TravelLabel(12,12,12)==nil,"already there")
	assert(Rules.TravelLabel(11,12,0)==nil,"another floor")
	assert(Rules.TravelLabel(12,nil,0)==nil,"no squad sent")
end)

print(("squad-bar: %d passed, %d failed"):format(passed,failed))
if failed>0 then error("squad-bar spec failed")end
