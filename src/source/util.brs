' Small pure helpers (no nodes), so test/unit.brs can run them on a PC.

' "http://10.0.0.5/x" or "10.0.0.5" -> "10.0.0.5:7210". Empty when it isn't an address.
function normalizeAddress(text as string) as string
    s = LCase(text).trim()
    scheme = Instr(1, s, "://")
    if scheme > 0 then s = Mid(s, scheme + 3)
    slash = Instr(1, s, "/")
    if slash > 0 then s = Left(s, slash - 1)
    if not CreateObject("roRegex", "^[a-z0-9][a-z0-9.-]*(:[0-9]{1,5})?$", "").isMatch(s) then return ""
    if Instr(1, s, ":") = 0 then s = s + ":7210"
    return s
end function

' "#f2b33d" / "#fff" / "#rrggbbaa" -> "0xRRGGBBAA". Anything else -> fallback.
function hexColor(value as dynamic, fallback as string) as string
    if GetInterface(value, "ifString") = invalid then return fallback
    ' A big scene names the same few colours thousands of times.
    if m.hexSeen = invalid or m.hexSeen.count() > 500 then m.hexSeen = {}
    known = m.hexSeen[value]
    if known <> invalid then return known
    if not CreateObject("roRegex", "^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$", "i").isMatch(value) then return fallback
    h = Mid(value, 2)
    if Len(h) = 3 then
        h = Mid(h, 1, 1) + Mid(h, 1, 1) + Mid(h, 2, 1) + Mid(h, 2, 1) + Mid(h, 3, 1) + Mid(h, 3, 1)
    end if
    if Len(h) = 6 then h = h + "FF"
    h = "0x" + UCase(h)
    m.hexSeen[value] = h
    return h
end function

' The Video node's streamFormat, from the MIME type or else the link's extension.
function videoFormat(mime as dynamic, url as string) as string
    t = ""
    if GetInterface(mime, "ifString") <> invalid then t = LCase(mime)
    if Instr(1, t, "mpegurl") > 0 then return "hls"
    if Instr(1, t, "matroska") > 0 then return "mkv"
    if Instr(1, t, "dash") > 0 then return "dash"
    if Left(t, 6) = "video/" then return "mp4"
    path = LCase(url)
    q = Instr(1, path, "?")
    if q > 0 then path = Left(path, q - 1)
    if Right(path, 5) = ".m3u8" then return "hls"
    if Right(path, 4) = ".mkv" then return "mkv"
    return "mp4"
end function

function isHttpUrl(url as dynamic) as boolean
    if GetInterface(url, "ifString") = invalid then return false
    u = LCase(url)
    return Left(u, 7) = "http://" or Left(u, 8) = "https://"
end function

function strOr(value as dynamic, fallback as string) as string
    if GetInterface(value, "ifString") = invalid then return fallback
    return value
end function

function isNumber(value as dynamic) as boolean
    if value = invalid then return false
    return GetInterface(value, "ifInt") <> invalid or GetInterface(value, "ifFloat") <> invalid or GetInterface(value, "ifDouble") <> invalid or GetInterface(value, "ifLongInt") <> invalid
end function
