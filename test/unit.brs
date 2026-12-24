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
