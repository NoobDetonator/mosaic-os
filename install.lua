-- Standalone installer. Bootstraps from the same trusted source as wget run.
--   install.lua              installs or updates the system
--   install.lua http://...   downloads from another source
local base=(...) or "https://raw.githubusercontent.com/NoobDetonator/mosaic-os/master"
print("Mosaic OS - installer")
if not http then printError("The http API is disabled on this server.") return end
local response,err=http.get(base.."/os/lib/update.lua",nil,true)
if not response then printError(tostring(err)) return end
local ok,code=pcall(response.readAll)
pcall(response.close)
if not ok then printError(tostring(code)) return end
local fn,syntax=load(code,"=mosaic-installer","t",_G)
if not fn then printError(tostring(syntax)) return end
local success,result=pcall(function()
    local update=fn()
    update.recover()
    local plan=update.prepare(base,function(i,n,path) print(string.format("[%d/%d] %s",i,n,path)) end)
    local applied,why=update.apply(plan)
    if not applied then error(why,0) end
    return #plan.files
end)
if not success then printError("Not finished: "..tostring(result)) return end
print("Done: "..result.." files updated. Type reboot to restart.")
