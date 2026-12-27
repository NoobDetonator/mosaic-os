-- Real cases that broke once. Needs no network and no real peripheral.
package.path="/os/?.lua;"..package.path
local results={}
local function check(value,msg) assert(value,msg);results[#results+1]=msg end
local function put(p,s) fs.makeDir(fs.getDir(p));local h=assert(fs.open(p,"w"));h.write(s);h.close() end
local function read(p) local h=fs.open(p,"r");if not h then return nil end;local s=h.readAll();h.close();return s end
local update=require("lib.update")
check(update.sha1("")=="da39a3ee5e6b4b0d3255bfef95601890afd80709","sha1 empty")
check(update.sha1("abc")=="a9993e364706816aba3e25717850c26c9cd0d89d","sha1 abc")
check(update.sha1(string.rep("a",1000))=="291e9a6c66994949b57ba5e650361e98fc36b1ba","sha1 multi-block")
local oldFetch=update.fetch
local manifest={version="test",files={{path="os/regression.txt",size=3,sha1=update.sha1("new")}}}
update.fetch=function(_,p) return p=="manifest.json" and textutils.serialiseJSON(manifest) or "new" end
put("/os/regression.txt","old")
local plan=update.prepare("https://example.invalid")
manifest.files[1].sha1=string.rep("0",40)
check(not pcall(update.prepare,"https://example.invalid"),"a wrong hash aborts the check")
manifest.files[1].path="os/../home/wrong"
check(not pcall(update.prepare,"https://example.invalid"),"path traversal refused")
update.fetch=oldFetch
local oldFree=fs.getFreeSpace
fs.getFreeSpace=function() return 0 end
check(not update.apply(plan),"no space refuses before writing")
check(read("/os/regression.txt")=="old","the refusal preserves the file")
fs.getFreeSpace=oldFree
local oldMove=fs.move
local failed=false
fs.move=function(a,b)
    if a=="/.mosaic-update/new/1" and not failed then failed=true;error("injected failure") end
    return oldMove(a,b)
end
local applied,why=update.apply(plan)
fs.move=oldMove
check(not applied and read("/os/regression.txt")=="old","a failed commit restores the original")
check(not fs.exists("/.mosaic-update"),"rollback clears the journal: "..tostring(why))
check(update.apply(plan),"a valid commit finishes")
check(read("/os/regression.txt")=="new","commit writes the verified content")
check(textutils.unserialiseJSON(read("/os/var/installed.json")).version=="test","version written after commit")
-- Simulates a crash after moving the original but before moving the new file.
put("/.mosaic-update/plan.json",textutils.serialiseJSON({files={{target="/os/regression.txt",existed=true}}}))
fs.makeDir("/.mosaic-update/old")
fs.move("/os/regression.txt","/.mosaic-update/old/1")
update.recover()
check(read("/os/regression.txt")=="new","crash recovery restores the backup")
-- The same, when it is the computer that went off: startup.lua undoes it and boots.
put("/.mosaic-update/plan.json",textutils.serialiseJSON({files={{target="/os/regression.txt",existed=true}}}))
fs.makeDir("/.mosaic-update/old")
fs.move("/os/regression.txt","/.mosaic-update/old/1")
local booted
local bootEnv=setmetatable({shell={run=function(path) booted=path return true end}},{__index=_G})
load(read("/startup.lua"),"=startup","t",bootEnv)()
check(booted=="/os/boot.lua" and read("/os/regression.txt")=="new" and not fs.exists("/.mosaic-update"),"startup recovers an interrupted update and boots")
fs.delete("/os/regression.txt")

-- Updating the system never touches what the person installed or saved.
manifest={version="test",files={{path="os/reg-base.txt",size=3,sha1=update.sha1("new")}}}
local downloads=0
update.fetch=function(_,p)
    if p=="manifest.json" then return textutils.serialiseJSON(manifest) end
    downloads=downloads+1
    return "new"
end
local mine={["/apps/reg-mine.lua"]="print(1)",["/apps/reg-folder/data.txt"]="42",["/apps/links.json"]="{\"reg-mine\":\"https://x.test/a.lua\"}",["/home/reg-note.txt"]="hi"}
for path,data in pairs(mine) do put(path,data) end
check(update.apply(update.prepare("https://example.invalid")),"the system update finishes")
for path,data in pairs(mine) do check(read(path)==data,"updating the OS preserves "..path);fs.delete(path) end
downloads=0
check(#update.prepare("https://example.invalid").files==0 and downloads==0,"what is already the same is not downloaded")
fs.delete("/os/reg-base.txt")
update.fetch=oldFetch

local root=term.current()
local wm=require("kernel.wm")
local proc=require("kernel.proc")
local ui=require("kernel.ui")
proc.api.ui=ui;proc.parentShell=shell;wm.init(root);proc.init()
local p=proc.spawn{title="ghost",x=3,y=3,w=20,h=5,fn=function() while true do os.pullEvent() end end}
p.monitor={name="fake",p=window.create(root,1,1,20,5,false)}
check(wm.hitTest(proc.list(),4,4).p~=p,"a monitor does not capture desktop clicks")
check(wm.topAt(proc.list(),4,4)~=p,"a monitor does not hide the desktop cursor")
proc.kill(p)
check(p.monitor==nil,"closing clears the monitor")
local mini=window.create(root,1,1,51,19,false)
wm.init(mini);mini.reposition(1,1,26,10);wm.resize()
check(wm.tiny,"resize recalculates compact mode")
wm.init(root)
local failing=proc.spawn{title="error",hidden=true,fn=function() os.pullEvent();error("app failure") end}
local oldOpen=fs.open
fs.open=function(path,mode) if path:find("/log/",1,true) then error("disk full") end;return oldOpen(path,mode) end
local safe=pcall(proc.resume,failing,"test")
fs.open=oldOpen
check(safe and failing.dead,"a log failure does not escape the scheduler")

-- wget in the Terminal: the ROM one downloads, and Mosaic offers to put it in the Programs menu.
local realHttp,realCheck,oldStartup=http.get,http.checkURL,read("/startup.lua")
local site={}
http.checkURL=function() return true end
http.get=function(url) local s=site[url];if not s then return nil,"Not Found" end
    return {readAll=function() return s end,close=function() end,getResponseCode=function() return 200 end,getResponseHeaders=function() return {} end} end
for _,c in ipairs({"wget","pastebin"}) do shell.setAlias(c,"/os/kernel/get.lua") end
local function terminal(cmd,answers)
    local t=proc.runCommand(cmd,{title="wget"})
    for _,a in ipairs(answers) do
        for ch in a:gmatch(".") do os.queueEvent("char",ch) end
        os.queueEvent("key",keys.enter,false)
    end
    os.queueEvent("end")
    for _=1,200 do if t.dead then break end;proc.step() end
    check(t.dead,"the command finished: "..cmd)
end
local programs=require("lib.programs")
fs.makeDir("/home/programs")
site["https://x.test/regwget.lua"]="print('hi')"
terminal("wget https://x.test/regwget.lua",{"n"})
check(fs.exists("/regwget.lua") and not programs.find("regwget"),"answering no leaves the file where wget put it")
fs.delete("/regwget.lua")
terminal("wget https://x.test/regwget.lua",{""})
local got=programs.find("regwget")
check(got and not fs.exists("/regwget.lua"),"wget goes to Programs and leaves the root")
check(programs.linkOf(got)=="https://x.test/regwget.lua","wget remembers the link for updates")
programs.remove("regwget")
local registry=require("apps.registry")
site["https://x.test/regpump.lua"]="-- @startup yes\nprint('hi')"
terminal("wget https://x.test/regpump.lua",{"","n"})
check(programs.find("regpump") and not registry.startsUp({id="user:regpump"}),"refusing @startup in the Terminal is respected")
programs.remove("regpump")
terminal("wget https://x.test/regpump.lua",{"","y"})
check(registry.startsUp({id="user:regpump"}),"accepting @startup in the Terminal puts it in the list")
programs.remove("regpump");registry.setStartup({id="user:regpump"},false)
put("/startup.lua","shell.run('/os/boot.lua')")
site["https://x.test/setup.lua"]="local h=fs.open('/startup.lua','w') h.write('print(9)') h.close() fs.makeDir('/reggame') h=fs.open('/reggame/open.lua','w') h.write('print(1)') h.close()"
terminal("wget run https://x.test/setup.lua",{"y","reggame/open.lua"})
check(read("/startup.lua")=="shell.run('/os/boot.lua')","an outside installer does not keep the Mosaic boot")
check(programs.find("setup-startup"),"its startup becomes a program instead of vanishing")
check(fs.exists("/reggame/open.lua") and fs.exists("/home/programs/open.lnk"),"several files stay in place and get a shortcut")
programs.remove("setup-startup");fs.delete("/reggame");fs.delete("/home/programs/open.lnk")
if oldStartup then put("/startup.lua",oldStartup) else fs.delete("/startup.lua") end
http.get,http.checkURL=realHttp,realCheck

local realForm,realMenu,realPrompt=ui.form,ui.menu,ui.prompt
local form,prompt
ui.form=function(opts) local f=realForm(opts);f.run=function() end;form=f;return f end
settings.define("mosaic.clock",{type="string",default="real"})
ui.menu=function() return 1 end
ui.prompt=function(label) prompt=label;return nil end
os.run(setmetatable({},{__index=_G}),"/os/apps/settings.lua")
local expected
for _,name in ipairs(settings.getNames()) do if name:match("^mosaic%.") then expected=name;break end end
for _,w in ipairs(form.widgets) do if w.text=="&See all" then w.onClick();break end end
check(prompt==expected..":","the filtered setting edits the right key")
form:layout(51,17)
for _,w in ipairs(form.widgets) do if w.tab=="network" and w.onChange then check(w.x+w.w-1<=51,"the network field fits the window") end end
ui.menu,ui.prompt=realMenu,realPrompt
os.run(setmetatable({},{__index=_G}),"/os/apps/help.lua")
form:layout(51,17)
for _,w in ipairs(form.widgets) do
    if w.items and #w.items>0 and w.onActivate then w.onActivate(w,w.items[1]);check(w.visible==false,"a guide hides the Help index");break end
end
ui.form=realForm
term.redirect(root);root.clear();root.setCursorPos(1,1)
print("Regression self-check: "..#results.." ok, 0 failures")
put("/regression-result.txt","Regression self-check: "..#results.." ok, 0 failures")
os.shutdown()
