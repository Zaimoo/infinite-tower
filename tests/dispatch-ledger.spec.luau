-- tests/dispatch-ledger.spec.luau
-- docs/squad-patrol-plan PR-3: the sent squad's ledger counts what was actually credited, never rolls back on the
-- client, and ends with a final receipt.
local Ledger=require(nodes["ReplicatedStorage.Shared.Util.DispatchLedger"])
local passed,failed=0,0
local function test(name,fn)
	local ok,err=pcall(fn);if ok then passed+=1;print("PASS "..name) else failed+=1;print("FAIL "..name..": "..tostring(err)) end
end

test("A new ledger starts at zero for every kind",function()
	local l=Ledger.New(1,12,100)
	for _,kind in Ledger.KINDS do assert(l.Totals[kind]==0,kind) end
	assert(l.Revision==0 and l.Ended==nil and l.FloorId==12)
end)

test("Credits add up and bump the revision",function()
	local l=Ledger.New(1,12,0)
	assert(Ledger.Add(l,"Gold",1200) and Ledger.Add(l,"Gold",300) and Ledger.Add(l,"Gems",4) and Ledger.Add(l,"Kills",1))
	assert(l.Totals.Gold==1500 and l.Totals.Gems==4 and l.Totals.Kills==1)
	assert(l.Revision==4)
end)

test("Unknown kinds, bad amounts and nil (a grant that paid nothing) are ignored",function()
	local l=Ledger.New(1,12,0)
	assert(not Ledger.Add(l,"Diamonds",5),"unknown kind")
	assert(not Ledger.Add(l,"Gold",0),"zero")
	assert(not Ledger.Add(l,"Gold",-10),"negative")
	assert(not Ledger.Add(l,"Gold",0/0),"NaN")
	assert(not Ledger.Add(l,"Gold",math.huge),"infinite")
	assert(not Ledger.Add(l,"HeroXp",nil),"nil")
	assert(l.Totals.Gold==0 and l.Revision==0)
end)

test("A finished ledger keeps its totals and takes nothing more",function()
	local l=Ledger.New(1,12,10)
	Ledger.Add(l,"Gold",500)
	Ledger.Finish(l,"RECALL",70)
	assert(not Ledger.Add(l,"Gold",100))
	local snap=Ledger.Snapshot(l,500)
	assert(snap.Ended=="RECALL" and snap.Totals.Gold==500)
	assert(snap.Elapsed==60,"elapsed stops at the end, got "..snap.Elapsed)
	local revision=l.Revision
	Ledger.Finish(l,"WIPED",80)
	assert(l.Ended=="RECALL" and l.Revision==revision,"a second finish changes nothing")
end)

test("A snapshot is a copy: later credits don't change what was sent",function()
	local l=Ledger.New(1,12,0)
	Ledger.Add(l,"Gold",10)
	local snap=Ledger.Snapshot(l,5)
	Ledger.Add(l,"Gold",10)
	assert(snap.Totals.Gold==10)
end)

test("The client takes newer revisions and later assignments only",function()
	local l=Ledger.New(3,12,0)
	Ledger.Add(l,"Gold",10)
	local older=Ledger.Snapshot(l,1)
	Ledger.Add(l,"Gold",10)
	local newer=Ledger.Snapshot(l,2)
	assert(Ledger.Accept(nil,older),"first one")
	assert(Ledger.Accept(older,newer),"newer revision")
	assert(not Ledger.Accept(newer,older),"late update never rolls back")
	assert(not Ledger.Accept(newer,newer),"same revision")
	local next=Ledger.Snapshot(Ledger.New(4,7,3),3)
	assert(Ledger.Accept(newer,next),"a later assignment wins even at revision 0")
	assert(not Ledger.Accept(next,newer),"an earlier assignment never comes back")
	assert(not Ledger.Accept(nil,{AssignmentId=1}),"malformed")
	assert(not Ledger.Accept(nil,"nope"),"not a table")
end)

test("Per-hour rates use at least a minute of elapsed time",function()
	local l=Ledger.New(1,12,0)
	Ledger.Add(l,"Gold",1000)
	assert(Ledger.PerHour(Ledger.Snapshot(l,1),"Gold")==60000,"first second reads as one minute")
	assert(Ledger.PerHour(Ledger.Snapshot(l,1800),"Gold")==2000)
end)

test("The receipt line lists what was earned and nothing else",function()
	local l=Ledger.New(1,12,0)
	assert(Ledger.ReceiptLine(Ledger.Snapshot(l,1))=="","nothing earned")
	Ledger.Add(l,"Gold",12400);Ledger.Add(l,"Gems",1);Ledger.Add(l,"HeroXp",3200);Ledger.Add(l,"Stones",2);Ledger.Add(l,"Kills",40)
	local line=Ledger.ReceiptLine(Ledger.Snapshot(l,1))
	assert(line=="+12,400 Gold · +1 Gem · +3,200 Hero XP · +2 Stones","got "..line)
end)

print(("dispatch-ledger: %d passed, %d failed"):format(passed,failed))
if failed>0 then error("dispatch-ledger spec failed")end
