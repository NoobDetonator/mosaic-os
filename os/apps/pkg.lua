local ui=mosaic.ui
local fsx,update=mosaic.lib("fsx"),mosaic.lib("update")
local f=ui.form()
local installed=fsx.readJSON("/os/var/installed.json",{})
local plan,list,status,url
local function doCheck()
    plan=nil
    list:setItems({})
    local ok,result=pcall(update.prepare,url.text,function(i,n,path)
        status.text=string.format(" %d/%d %s",i,n,path)
        f:draw()
    end)
    if ok then
        plan=result
        list:setItems(plan.files)
        list.empty="Nothing to update."
        status.text=#plan.files==0 and " Everything is up to date." or " "..#plan.files.." files changed."
    else
        status.text=" Could not check."
        ui.msgbox(tostring(result),"Check")
    end
    f.dirty=true
end
local function doApply()
    if not plan then ui.msgbox("Check the files first.","Updater") return end
    if url.text~=plan.base then plan=nil;ui.msgbox("The repository changed. Check again.","Updater") return end
    if #plan.files==0 then ui.msgbox("Nothing changed.","Updater") return end
    if not ui.confirm("Apply "..#plan.files.." files, with a backup?","Updater") then return end
    local busy=ui.busy("Updating","")
    local called,ok,err=pcall(update.apply,plan,function(i,n,path) busy.set(i/n,path) end)
    busy.close()
    plan=nil
    if not called or not ok then
        ui.msgbox(tostring(called and err or ok),"Update not finished")
        status.text=" Failed. Check again."
    else
        status.text=" Done. Restart to apply."
        mosaic.emit("apps_changed")
        if ui.confirm("Restart now?","Updated") then mosaic.reboot() end
    end
    f.dirty=true
end
f:add(ui.label{x=2,y=1,w=-2,text="Installed: "..mosaic.version.version})
f:add(ui.label{x=2,y=2,w=-2,text="Repository (GitHub):"})
url=f:add(ui.textbox{x=2,y=3,w=-3,text=installed.base or mosaic.version.repo})
local bar=ui.row(f,{bottom=0,items={
    {text="&Check",onClick=doCheck},
    {text="&Update",onClick=doApply},
    {text="&Programs",alt=true,onClick=function()
        local registry=mosaic.require("apps.registry")
        registry.open(registry.byId("install"))
    end},
}})
status=f:add(ui.status { above=bar, text=" Check to begin." })
list=f:add(ui.list{x=1,y=5,w="fill",fillTo=status,
    empty="Check compares this computer with the repository. Your programs are not touched.",render=function(it) return it.target end})
f:run()
