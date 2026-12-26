sub init()
    m.top.functionName = "runTask"
end sub

sub runTask()
    m.port = CreateObject("roMessagePort")
    m.top.observeField("outbox", m.port)
    m.top.observeField("command", m.port)
    m.device = CreateObject("roDeviceInfo")
    m.app = CreateObject("roAppInfo")
    m.command = invalid
    m.outbox = []
    m.failures = 0
    m.why = ""
    m.box = loadBox()
    print "[venuebox] app "; m.app.getVersion(); ", box "; m.box.address; ", paired "; m.box.token <> ""
    ' Only for a TV that isn't paired: anyone on the network can start an app on a Roku, and
    ' that must not move a paired TV to another box.
    m.setup = ""
    if m.box.token = "" and m.top.offer <> invalid then
        address = normalizeAddress(m.top.offer.box)
        if address <> "" then
            useBox(address, "", "")
            m.setup = Left(m.top.offer.setup, 200)
        end if
    end if
    while true
        if m.box.address = "" then
            findBox()
        else if m.box.token = "" then
            pairWithBox()
        else
            stayConnected()
        end if
        runCommand()
    end while
end sub

' ---------------------------------------------------------------- the remembered box

function loadBox() as object
    unit = { address: "", id: "", name: "", token: "" }
    reg = CreateObject("roRegistrySection", "venuebox")
    for each key in ["address", "id", "name", "token"]
        if reg.exists(key) then unit[key] = reg.read(key)
    end for
    return unit
end function

sub saveBox()
    reg = CreateObject("roRegistrySection", "venuebox")
    for each key in ["address", "id", "name", "token"]
        reg.write(key, m.box[key])
    end for
    reg.flush()
end sub

sub useBox(address as string, id as string, name as string)
    ' The same box again keeps its pairing.
    if address <> m.box.address or (id <> "" and m.box.id <> "" and id <> m.box.id) then m.box.token = ""
    m.why = ""
    m.box.address = address
    m.box.id = id
    m.box.name = name
    m.failures = 0
    saveBox()
end sub

sub runCommand()
    c = m.command
    m.command = invalid
    if c = invalid then return
    if c.kind = "address" then
        address = normalizeAddress(strOr(c.address, ""))
        if address <> "" then useBox(address, "", "")
    else if c.kind = "box" then
        useBox(c.address, c.id, c.name)
    else if c.kind = "forget" then
        useBox("", "", "")
    end if ' "search" only breaks the wait
end sub

' ---------------------------------------------------------------- waiting

' Waits up to ms for one event. Field changes are kept for later; anything else is returned.
function pump(ms as integer) as object
    msg = wait(ms, m.port)
    if type(msg) = "roSGNodeEvent" then
        if msg.getField() = "outbox" then m.outbox.push(msg.getData())
        if msg.getField() = "command" then m.command = msg.getData()
        return invalid
    end if
    return msg
end function

sub pauseFor(ms as integer)
    t = CreateObject("roTimespan")
    while m.command = invalid and t.totalMilliseconds() < ms
        pump(200)
    end while
end sub

sub tell(state as string, more = {} as object)
    s = { state: state, box: m.box.name, address: m.box.address }
    s.append(more)
    m.top.status = s
end sub

' ---------------------------------------------------------------- finding a box

function discover(ms as integer) as object
    found = []
    sock = CreateObject("roDatagramSocket")
    here = CreateObject("roSocketAddress")
    here.setPort(0)
    sock.setAddress(here)
    there = CreateObject("roSocketAddress")
    there.setAddress("224.0.0.251:5353")
    sock.setSendToAddress(there)
    sock.setMessagePort(m.port)
    sock.notifyReadable(true)
    query = mdnsQuery(Rnd(65535))
    mine = []
    ips = m.device.getIPAddrs()
    for each name in ips
        mine.push(ips[name])
    end for
    t = CreateObject("roTimespan")
    asked = 0
    while t.totalMilliseconds() < ms and m.command = invalid
        if t.totalMilliseconds() >= asked * 1000 then
            sock.send(query, 0, query.count())
            asked = asked + 1
        end if
        pump(100)
        while sock.getCountRcvBuf() > 0
            buf = CreateObject("roByteArray")
            buf[2047] = 0
            n = sock.receive(buf, 0, 2048)
            if n <= 0 then exit while
            unit = mdnsParse(trimBytes(buf, n))
            if unit <> invalid then
                known = false
                for each f in found
                    if f.id = unit.id then known = true
                end for
                if not known then found.push({ id: unit.id, name: unit.name, address: nearestAddress(unit.addresses, mine) + ":" + unit.port.toStr(), addresses: unit.addresses })
            end if
        end while
    end while
    sock.close()
    return found
end function

function trimBytes(buf as object, size as integer) as object
    out = CreateObject("roByteArray")
    for i = 0 to size - 1
        out.push(buf[i])
    end for
    return out
end function

sub findBox()
    tell("searching")
    found = discover(3000)
    if m.command <> invalid then return
    if found.count() = 1 then
        useBox(found[0].address, found[0].id, found[0].name)
    else if found.count() > 1 then
        tell("choose", { boxes: found })
        while m.command = invalid
            pump(1000)
        end while
    else
        tell("notfound")
        pauseFor(10000)
    end if
end sub

' DHCP can give the box a new address: look for the same box id and follow it.
sub refindBox()
    if m.box.id = "" then return
    for each f in discover(3000)
        if f.id = m.box.id and f.address <> m.box.address then
            m.box.address = f.address
            saveBox()
        end if
    end for
end sub

' ---------------------------------------------------------------- pairing

function screenList() as object
    w = 1920
    h = 1080
    mode = LCase(m.device.getVideoMode())
    if Left(mode, 4) = "2160" then
        w = 3840
        h = 2160
    else if Left(mode, 3) = "720" then
        w = 1280
        h = 720
    end if
    ' The name equals the id on purpose: the box then lists the TV by the device's name alone.
    return [{ "id": "main", "name": "main", "w": w, "h": h }]
end function

function http(url as string, body as dynamic, ms as integer) as object
    x = CreateObject("roUrlTransfer")
    x.setUrl(url)
    x.setMessagePort(m.port)
    x.retainBodyOnError(true)
    if body = invalid then
        started = x.asyncGetToString()
    else
        x.addHeader("Content-Type", "application/json")
        started = x.asyncPostFromString(FormatJson(body))
    end if
    if not started then return { code: -1, json: invalid }
    t = CreateObject("roTimespan")
    while t.totalMilliseconds() < ms and m.command = invalid
        msg = pump(200)
        if type(msg) = "roUrlEvent" then
            if msg.getSourceIdentity() = x.getIdentity() then return { code: msg.getResponseCode(), json: ParseJson(msg.getString()) }
        end if
    end while
    x.asyncCancel()
    return { code: -1, json: invalid }
end function

sub pairWithBox()
    base = "http://" + m.box.address
    tell("reaching")
    name = m.device.getFriendlyName()
    if name = "" then name = "Roku"
    ask = { "name": name, "platform": "roku", "model": m.device.getModelDisplayName(), "appVersion": m.app.getVersion(), "screens": screenList() }
    if m.setup <> "" then ask["setup"] = m.setup
    m.setup = "" ' it works once
    r = http(base + "/pair/start", ask, 8000)
    if m.command <> invalid then return
    if r.code = 429 then
        tell("unreachable", { detail: "The box has too many pairing requests waiting. Trying again shortly." })
        pauseFor(30000)
        return
    end if
    if r.code <> 200 or r.json = invalid then
        tell("unreachable", { detail: "No answer from the box at " + m.box.address + "." })
        refindBox()
        pauseFor(5000)
        return
    end if
    id = r.json["pairingId"]
    tell("pairing", { code: r.json["code"] })
    misses = 0
    while m.command = invalid
        pauseFor(2000)
        if m.command <> invalid then return
        s = http(base + "/pair/status?id=" + id, invalid, 8000)
        if s.code = 404 then return ' the code ran out: ask for a new one
        if s.code = 200 and s.json <> invalid then
            misses = 0
            if s.json["status"] = "approved" then
                m.box.token = s.json["token"]
                if m.box.id = "" then learnBoxId()
                saveBox()
                return
            end if
        else
            misses = misses + 1
            if misses > 5 then return
        end if
    end while
end sub

' The address was typed: find out which box that is, so a new DHCP address can be followed.
sub learnBoxId()
    host = m.box.address.tokenize(":")[0]
    for each f in discover(2000)
        for each a in f.addresses
            if a = host then
                m.box.id = f.id
                m.box.name = f.name
            end if
        end for
    end for
end sub

' ---------------------------------------------------------------- the control channel

function hello() as object
    video = { "containers": ["mp4", "mkv", "mov", "hls"], "video": ["h264"], "audio": ["aac", "mp3"], "maxHeight": 1080, "seek": true, "ranges": ["sdr"] }
    if canDecode("hevc") then
        video["video"].push("hevc")
        if screenList()[0]["h"] = 2160 and canDecode("hevc", "main", "5.1") then video["maxHeight"] = 2160
        ' HDR: the panel shows it, and the decoder takes 10-bit.
        if canDecode("hevc", "main 10") then
            panel = m.device.getDisplayProperties()
            for each range in ["Hdr10", "Hdr10Plus", "HLG"]
                if panel[range] = true then video["ranges"].push(LCase(range))
            end for
        end if
    end if
    for each codec in ["ac3", "eac3"]
        can = m.device.canDecodeAudio({ Codec: codec })
        if can <> invalid and can.result = true then video["audio"].push(codec)
    end for
    out = { "type": "hello", "v": 1, "token": m.box.token, "platform": "roku", "model": m.device.getModelDisplayName(), "appVersion": m.app.getVersion(), "screens": screenList(), "deliveries": ["hls", "scene"], "video": video, "captions": true, "announcements": true, "announcementsOverVideo": true, "sceneLevel": 2 }
    if m.top.facts <> invalid then out.append(m.top.facts) ' effects, screensaver
    return out
end function

function canDecode(codec as string, profile = "" as string, level = "" as string) as boolean
    ask = { Codec: codec }
    if profile <> "" then ask["Profile"] = profile
    if level <> "" then ask["Level"] = level
    can = m.device.canDecodeVideo(ask)
    return can <> invalid and can.result = true
end function

sub stayConnected()
    tell("connecting", { detail: m.why }) ' why the last try ended stays readable
    code = connectOnce()
    if m.command <> invalid then return
    if code = 4401 or code = 4403 then
        m.box.token = ""
        saveBox()
        return
    end if
    m.failures = m.failures + 1
    tell("offline", { detail: m.why })
    if m.failures mod 3 = 0 then refindBox()
    waitMs = 30000
    if code <> 4409 and m.failures < 5 then waitMs = 1000 * 2 ^ (m.failures - 1)
    pauseFor(waitMs)
end sub

' Why the last connection ended: on the screen, and on the Roku's debug console (port 8085).
' Never the token or a link.
sub because(why as string)
    m.why = why
    print "[venuebox] "; m.box.address; ": "; why
end sub

' One connection, from start to end. Returns the close code (0: the network failed).
function connectOnce() as integer
    there = CreateObject("roSocketAddress")
    if not there.setAddress(m.box.address) then
        because("not an address")
        return 0
    end if
    sock = CreateObject("roStreamSocket")
    ' With a port the socket connects in the background, and is writable once it has. On a real
    ' Roku isConnected can't be waited for.
    sock.notifyReadable(true)
    sock.notifyWritable(true)
    sock.notifyException(true)
    sock.setMessagePort(m.port)
    sock.setSendToAddress(there)
    started = sock.connect()
    t = CreateObject("roTimespan")
    while not sock.isWritable() and not sock.isConnected()
        if t.totalMilliseconds() > 6000 or m.command <> invalid then
            because("no connection (started " + started.toStr() + ", status " + sock.status().toStr() + ")")
            sock.close()
            return 0
        end if
        pump(50)
    end while
    print "[venuebox] "; m.box.address; ": connected in"; t.totalMilliseconds(); " ms, isConnected "; sock.isConnected(); ", status"; sock.status()
    sock.notifyWritable(false) ' else it reports "writable" all day
    code = 0
    if upgrade(sock) then
        code = talk(sock)
        if code <> 0 then because("closed, code " + code.toStr())
    end if
    sock.close()
    return code
end function

function upgrade(sock as object) as boolean
    if sock.sendStr(wsRequest(m.box.address, "/client")) <= 0 then
        because("couldn't send (status " + sock.status().toStr() + ")")
        return false
    end if
    one = CreateObject("roByteArray")
    one[0] = 0
    head = CreateObject("roByteArray")
    t = CreateObject("roTimespan")
    while t.totalMilliseconds() < 6000 and head.count() < 4096
        if sock.getCountRcvBuf() > 0 then
            ' One byte at a time, so nothing after the headers is swallowed.
            if sock.receive(one, 0, 1) <> 1 then exit while
            head.push(one[0])
            n = head.count()
            if n >= 4 and head[n - 1] = 10 and head[n - 2] = 13 and head[n - 3] = 10 then
                first = head.toAsciiString().tokenize(Chr(13))[0]
                if Instr(1, first, " 101 ") > 0 then return true
                because("the box answered " + Left(first, 60))
                return false
            end if
        else
            pump(50)
        end if
    end while
    because("no answer after connecting (" + head.count().toStr() + " bytes, status " + sock.status().toStr() + ")")
    return false
end function

function talk(sock as object) as integer
    ws = wsNew(sock)
    m.outbox = []
    if not wsSendText(ws, FormatJson(hello())) then
        because("couldn't send hello (status " + sock.status().toStr() + ")")
        return 0
    end if
    quiet = CreateObject("roTimespan")
    asked = false
    while m.command = invalid
        got = wsRead(ws)
        while got <> invalid
            if got.kind = "close" then return got.code
            msg = ParseJson(got.text)
            if msg <> invalid and type(msg) = "roAssociativeArray" then
                if msg["type"] = "welcome" then
                    m.failures = 0
                    m.why = ""
                    print "[venuebox] welcome"
                    tell("connected", { name: strOr(msg["name"], "") })
                else
                    m.top.inbox = msg
                end if
            end if
            got = wsRead(ws)
        end while
        while m.outbox.count() > 0
            if not wsSendText(ws, FormatJson(m.outbox.shift())) then
                because("couldn't send (status " + sock.status().toStr() + ")")
                return 0
            end if
        end while
        if ws.heard then
            ws.heard = false
            asked = false
            quiet.mark()
        end if
        ' Is the box still there? Only an answer proves it: what a Roku's socket says about
        ' itself (isConnected, isReadable) can't be trusted. So ask with a ping when it has been
        ' quiet, and give up when nothing at all comes back.
        if quiet.totalSeconds() >= 15 and not asked then
            asked = true
            wsSend(ws, 9, CreateObject("roByteArray"))
        end if
        if ws.broken or quiet.totalSeconds() > 25 then
            because("connection lost (broken " + ws.broken.toStr() + ", silent " + quiet.totalSeconds().toStr() + " s, status " + sock.status().toStr() + ")")
            return 0
        end if
        pump(100)
    end while
    return 1000
end function
