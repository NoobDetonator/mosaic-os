-- Properties window of a file, folder or shortcut. Used by Files, the desktop and the Start menu.
local fsx = require("lib.fsx")
local strutil = require("lib.strutil")
local shortcut = require("lib.shortcut")

local props = {}

local function stamp(ms)
    if type(ms) ~= "number" then return nil end
    local ok, s = pcall(os.date, "%d/%m/%Y %H:%M", math.floor(ms / 1000))
    return ok and s or nil
end

-- Returns { {label, value}, ... }. Separate from the drawing so it can be tested without a screen.
function props.lines(path, spec)
    local out = {}
    local function row(label, value) if value then out[#out + 1] = { label, tostring(value) } end end

    local isDir = fs.isDir(path)
    row("Name", shortcut.displayName(path, spec))
    row("Location", "/" .. fs.getDir(path))

    if spec then
        row("Type", "Shortcut")
        if spec.app then row("Opens", "app " .. tostring(spec.app)) end
        if spec.path then
            row("Target", "/" .. fs.combine(spec.path, ""))
            if not fs.exists(spec.path) then row("Notice", "the target no longer exists") end
        end
        if spec.args and #spec.args > 0 then row("Arguments", table.concat(spec.args, " ")) end
    elseif isDir then
        local n = 0
        for _ in ipairs(fs.list(path)) do n = n + 1 end
        row("Type", "Folder")
        row("Contents", n .. (n == 1 and " item" or " items"))
        row("Size", strutil.bytes(fsx.treeSize(path)))
    else
        row("Type", (path:lower():match("%.([^.]+)$") or "file"):upper())
        row("Size", strutil.bytes(fs.getSize(path)))
    end

    row("Read-only", fs.isReadOnly(path) and "yes" or "no")
    local ok, attr = pcall(fs.attributes, path)   -- fs.attributes only exists since CC:T 1.87
    if ok and type(attr) == "table" then
        row("Modified", stamp(attr.modified or attr.modification))
        row("Created", stamp(attr.created or attr.creation))
    end
    return out
end

function props.show(path, spec)
    local ui = mosaic.ui
    local theme = mosaic.theme
    if not fs.exists(path) then ui.msgbox("That item no longer exists.", "Properties") return end

    local rows = props.lines(path, spec)
    local W = term.current().getSize()
    local w = math.min(math.max(34, W - 4), W)
    local labelW = 0
    for _, r in ipairs(rows) do labelW = math.max(labelW, #r[1]) end

    ui.dialog {
        w = w, h = #rows + 5, title = "Properties",
        build = function(form, dlg)
            form:add(ui.group { x = 1, y = dlg.contentY, w = dlg.w, h = #rows + 2,
                text = shortcut.displayName(path, spec) })
            local y = dlg.contentY + 1
            for _, r in ipairs(rows) do
                form:add(ui.label { x = 3, y = y, text = r[1] .. ":", fg = theme.mutedFg })
                form:add(ui.label { x = 3 + labelW + 2, y = y, w = dlg.w - labelW - 5,
                    text = strutil.ellipsis(r[2], math.max(1, dlg.w - labelW - 5)) })
                y = y + 1
            end
            local b = form:add(ui.button { x = dlg.w - 7, y = dlg.h - 1, text = "&OK",
                onClick = function() dlg.close(true) end })
            form.defaultButton, form.cancelButton = b, b
            form:setFocus(b)
        end,
    }
end

function props.demo()
    local path = "/os/var/propsdemo.txt"
    fsx.write(path, "12345")
    local rows = props.lines(path)
    local seen = {}
    for _, r in ipairs(rows) do seen[r[1]] = r[2] end
    assert(seen["Name"] == "propsdemo.txt", "wrong name in the properties")
    assert(seen["Type"] == "TXT", "the type should come from the extension")
    assert(seen["Read-only"] == "no", "a file in /os/var is not read-only")
    fs.delete(path)

    local dirRows = props.lines("/os/var")
    local kind
    for _, r in ipairs(dirRows) do if r[1] == "Type" then kind = r[2] end end
    assert(kind == "Folder", "a folder should be recognised as a folder")

    local lnkRows = props.lines("/home/x.lnk", { name = "X", app = "files" })
    local target
    for _, r in ipairs(lnkRows) do if r[1] == "Opens" then target = r[2] end end
    assert(target == "app files", "the shortcut should show the app it opens")
    return true
end

return props
