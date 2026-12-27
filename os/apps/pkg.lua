local ui=mosaic.ui
local fsx,update=mosaic.lib("fsx"),mosaic.lib("update")
local f=ui.form()
local installed=fsx.readJSON("/os/var/installed.json",{})
local plan,list,status,url
local function verificar()
    plan=nil
    list:setItems({})
    local ok,result=pcall(update.prepare,url.text,nil,function(i,n,path)
        status.text=string.format(" %d/%d %s",i,n,path)
        f:draw()
    end)
    if ok then
        plan=result
        list:setItems(plan.files)
        list.empty="Nada para atualizar."
        status.text=#plan.files==0 and " Tudo em dia." or " "..#plan.files.." arquivos mudaram."
    else
        status.text=" Nao deu para verificar."
        ui.msgbox(tostring(result),"Verificar")
    end
    f.dirty=true
end
local function aplicar()
    if not plan then ui.msgbox("Verifique os arquivos primeiro.","Atualizador") return end
    if url.text~=plan.base then plan=nil;ui.msgbox("Repositorio mudou. Verifique novamente.","Atualizador") return end
    if #plan.files==0 then ui.msgbox("Nada mudou.","Atualizador") return end
    if not ui.confirm("Aplicar "..#plan.files.." arquivos com backup?","Atualizador") then return end
    local busy=ui.busy("Atualizando","")
    local called,ok,err=pcall(update.apply,plan,function(i,n,path) busy.set(i/n,path) end)
    busy.close()
    plan=nil
    if not called or not ok then
        ui.msgbox(tostring(called and err or ok),"Atualizacao nao concluida")
        status.text=" Falhou. Verifique de novo."
    else
        status.text=" Pronto. Reinicie para aplicar."
        mosaic.emit("apps_changed")
        if ui.confirm("Reiniciar agora?","Atualizado") then mosaic.reboot() end
    end
    f.dirty=true
end
f:add(ui.label{x=2,y=1,w=-2,text="Instalado: "..mosaic.version.version})
f:add(ui.label{x=2,y=2,w=-2,text="Repositorio (GitHub):"})
url=f:add(ui.textbox{x=2,y=3,w=-3,text=installed.base or mosaic.version.repo})
local bar=ui.row(f,{bottom=0,items={
    {text="&Verificar",onClick=verificar},
    {text="&Atualizar",onClick=aplicar},
    {text="&Programas",alt=true,onClick=function()
        local registry=mosaic.require("apps.registry")
        registry.open(registry.byId("install"))
    end},
}})
status=f:add(ui.status { above=bar, text=" Verifique para comecar." })
list=f:add(ui.list{x=1,y=5,w="fill",fillTo=status,
    empty="Verificar compara este computador com o repositorio. Seus programas nao sao tocados.",render=function(it) return it.target end})
f:run()
