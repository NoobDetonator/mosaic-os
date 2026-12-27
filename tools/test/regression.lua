-- Casos reais encontrados na auditoria. Nao depende de rede nem de periferico real.
package.path="/os/?.lua;"..package.path
local results={}
local function check(value,msg) assert(value,msg);results[#results+1]=msg end
local function put(p,s) fs.makeDir(fs.getDir(p));local h=assert(fs.open(p,"w"));h.write(s);h.close() end
local function read(p) local h=fs.open(p,"r");if not h then return nil end;local s=h.readAll();h.close();return s end
local update=require("lib.update")
check(update.sha1("")=="da39a3ee5e6b4b0d3255bfef95601890afd80709","sha1 vazio")
check(update.sha1("abc")=="a9993e364706816aba3e25717850c26c9cd0d89d","sha1 abc")
check(update.sha1(string.rep("a",1000))=="291e9a6c66994949b57ba5e650361e98fc36b1ba","sha1 multibloco")
local oldFetch=update.fetch
local manifest={version="test",files={{path="os/regression.txt",size=3,sha1=update.sha1("new")},
    {path="os/extra-regression.txt",optional=true,sha1=update.sha1("new")}}}
update.fetch=function(_,p) return p=="manifest.json" and textutils.serialiseJSON(manifest) or "new" end
put("/os/regression.txt","old")
local plan=update.prepare("https://example.invalid",false)
check(#plan.files==1,"extras ausentes nao sao instalados")
manifest.files[1].sha1=string.rep("0",40)
check(not pcall(update.prepare,"https://example.invalid",false),"hash errado aborta verificacao")
manifest.files[1].path="os/../home/wrong"
check(not pcall(update.prepare,"https://example.invalid",false),"path traversal recusado")
update.fetch=oldFetch
local oldFree=fs.getFreeSpace
fs.getFreeSpace=function() return 0 end
check(not update.apply(plan),"falta de espaco recusa antes de gravar")
check(read("/os/regression.txt")=="old","recusa preserva arquivo")
fs.getFreeSpace=oldFree
local oldMove=fs.move
local failed=false
fs.move=function(a,b)
    if a=="/.mosaic-update/new/1" and not failed then failed=true;error("falha injetada") end
    return oldMove(a,b)
end
local applied=update.apply(plan)
fs.move=oldMove
check(not applied and read("/os/regression.txt")=="old","falha no commit restaura original")
check(not fs.exists("/.mosaic-update"),"rollback limpa journal")
check(update.apply(plan),"commit valido conclui")
check(read("/os/regression.txt")=="new","commit grava conteudo verificado")
check(textutils.unserialiseJSON(read("/os/var/installed.json")).version=="test","versao gravada apos commit")
-- Simula queda apos mover original mas antes de mover arquivo novo.
put("/.mosaic-update/plan.json",textutils.serialiseJSON({files={{target="/os/regression.txt",existed=true}}}))
fs.makeDir("/.mosaic-update/old")
fs.move("/os/regression.txt","/.mosaic-update/old/1")
update.recover()
check(read("/os/regression.txt")=="new","recuperacao de queda restaura backup")
fs.delete("/os/regression.txt")

-- Pacotes. Lista de mentira: aqui o /os e' a pasta do repositorio, e tirar um pacote de
-- verdade apagaria o codigo-fonte dele.
local realPacks=update.packs
local fake={{id="um",name="Um",files={"os/reg-um.txt","os/reg-comum.txt"}},
    {id="dois",name="Dois",files={"os/reg-dois.txt","os/reg-comum.txt"}}}
update.packs=function() return fake end
local function entry(p,opt) return {path=p,size=3,sha1=update.sha1("new"),optional=opt} end
manifest={version="test",packs=fake,files={entry("os/reg-base.txt"),entry("os/reg-um.txt",true),
    entry("os/reg-dois.txt",true),entry("os/reg-comum.txt",true)}}
local baixou=0
update.fetch=function(_,p)
    if p=="manifest.json" then return textutils.serialiseJSON(manifest) end
    baixou=baixou+1
    return "new"
end
check(#update.prepare("https://example.invalid").files==1,"sem pedir, so' o sistema")
-- Atualizar o sistema nao encosta no que a pessoa instalou nem no que ela guardou.
local mine={["/apps/reg-meu.lua"]="print(1)",["/apps/reg-pasta/dado.txt"]="42",["/apps/links.json"]="{\"reg-meu\":\"https://x.test/a.lua\"}",["/home/reg-nota.txt"]="oi"}
for path,data in pairs(mine) do put(path,data) end
check(update.apply(update.prepare("https://example.invalid")),"atualizacao do sistema conclui")
for path,data in pairs(mine) do check(read(path)==data,"atualizar o OS preserva "..path);fs.delete(path) end
check(not pcall(update.prepare,"https://example.invalid",{tres=true}),"pacote desconhecido e' recusado")
check(update.apply(update.prepare("https://example.invalid",{um=true})),"instala o pacote pedido")
check(read("/os/reg-comum.txt")=="new" and not fs.exists("/os/reg-dois.txt"),"pacote traz a lib comum e so' ela")
baixou=0
check(#update.prepare("https://example.invalid").files==0 and baixou==0,"o que esta igual nao e' baixado")
put("/os/reg-um.txt","old")
check(#update.prepare("https://example.invalid").files==1,"pacote instalado se atualiza sem pedir")
put("/os/reg-dois.txt","new")
update.removePack("um")
check(not fs.exists("/os/reg-um.txt") and fs.exists("/os/reg-comum.txt"),"tirar poupa a lib que outro pacote usa")
update.removePack("dois")
check(not fs.exists("/os/reg-dois.txt") and not fs.exists("/os/reg-comum.txt"),"o ultimo leva a lib comum")
check(fs.exists("/os/reg-base.txt"),"tirar pacote nao mexe no sistema")
fs.delete("/os/reg-base.txt")
update.fetch=oldFetch
update.packs=realPacks
for _,p in ipairs(update.packs()) do
    for _,f in ipairs(p.files) do assert(fs.exists("/"..f),"packs.json cita "..f) end
end

local root=term.current()
local wm=require("kernel.wm")
local proc=require("kernel.proc")
local ui=require("kernel.ui")
proc.api.ui=ui;proc.parentShell=shell;wm.init(root);proc.init()
local p=proc.spawn{title="ghost",x=3,y=3,w=20,h=5,fn=function() while true do os.pullEvent() end end}
p.monitor={name="fake",p=window.create(root,1,1,20,5,false)}
check(wm.hitTest(proc.list(),4,4).p~=p,"monitor nao captura clique do desktop")
check(wm.topAt(proc.list(),4,4)~=p,"monitor nao oculta cursor do desktop")
proc.kill(p)
check(p.monitor==nil,"fechar limpa monitor")
local mini=window.create(root,1,1,51,19,false)
wm.init(mini);mini.reposition(1,1,26,10);wm.resize()
check(wm.tiny,"resize recalcula modo compacto")
wm.init(root)
local failing=proc.spawn{title="error",hidden=true,fn=function() os.pullEvent();error("app failure") end}
local oldOpen=fs.open
fs.open=function(path,mode) if path:find("/log/",1,true) then error("disco cheio") end;return oldOpen(path,mode) end
local safe=pcall(proc.resume,failing,"test")
fs.open=oldOpen
check(safe and failing.dead,"falha de log nao escapa do scheduler")

-- wget no Terminal: o da ROM baixa, e o Mosaic oferece por no menu Programas.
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
    os.queueEvent("fim")
    for _=1,200 do if t.dead then break end;proc.step() end
    check(t.dead,"o comando terminou: "..cmd)
end
local programs=require("lib.programs")
fs.makeDir("/home/programas")
site["https://x.test/regwget.lua"]="print('oi')"
terminal("wget https://x.test/regwget.lua",{"n"})
check(fs.exists("/regwget.lua") and not programs.find("regwget"),"responder nao deixa o arquivo onde o wget pos")
fs.delete("/regwget.lua")
terminal("wget https://x.test/regwget.lua",{""})
local got=programs.find("regwget")
check(got and not fs.exists("/regwget.lua"),"wget vai para Programas e sai da raiz")
check(programs.linkOf(got)=="https://x.test/regwget.lua","wget lembra o link para atualizar")
programs.remove("regwget")
put("/startup.lua","shell.run('/os/boot.lua')")
site["https://x.test/instala.lua"]="local h=fs.open('/startup.lua','w') h.write('print(9)') h.close() fs.makeDir('/regjogo') h=fs.open('/regjogo/abre.lua','w') h.write('print(1)') h.close()"
terminal("wget run https://x.test/instala.lua",{"s","regjogo/abre.lua"})
check(read("/startup.lua")=="shell.run('/os/boot.lua')","instalador de fora nao fica com o boot do Mosaic")
check(programs.find("instala-inicio"),"o startup dele vira programa em vez de sumir")
check(fs.exists("/regjogo/abre.lua") and fs.exists("/home/programas/abre.lnk"),"varios arquivos ficam no lugar e ganham atalho")
programs.remove("instala-inicio");fs.delete("/regjogo");fs.delete("/home/programas/abre.lnk")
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
for _,w in ipairs(form.widgets) do if w.text=="&Ver todas" then w.onClick();break end end
check(prompt==expected..":","configuracao filtrada edita chave certa")
form:layout(51,17)
for _,w in ipairs(form.widgets) do if w.tab=="rede" and w.onChange then check(w.x+w.w-1<=51,"campo de rede cabe na janela") end end
ui.menu,ui.prompt=realMenu,realPrompt
os.run(setmetatable({},{__index=_G}),"/os/apps/help.lua")
form:layout(51,17)
for _,w in ipairs(form.widgets) do
    if w.items and #w.items>0 and w.onActivate then w.onActivate(w,w.items[1]);check(w.visible==false,"guia esconde indice da Ajuda");break end
end
ui.form=realForm
term.redirect(root);root.clear();root.setCursorPos(1,1)
print("Regression self-check: "..#results.." ok, 0 falhas")
put("/regression-result.txt","Regression self-check: "..#results.." ok, 0 falhas")
os.shutdown()
