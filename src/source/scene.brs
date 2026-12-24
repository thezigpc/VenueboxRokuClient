' Reads a native scene (GameBroker/docs/NATIVE-CLIENTS.md, "Native scenes"): anything wrong is dropped or put right here, so
' the renderer never meets a bad value. Returns invalid when there is nothing to show.

function readScene(json as dynamic, base as string) as object
    if type(json) <> "roAssociativeArray" or json["v"] <> 1 then return invalid
    if type(json["slides"]) <> "roArray" then return invalid
    out = { slides: [], fade: json["transition"] <> "none", refresh: numberIn(json["refresh"], 5, 3600, 15), background: hexColor(json["background"], "0x101528FF"), overlay: readItems(json["overlay"], base) }
    for each s in json["slides"]
        if type(s) = "roAssociativeArray" and out.slides.count() < 60 then
            items = readItems(s["items"], base)
            out.slides.push({ items: items, seconds: numberIn(s["seconds"], 3, 3600, 12), background: hexColor(s["background"], out.background) })
        end if
    end for
    if out.slides.count() = 0 then return invalid
    return out
end function

function readItems(list as dynamic, base as string) as object
    out = []
    if type(list) <> "roArray" then return out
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
                keep = item.url <> "" and item.w > 0 and item.h > 0
            else if item.kind = "rect" then
                item.color = hexColor(i["color"], "0x000000FF")
                keep = item.w > 0 and item.h > 0
            else if item.kind = "progress" then
                item.color = hexColor(i["color"], "0xF2B33DFF")
                item.track = hexColor(i["track"], "0x00000000")
                item.value = share(i["value"], 0)
                item.goal = share(i["to"], item.value)
                item.seconds = numberIn(i["seconds"], 0, 86400, 0)
                keep = item.w > 0 and item.h > 0
            else if item.kind = "text" or item.kind = "countdown" then
                item.text = Left(strOr(i["text"], ""), 500)
                if item.kind = "countdown" then
                    item.seconds = numberIn(i["seconds"], 0, 86400, 0)
                    item.plain = i["format"] = "s"
                    item.done = "0:00"
                    if item.plain then item.done = "0"
                    item.done = Left(strOr(i["done"], item.done), 500)
                    item.text = " "
                end if
                item.size = numberIn(i["size"], 12, 400, 40)
                item.bold = i["bold"] = true
                item.color = hexColor(i["color"], "0xF4F6FFFF")
                item.align = "left"
                if i["align"] = "center" or i["align"] = "right" then item.align = i["align"]
                item.lines = numberIn(i["lines"], 1, 40, 1)
                keep = item.text <> ""
            end if
            if keep then out.push(item)
        end if
    end for
    return out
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
