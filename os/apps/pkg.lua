local ui,theme=mosaic.ui,mosaic.theme
local fsx,update=mosaic.lib("fsx"),mosaic.lib("update")
local f=ui.form()
local installed=fsx.readJSON("/os/var/installed.json",{})
local plan,list,status,url
-- `want` = pacotes a acrescentar, { [id]=true }; nil so' atualiza o que ja esta aqui.
local function verificar(want)
    plan=nil
    list:setItems({})
    local ok,result=pcall(update.prepare,url.text,want,function(i,n,path)
        status.text=string.format(" %d/%d %s",i,n,path)
        f:draw()
    end)
    if ok then
        plan=result
        list:setItems(plan.files)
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
local function programas()
    local packs,items=update.packs(),{}
    for i,p in ipairs(packs) do
        p.on=fs.exists("/"..p.files[1])
        items[i]={text=(p.on and "[x] " or "[ ] ")..p.name}
    end
    local p=packs[ui.menu(items,2,3,22)]
    if not p then return end
    if not p.on then
        verificar({[p.id]=true})
        if plan then aplicar() end
    elseif ui.confirm("Tirar "..p.name.." deste computador? Da para por de volta por aqui.","Programas") then
        local ok,err=pcall(update.removePack,p.id)
        if not ok then ui.msgbox(tostring(err),"Programas") end
        status.text=" "..math.floor(fs.getFreeSpace("/")/1024).." KB livres."
        mosaic.emit("apps_changed")
    end
    f.dirty=true
end
f:add(ui.label{x=2,y=1,w=-2,text="Instalado: "..mosaic.version.version})
f:add(ui.label{x=2,y=2,w=-2,text="Repositorio (GitHub):"})
url=f:add(ui.textbox{x=2,y=3,w=-3,text=installed.base or mosaic.version.repo})
local bar=ui.row(f,{bottom=0,items={
    {text="&Verificar",onClick=function() verificar() end},
    {text="&Atualizar",onClick=aplicar},
    {text="&Programas",alt=true,onClick=programas},
}})
status=f:add(ui.label{x=1,above=bar,w="fill",text=" Verifique para comecar.",bg=theme.taskbarBg,fg=theme.taskbarFg})
list=f:add(ui.list{x=1,y=5,w="fill",fillTo=status,render=function(it) return it.target end})
f:run()
