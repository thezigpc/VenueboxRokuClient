' Run by test/unit.test.mjs in the simulator, with src/source/{util,mdns,websocket}.brs.
sub Main()
    m.bad = 0
    same("address plain", normalizeAddress(" 192.168.1.5 "), "192.168.1.5:7210")
    same("address link", normalizeAddress("HTTP://Box.local:8000/tv"), "box.local:8000")
    same("address junk", normalizeAddress("not an address"), "")
    same("address empty", normalizeAddress(""), "")
    same("color", hexColor("#f2b33d", "x"), "0xF2B33DFF")
    same("color short", hexColor("#fff", "x"), "0xFFFFFFFF")
    same("color junk", hexColor("red", "x"), "x")
    same("color none", hexColor(invalid, "x"), "x")
    same("format mime", videoFormat("application/vnd.apple.mpegurl", "http://a/b"), "hls")
    same("format mkv", videoFormat(invalid, "http://a/b.MKV?key=1"), "mkv")
    same("format default", videoFormat(invalid, "http://a/b"), "mp4")
    same("time short", clockTime(65.9), "1:05")
    same("time long", clockTime(3725), "1:02:05")
    same("jump before the start", clampSeek(-20, 100), 0)
    same("jump past the end", clampSeek(130, 100), 95)
    same("jump, length unknown", clampSeek(130, 0), 130)
    same("nearest", nearestAddress(["10.0.0.2", "192.168.30.9"], ["192.168.30.132"]), "192.168.30.9")

    same("link absolute", absoluteUrl("http://x/a.png", "http://b/menu/tv.json"), "http://x/a.png")
    same("link rooted", absoluteUrl("/a.png", "http://b:1/menu/tv.json?x=/y"), "http://b:1/a.png")
    same("link beside", absoluteUrl("img/a.png", "http://b/menu/tv.json?x=/y"), "http://b/menu/img/a.png")
    same("link bare host", absoluteUrl("a.png", "http://b"), "http://b/a.png")
    same("link scheme", absoluteUrl("javascript:x", "http://b/"), "")
    same("origin", originOf("HTTP://Box:3000?x=/a"), "http://box:3000")
    same("cookie", screenCookie({ "url": "http://b:1/x", "name": "s", "value": "v" }).header, "s=v")
    same("cookie line break", screenCookie({ "url": "http://b/", "name": "s", "value": "v" + Chr(10) + "X: y" }).header, "")
    same("scene version", readScene({ "v": 2, "slides": [{}] }, "http://b/"), invalid)
    same("scene junk", readScene("x", "http://b/"), invalid)
    s = readScene(ParseJson(ReadAsciiFile("pkg:/source/scene.json")), "http://b/menu/tv.json")
    same("scene slides", s.slides.count(), 2)
    same("scene bad items dropped", s.slides[0].items.count(), 2)
    same("scene seconds floor", s.slides[0].seconds, 3)
    same("scene defaults", s.slides[1].seconds, 12)

    parts = readScene({ "v": 1, "slides": [{ "items": [{ "type": "countdown", "seconds": 65 }, { "type": "countdown", "seconds": 9, "format": "s", "done": "Go" }, { "type": "progress", "w": 100, "h": 5, "value": 0.5, "to": 7, "seconds": 10 }] }] }, "http://b/").slides[0].items
    same("countdown", countdownText(parts[0], 0.2), "1:05")
    same("countdown later", countdownText(parts[0], 61), "0:04")
    same("countdown over", countdownText(parts[0], 65), "0:00")
    same("countdown seconds", countdownText(parts[1], 1), "8")
    same("countdown done text", countdownText(parts[1], 99), "Go")
    same("progress halfway", progressShare(parts[2], 5), 0.75)
    same("progress end", progressShare(parts[2], 50), 1)

    noon = readScene({ "v": 1, "slides": [{ "items": [{ "type": "clock", "time": 43199 }, { "type": "clock", "time": 86399, "format": "H:mm" }, { "type": "clock", "time": 3600, "format": "h:mm", "shift": { "in": 100, "by": 3600 } }, { "type": "clock" }] }] }, "http://b/").slides[0].items
    same("clock without a time dropped", noon.count(), 3)
    same("clock", clockText(noon[0], 0.5), "11:59 AM")
    same("clock noon", clockText(noon[0], 1), "12:00 PM")
    same("clock 24 h midnight", clockText(noon[1], 1), "0:00")
    same("clock before the shift", clockText(noon[2], 99), "1:01")
    same("clock after the shift", clockText(noon[2], 100), "2:01")
    more = readScene(ParseJson(ReadAsciiFile("pkg:/source/level2.json")), "http://b/")
    same("bad caption box", more.captions.w, 0)
    same("too short an age", more.maxAge, 60)
    same("a second use of an id", more.slides[1].id, "")
    same("every without an id plays in the rotation", more.slides[2].every, 0)
    same("overlay off", more.slides[0].overlay, false)
    same("overlay on", more.slides[1].overlay, true)
    same("own transition", more.slides[0].fade, true)
    same("the document's transition", more.slides[1].fade, false)
    parts = more.slides[0].items
    same("level 2 items", parts.count(), 3)
    same("radius cut to a circle", parts[0].radius, 25)
    same("column", parts[1].parts.count(), 1)
    same("grid empty cell", parts[2].cells[1], invalid)
    same("grid string cell", parts[2].cells[0].fill, "0x112233FF")
    same("grid own bold", parts[2].cells[2].bold, false)
    same("grid missing cell", parts[2].cells[3], invalid)
    checkOrder()

    ' An answer made by the box's own code (test/unit.test.mjs writes it).
    raw = CreateObject("roByteArray")
    raw.fromHexString(ReadAsciiFile("pkg:/source/answer.txt").trim())
    found = mdnsParse(raw)
    same("mdns found", found <> invalid, true)
    if found <> invalid then
        same("mdns id", found.id, "abc123def456")
        same("mdns name", found.name, "Zig's Bar")
        same("mdns port", found.port, 7210)
        same("mdns addresses", FormatJson(found.addresses), FormatJson(["10.1.2.3", "192.168.30.9"]))
    end if
    cut = CreateObject("roByteArray")
    for i = 0 to 40
        cut.push(raw[i])
    end for
    same("mdns cut short", mdnsParse(cut), invalid)
    same("mdns ignores queries", mdnsParse(mdnsQuery(7)), invalid)
    print "QUERY " + mdnsQuery(4660).toHexString()

    ' WebSocket frames, arriving three bytes at a time.
    big = "x"
    while Len(big) < 70000
        big = big + big
    end while
    for each text in ["hi", String(200, "a"), big]
        ws = wsNew(fakeSock(serverFrame(129, text), 3000))
        got = wsRead(ws)
        same("frame of " + Len(text).toStr(), got <> invalid and got.text = text, true)
    end for
    two = serverFrame(1, "Hel")
    two.append(serverFrame(137, "p"))
    two.append(serverFrame(128, "lo"))
    two.append(serverFrame(129, ""))
    ws = wsNew(fakeSock(two, 3))
    got = wsRead(ws)
    same("fragments around a ping", got.text, "Hello")
    same("ping answered", ws.sock.out[0], 138)
    same("empty text", wsRead(ws).text, "")
    same("nothing left", wsRead(ws), invalid)
    bye = CreateObject("roByteArray")
    bye.fromHexString("88021131")
    same("close code", wsRead(wsNew(fakeSock(bye, 3))).code, 4401)
    p = CreateObject("roByteArray")
    p.fromAsciiString("mask me")
    f = wsFrame(1, p)
    plain = CreateObject("roByteArray")
    for i = 0 to 6
        a = f[6 + i]
        k = f[2 + (i mod 4)]
        plain.push((a or k) - (a and k))
    end for
    same("masking", plain.toAsciiString(), "mask me")
    print "UNIT DONE bad=" + m.bad.toStr()
end sub

sub same(name as string, got as dynamic, want as dynamic)
    ok = false
    if got = invalid or want = invalid then
        ok = got = invalid and want = invalid
    else
        ok = got = want
    end if
    if ok then
        print "ok " + name
    else
        m.bad = m.bad + 1
        print "NOT OK " + name; got
    end if
end sub

function serverFrame(head as integer, text as string) as object
    f = CreateObject("roByteArray")
    f.push(head)
    n = Len(text)
    if n < 126 then
        f.push(n)
    else if n < 65536 then
        f.push(126)
        f.push(n \ 256)
        f.push(n mod 256)
    else
        f.push(127)
        for each v in [0, 0, 0, 0, 0, n \ 65536, (n \ 256) mod 256, n mod 256]
            f.push(v)
        end for
    end if
    if n > 0 then
        b = CreateObject("roByteArray")
        b.fromAsciiString(text)
        f.append(b)
    end if
    return f
end function

function fakeSock(data as object, chunk as integer) as object
    return {
        data: data, at: 0, chunk: chunk, out: CreateObject("roByteArray")
        getCountRcvBuf: function() as integer
            n = m.data.count() - m.at
            if n > m.chunk then n = m.chunk
            return n
        end function
        receive: function(buf as object, start as integer, size as integer) as integer
            for i = 0 to size - 1
                buf[start + i] = m.data[m.at + i]
            end for
            m.at = m.at + size
            return size
        end function
        send: function(buf as object, start as integer, size as integer) as integer
            m.out.append(buf)
            return size
        end function
    }
end function

' Plays slides written as "a b* c!10" (* next, !n every n minutes), and says what came up.
function deck(spec as string) as object
    slides = []
    for each word in spec.tokenize(" ")
        s = { id: Left(word, 1), every: 0, jumps: Mid(word, 2, 1) = "*" }
        if Mid(word, 2, 1) = "!" then s.every = Mid(word, 3).toInt()
        slides.push(s)
    end for
    return slides
end function

' Shows `n` slides of `secs` seconds each, starting from p.shown at p.now.
function play(p as object, n as integer, secs = 10 as integer) as string
    out = ""
    for i = 1 to n
        pick = orderPick(p.o, p.slides, p.shown, p.now)
        if pick = invalid then
            out = out + "-"
        else
            orderDid(p.o, p.slides, pick, p.now, true)
            p.shown = pick.index
            out = out + p.slides[pick.index].id
        end if
        p.now = p.now + secs
    end for
    return out
end function

function begin(spec as string) as object
    p = { o: orderNew(0), slides: deck(spec), shown: -1, now: 0 }
    orderTake(p.o, p.slides)
    return p
end function

sub change(p as object, spec as string)
    id = ""
    if p.shown >= 0 then id = p.slides[p.shown].id
    p.slides = deck(spec)
    orderTake(p.o, p.slides)
    p.shown = orderWhere(p.slides, id, p.shown)
end sub

sub checkOrder()
    same("order: rotation", play(begin("a b c"), 5), "abcab")
    same("order: one slide stays", play(begin("a"), 3), "a--")
    same("order: next in the first document doesn't jump", play(begin("a b* c"), 4), "abca")
    p = begin("a b c d")
    play(p, 1)
    change(p, "a b c d x* y*")
    same("order: next jumps, oldest first, rotation goes on", play(p, 6), "xybcdx")
    p = begin("a b c d")
    play(p, 1)
    change(p, "a b c d x*")
    play(p, 1)
    change(p, "a b c d x* q")
    same("order: a change while a next slide shows keeps the place", play(p, 2), "bc")
    p = begin("a b c")
    play(p, 1)
    change(p, "a x* b c")
    same("order: a turn straight after its jump is skipped", play(p, 4), "xbca")
    p = begin("a b")
    play(p, 1)
    change(p, "a b x*")
    play(p, 1)
    change(p, "a b")
    change(p, "a b x*")
    same("order: an id that left and came back jumps again", play(p, 2), "xb")
    p = begin("a b e!1")
    same("order: every", play(p, 15), "abababeababaeba")
    same("order: every can't starve the rotation", play(begin("a b e!1 f!1"), 8, 120), "aebfaebf")
    p = begin("a e!1")
    same("order: one slide gives way to every", play(p, 9), "a-----ea-")
    p = begin("a b e!1")
    play(p, 4)
    change(p, "a b c e!1")
    same("order: timers survive a change", play(p, 3), "cae")
    p = begin("a b c d")
    play(p, 2)
    change(p, "a c d")
    same("order: the slide on screen was removed", p.shown, -1)
    same("order: the one in its place is next", play(p, 3), "cda")
    p = begin("a b c")
    play(p, 3)
    change(p, "a")
    same("order: fewer slides", play(p, 2), "a-")
    same("order: ids tell a from A", slideById(deck("A a"), "a"), 1)
end sub
