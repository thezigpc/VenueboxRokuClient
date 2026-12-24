' Reads a native scene (GameBroker/docs/NATIVE-CLIENTS.md, "Native scenes"): anything wrong is dropped or put right here, so
' the renderer never meets a bad value. Returns invalid when there is nothing to show.

function readScene(json as dynamic, base as string) as object
    if type(json) <> "roAssociativeArray" or json["v"] <> 1 then return invalid
    if type(json["slides"]) <> "roArray" then return invalid
    out = { slides: [], refresh: numberIn(json["refresh"], 5, 3600, 15), background: hexColor(json["background"], "0x101528FF"), overlay: readItems(json["overlay"], base) }
    out.changeFades = json["change"] = "fade"
    out.maxAge = 0 ' seconds it may stay without an answer; 0: no limit, and no pictures kept
    if type(json["offline"]) = "roAssociativeArray" then out.maxAge = numberIn(json["offline"]["maxAge"], 60, 604800, 0)
    out.captions = readCaptionBox(json["captions"])
    ids = exactKeys()
    for each s in json["slides"]
        if type(s) = "roAssociativeArray" and out.slides.count() < 200 then
            slide = { items: readItems(s["items"], base), seconds: numberIn(s["seconds"], 3, 3600, 12), background: hexColor(s["background"], out.background) }
            fade = json["transition"]
            if s["transition"] = "fade" or s["transition"] = "none" then fade = s["transition"]
            slide.fade = fade <> "none"
            slide.overlay = s["overlay"] <> false
            slide.id = strOr(s["id"], "")
            if not CreateObject("roRegex", "^[A-Za-z0-9_-]{1,40}$", "").isMatch(slide.id) or ids.doesExist(slide.id) then slide.id = ""
            if slide.id <> "" then ids[slide.id] = true
            slide.every = 0
            slide.jumps = s["next"] = true and slide.id <> ""
            if slide.id <> "" and not slide.jumps then slide.every = numberIn(s["every"], 1, 1440, 0)
            out.slides.push(slide)
        end if
    end for
    if out.slides.count() = 0 then return invalid
    ' Something must be in the rotation.
    if rotationOf(out.slides).count() = 0 then
        for each slide in out.slides
            slide.every = 0
        end for
    end if
    return out
end function

function readCaptionBox(c as dynamic) as object
    none = { w: 0 }
    if type(c) <> "roAssociativeArray" then return none
    r = { x: numberIn(c["x"], 0, 1920, 0), y: numberIn(c["y"], 0, 1080, 0), w: numberIn(c["w"], 0, 1920, 0), h: numberIn(c["h"], 0, 1080, 0) }
    if r.w < 600 or r.h < 80 or r.x + r.w > 1920 or r.y + r.h > 1080 then return none
    return r
end function

function readItems(list as dynamic, base as string) as object
    out = []
    if type(list) <> "roArray" then return out
    grids = 0
    cells = 0
    for each i in list
        if type(i) = "roAssociativeArray" and out.count() < 80 then
            item = { kind: strOr(i["type"], ""), x: numberIn(i["x"], -1920, 1920, 0), y: numberIn(i["y"], -1080, 1080, 0), w: numberIn(i["w"], 0, 1920, 0), h: numberIn(i["h"], 0, 1080, 0) }
            keep = false
            if item.kind = "image" then
                item.url = absoluteUrl(strOr(i["url"], ""), base)
                if Len(item.url) > 2000 then item.url = ""
                item.fit = "scaleToFit"
                if i["fit"] = "cover" then item.fit = "scaleToZoom"
                if i["fit"] = "fill" then item.fit = "scaleToFill"
                item.radius = radiusIn(i["radius"], item.w, item.h)
                item.required = i["required"] = true
                keep = item.url <> "" and item.w > 0 and item.h > 0
            else if item.kind = "rect" then
                item.color = hexColor(i["color"], "0x000000FF")
                item.colorTo = hexColor(i["colorTo"], "")
                item.radius = radiusIn(i["radius"], item.w, item.h)
                item.edge = 0
                if type(i["border"]) = "roAssociativeArray" then
                    item.edgeColor = hexColor(i["border"]["color"], "")
                    if item.edgeColor <> "" then item.edge = numberIn(i["border"]["width"], 1, 40, 0)
                end if
                keep = item.w > 0 and item.h > 0
            else if item.kind = "progress" then
                item.color = hexColor(i["color"], "0xF2B33DFF")
                item.track = hexColor(i["track"], "0x00000000")
                item.value = share(i["value"], 0)
                item.goal = share(i["to"], item.value)
                item.seconds = numberIn(i["seconds"], 0, 86400, 0)
                keep = item.w > 0 and item.h > 0
            else if item.kind = "text" or item.kind = "countdown" or item.kind = "clock" then
                item.append(readLook(i))
                if item.kind = "countdown" then
                    item.seconds = numberIn(i["seconds"], 0, 86400, 0)
                    item.plain = i["format"] = "s"
                    item.done = "0:00"
                    if item.plain then item.done = "0"
                    item.done = Left(strOr(i["done"], item.done), 500)
                    item.text = " "
                else if item.kind = "clock" then
                    item.time = numberIn(i["time"], 0, 86399, -1)
                    item.format = strOr(i["format"], "")
                    item.shiftIn = -1
                    if type(i["shift"]) = "roAssociativeArray" then
                        item.shiftIn = numberIn(i["shift"]["in"], 0, 2000000, -1)
                        item.shiftBy = numberIn(i["shift"]["by"], -86400, 86400, 0)
                    end if
                    item.text = ""
                    if item.time >= 0 then item.text = " "
                end if
                keep = item.text <> ""
            else if item.kind = "column" then
                item.gap = numberIn(i["gap"], 0, 1080, 0)
                item.parts = []
                if type(i["items"]) = "roArray" then
                    for each t in i["items"]
                        if type(t) = "roAssociativeArray" and item.parts.count() < 12 then
                            part = readLook(t)
                            if part.text <> "" then item.parts.push(part)
                        end if
                    end for
                end if
                keep = item.w > 0 and item.parts.count() > 0
            else if item.kind = "grid" then
                item.append(readGrid(i))
                keep = item.w > 0 and item.h > 0 and item.cells.count() > 0 and grids < 4 and cells + item.cells.count() <= 200
                if keep then
                    grids = grids + 1
                    cells = cells + item.cells.count()
                end if
            end if
            if keep then out.push(item)
        end if
    end for
    return out
end function

' How a text looks: the same fields for a text, a countdown, a clock and a line in a column.
function readLook(i as object) as object
    look = { text: Left(strOr(i["text"], ""), 500), size: numberIn(i["size"], 12, 400, 40), bold: i["bold"] = true, color: hexColor(i["color"], "0xF4F6FFFF"), align: "left", lines: numberIn(i["lines"], 1, 40, 1) }
    if i["align"] = "center" or i["align"] = "right" then look.align = i["align"]
    return look
end function

' cells: row by row, each invalid (empty) or { text, color, fill ("": none), bold }.
function readGrid(i as object) as object
    g = { rows: numberIn(i["rows"], 0, 100, 0), cols: numberIn(i["cols"], 0, 100, 0), gap: numberIn(i["gap"], 0, 200, 0), size: numberIn(i["size"], 12, 400, 40), radius: numberIn(i["radius"], 0, 1080, 0), align: "center", cells: [] }
    if i["align"] = "left" or i["align"] = "right" then g.align = i["align"]
    if g.rows * g.cols < 1 or g.rows * g.cols > 100 or type(i["cells"]) <> "roArray" then return g
    color = hexColor(i["color"], "0xF4F6FFFF")
    fill = hexColor(i["fill"], "")
    for n = 0 to g.rows * g.cols - 1
        c = i["cells"][n]
        cell = invalid
        if GetInterface(c, "ifString") <> invalid then
            cell = { text: Left(c, 20), color: color, fill: fill, bold: i["bold"] = true }
        else if type(c) = "roAssociativeArray" then
            cell = { text: Left(strOr(c["text"], ""), 20), color: hexColor(c["color"], color), fill: hexColor(c["fill"], fill), bold: i["bold"] = true }
            if c["bold"] = true or c["bold"] = false then cell.bold = c["bold"]
        end if
        g.cells.push(cell)
    end for
    return g
end function

' More than half the shorter side would be more than a circle.
function radiusIn(value as dynamic, w as integer, h as integer) as integer
    half = w \ 2
    if h < w then half = h \ 2
    return numberIn(value, 0, half, 0)
end function

' The venue's time, `passed` seconds after the document was fetched.
function clockText(item as object, passed as float) as string
    t = item.time + Int(passed)
    if item.shiftIn >= 0 and passed >= item.shiftIn then t = t + item.shiftBy
    t = ((t mod 86400) + 86400) mod 86400
    h = t \ 3600
    mins = ((t mod 3600) \ 60).toStr()
    if Len(mins) = 1 then mins = "0" + mins
    if item.format = "H:mm" then return h.toStr() + ":" + mins
    half = " AM"
    if h >= 12 then half = " PM"
    if item.format = "h:mm" then half = ""
    h = h mod 12
    if h = 0 then h = 12
    return h.toStr() + ":" + mins + half
end function

' 0 to 1, for progress bars.
function share(value as dynamic, fallback as float) as float
    if not isNumber(value) then return fallback
    if value < 0 then return 0
    if value > 1 then return 1
    return value
end function

' What a countdown says, `passed` seconds after its document was fetched.
function countdownText(item as object, passed as float) as string
    secs = item.seconds - Int(passed)
    if secs <= 0 then return item.done
    if item.plain then return secs.toStr()
    rest = (secs mod 60).toStr()
    if Len(rest) = 1 then rest = "0" + rest
    return (secs \ 60).toStr() + ":" + rest
end function

' How full a progress bar is, 0 to 1.
function progressShare(item as object, passed as float) as float
    if item.seconds <= 0 or passed >= item.seconds then return item.goal
    if passed <= 0 then return item.value
    return item.value + (item.goal - item.value) * passed / item.seconds
end function

function numberIn(value as dynamic, low as integer, high as integer, fallback as integer) as integer
    if not isNumber(value) then return fallback
    if value < low then return low
    if value > high then return high
    return Int(value)
end function

' "http://Box:80/x" -> "http://box:80". "" when it isn't http(s).
function originOf(url as dynamic) as string
    if not isHttpUrl(url) then return ""
    hostAt = Instr(1, url, "://") + 3
    last = hostAt
    while last <= Len(url) and Instr(1, "/?#", Mid(url, last, 1)) = 0
        last = last + 1
    end while
    return LCase(Left(url, last - 1))
end function

' The box's screen cookie as { origin, header }; empty when there is none or it can't be one.
' It only ever goes to its own origin. Never print the header.
function screenCookie(cookie as dynamic) as object
    none = { origin: "", header: "" }
    if type(cookie) <> "roAssociativeArray" then return none
    origin = originOf(cookie["url"])
    pair = strOr(cookie["name"], "") + "=" + strOr(cookie["value"], "")
    if origin = "" or Left(pair, 1) = "=" then return none
    if not CreateObject("roRegex", "^[!-~]+$", "").isMatch(pair) or Instr(1, pair, ";") > 0 then return none
    return { origin: origin, header: pair }
end function

' "slides/a.png" or "/menu/a.png", seen from the scene's own link. "" when it isn't http(s).
function absoluteUrl(url as string, base as string) as string
    if url = "" or isHttpUrl(url) then return url
    if Instr(1, Left(url, 12), ":") > 0 or Left(url, 2) = "//" then return ""
    hostAt = Instr(1, base, "://") + 3
    slash = Instr(hostAt, base, "/")
    origin = base
    if slash > 0 then origin = Left(base, slash - 1)
    if Left(url, 1) = "/" then return origin + url
    q = Instr(1, base, "?")
    path = base
    if q > 0 then path = Left(base, q - 1)
    last = Len(path)
    while last > hostAt and Mid(path, last, 1) <> "/"
        last = last - 1
    end while
    if last <= hostAt then return origin + "/" + url
    return Left(path, last) + url
end function
